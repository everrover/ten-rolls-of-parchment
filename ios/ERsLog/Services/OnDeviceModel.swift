import Foundation
#if canImport(FoundationModels)
import FoundationModels
#endif

/// Apple's built-in language model (the Foundation Models framework, iOS 26+ on Apple Intelligence devices).
/// It lives in the system, so it adds nothing to the app's download size or memory budget, and it gets no tools.
/// Used by Ask AI, share drafts and summaries when it is chosen (or when no model server is set). It reads text only.
enum OnDeviceModel {
    static let id = "apple-on-device"
    static let title = "Apple on-device model"

    enum Status: Equatable {
        case ready
        /// Why it cannot be used, in words for the settings screen.
        case unavailable(String)
    }

    static var status: Status {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            switch SystemLanguageModel.default.availability {
            case .available: return .ready
            case .unavailable(let reason):
                switch reason {
                case .deviceNotEligible: return .unavailable("This device does not support Apple Intelligence.")
                case .appleIntelligenceNotEnabled: return .unavailable("Turn on Apple Intelligence in Settings to use the built-in model.")
                case .modelNotReady: return .unavailable("The built-in model is still downloading. Try again later.")
                @unknown default: return .unavailable("The built-in model is not available right now.")
                }
            }
        }
        #endif
        return .unavailable("Needs iOS 26 or later on a device with Apple Intelligence.")
    }

    static var isReady: Bool { status == .ready }

    static var info: ModelInfo {
        var model = ModelInfo(id: id, name: title, purpose: "private · works offline", size: "built into iOS", notes: nil,
                              tag: "general", maxContext: 4096, ready: isReady)
        model.notes = "Runs on this device with no download and works offline. Its context window is small (about 4K tokens)."
        return model
    }

    /// Whether a model choice means the on-device model.
    static func isSelected(_ modelId: String) -> Bool { modelId == id }

    /// Runs one prompt. Throws a user-readable `AppError` when the model is unavailable or refuses.
    static func respond(system: String, prompt: String) async throws -> String {
        #if canImport(FoundationModels)
        if #available(iOS 26.0, *) {
            guard isReady else { if case .unavailable(let reason) = status { throw AppError(503, reason) }; throw AppError(503, "The built-in model is not available.") }
            let session = LanguageModelSession(model: .default, instructions: system)
            do {
                let response = try await session.respond(to: prompt, options: GenerationOptions(temperature: 0.4, maximumResponseTokens: 1000))
                return response.content
            } catch let error as LanguageModelSession.GenerationError {
                if case .exceededContextWindowSize = error { throw AppError(413, "That was too long for the built-in model.") }
                if case .guardrailViolation = error { throw AppError(422, "The built-in model declined this text. Try the model server instead.") }
                if case .unsupportedLanguageOrLocale = error { throw AppError(422, "The built-in model does not support this language.") }
                throw AppError(502, "The built-in model could not answer: \(error.localizedDescription)")
            }
        }
        #endif
        throw AppError(503, "The built-in model needs iOS 26 or later on a device with Apple Intelligence.")
    }

    struct ContextOverflow: Error {}

    /// One tiny request, like the server's Test button.
    static func test() async throws -> ModelTest {
        let started = Date()
        let answer = ModelClient.stripReasoning(try await respond(system: "You are a warm, concise journalling companion. Reply with one short sentence.",
                                                                  prompt: "Suggest one gentle question to start a journal entry tonight."))
        return ModelTest(reply: answer.isEmpty ? "(no text was returned)" : String(answer.prefix(600)), seconds: Date().timeIntervalSince(started))
    }
}
