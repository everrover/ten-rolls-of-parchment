import SwiftUI

@main
struct ERsLogApp: App {
    @StateObject private var model: AppModel
    private let startLocked: Bool

    init() {
        let testing = ProcessInfo.processInfo.environment["XCTestConfigurationFilePath"] != nil
        _model = StateObject(wrappedValue: testing ? AppModel(store: try! Store(path: ":memory:")) : AppModel.live())
        startLocked = !testing && Preferences.bool("app-lock")
    }

    var body: some Scene {
        WindowGroup {
            RootView(startLocked: startLocked)
                .environmentObject(model)
                .background(KeyboardDismissOnTap())
        }
    }
}
