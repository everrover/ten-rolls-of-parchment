import SwiftUI
import PhotosUI
import UIKit
import UniformTypeIdentifiers

/// The "New photo post" button: take a photo or a video (the camera stops at two minutes) or pick up to three photos or
/// one video from the library. The post is created for today and opened so you can write the caption.
struct CaptureButton: View {
    @EnvironmentObject private var model: AppModel
    @State private var choosing = false
    @State private var camera = false
    @State private var library = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var working = false

    var body: some View {
        Button {
            if UIImagePickerController.isSourceTypeAvailable(.camera) { choosing = true } else { library = true }
        } label: {
            if working { ProgressView() } else { Image(systemName: "camera") }
        }
        .disabled(working)
        .accessibilityLabel("New photo post")
        .confirmationDialog("New photo post", isPresented: $choosing, titleVisibility: .visible) {
            Button("Take photo or video") { camera = true }
            Button("Choose from library") { library = true }
        } message: { Text("Up to three photos, or one video of up to two minutes.") }
        .fullScreenCover(isPresented: $camera) {
            CameraPicker { result in camera = false; if let result { Task { await post([result]) } } }.ignoresSafeArea()
        }
        .photosPicker(isPresented: $library, selection: $picked, maxSelectionCount: Domain.maxPhotos, matching: .any(of: [.images, .videos]), preferredItemEncoding: .compatible)
        .onChange(of: picked) { _, items in
            guard !items.isEmpty else { return }
            Task { await post(items.map { .library($0) }); picked = [] }
        }
    }

    enum Capture { case photo(Data), movie(URL), library(PhotosPickerItem) }

    private func post(_ captures: [Capture]) async {
        working = true
        defer { working = false }
        do {
            var files: [Data] = []
            let movies = captures.filter { if case .movie = $0 { return true }; if case .library(let item) = $0 { return item.supportedContentTypes.contains { $0.conforms(to: .movie) } }; return false }
            if !movies.isEmpty && captures.count > 1 { throw AppError(400, "Add one video on its own, or up to three photos.") }
            for capture in captures {
                switch capture {
                case .photo(let data): files.append(try MediaPreparer.photo(data))
                case .movie(let url):
                    defer { try? FileManager.default.removeItem(at: url) }
                    files.append(try await MediaPreparer.video(at: url))
                case .library(let item):
                    if item.supportedContentTypes.contains(where: { $0.conforms(to: .movie) }) {
                        guard let movie = try await item.loadTransferable(type: PickedMovie.self) else { throw AppError(400, "That video could not be read.") }
                        defer { try? FileManager.default.removeItem(at: movie.url) }
                        files.append(try await MediaPreparer.video(at: movie.url))
                    } else {
                        guard let data = try await item.loadTransferable(type: Data.self) else { throw AppError(400, "That photo could not be read.") }
                        files.append(try MediaPreparer.photo(data))
                    }
                }
            }
            try model.createMediaPost(files)
        } catch { model.fail(error) }
    }
}

/// The system camera for one photo or one video, limited to two minutes.
struct CameraPicker: UIViewControllerRepresentable {
    let done: (CaptureButton.Capture?) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.mediaTypes = [UTType.image.identifier, UTType.movie.identifier]
        picker.videoMaximumDuration = Domain.maxVideoSeconds
        picker.videoQuality = .typeHigh
        picker.delegate = context.coordinator
        return picker
    }
    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (CaptureButton.Capture?) -> Void
        init(done: @escaping (CaptureButton.Capture?) -> Void) { self.done = done }
        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            if let url = info[.mediaURL] as? URL {
                // Copy out of the picker's temporary folder before it is cleaned up.
                let copy = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID().uuidString).\(url.pathExtension)")
                try? FileManager.default.copyItem(at: url, to: copy)
                done(.movie(copy))
            } else if let image = info[.originalImage] as? UIImage, let data = image.jpegData(compressionQuality: 0.95) {
                done(.photo(data))
            } else { done(nil) }
        }
        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
