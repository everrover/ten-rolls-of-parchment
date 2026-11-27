import Foundation

struct ModelInfo: Identifiable, Hashable {
    var id: String
    var name: String?
    var index: Double?
    var purpose: String?
    var quant: String?
    var size: String?
    var notes: String?
    var isDefault = false
    /// The server's short category (e.g. "general", "reasoning").
    var tag: String?
    var maxContext: Int?
    var ready = true
    /// Accepts photos (and possibly video): the server lists `vision: true` (or `multimodal: true`).
    var vision = false
    var isOnDevice: Bool { id == OnDeviceModel.id }

    var title: String { name ?? id }
    var isReasoning: Bool { tag == "reasoning" || (notes ?? "").localizedCaseInsensitiveContains("<think>") }
    /// "general · 4.6GB · 8K context · Q4_K_M"
    var meta: String {
        let context = maxContext.map { $0 >= 1024 ? "\(Int((Double($0) / 1024).rounded()))K context" : "\($0) context" }
        return [purpose, size, context, quant].compactMap { $0 }.filter { !$0.isEmpty }.joined(separator: " · ")
    }
}

struct ModelCatalog { var ready: [ModelInfo]; var unavailable: [ModelInfo] }
struct ModelTest { var reply: String; var seconds: Double }

/// Port of `src/models.js`: the user's existing model server, authenticated with `Authorization: Bearer` (plus legacy `x-model-token`).
enum ModelClient {
    static func baseURL(_ value: String) throws -> String {
        guard let components = URLComponents(string: value.trimmingCharacters(in: .whitespaces)), let scheme = components.scheme?.lowercased(),
              components.host?.isEmpty == false else { throw AppError(400, "Enter a valid model API base URL in Settings.") }
        guard ["http", "https"].contains(scheme), components.user == nil, components.password == nil, components.query == nil, components.fragment == nil,
              let url = components.url else {
            throw AppError(400, "Model URL must use HTTP or HTTPS without credentials, query, or fragment.")
        }
        var text = url.absoluteString
        while text.hasSuffix("/") { text.removeLast() }
        return text
    }

    private static func call(_ settings: Settings, path: String, method: String, body: Data? = nil) async throws -> Any {
        let base = try baseURL(settings.modelUrl)
        guard !settings.modelToken.isEmpty else { throw AppError(400, "Add the model API token in Settings.") }
        guard let url = URL(string: base + path) else { throw AppError(400, "Enter a valid model API base URL in Settings.") }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.httpBody = body
        request.timeoutInterval = 120
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        // Standard Bearer auth (e.g. FastAPI servers) plus the legacy x-model-token header for older servers.
        request.setValue("Bearer \(settings.modelToken)", forHTTPHeaderField: "Authorization")
        request.setValue(settings.modelToken, forHTTPHeaderField: "x-model-token")
        let data: Data, response: URLResponse
        do { (data, response) = try await URLSession.shared.data(for: request, delegate: RedirectPolicy(allowSameSite: false)) }
        catch { throw AppError(502, "Model API could not connect or timed out. Check the URL and local model server.") }
        if let http = response as? HTTPURLResponse, !(200...299).contains(http.statusCode) {
            // FastAPI-style servers explain failures in `detail` (e.g. "model 'x' is not downloaded"); show that when present.
            let detail = ((try? JSONSerialization.jsonObject(with: data)) as? [String: Any])?["detail"] as? String
            let suffix = detail.map { ": \($0.prefix(300))" } ?? ""
            if http.statusCode == 401 || http.statusCode == 403 {
                throw AppError(502, "Model server rejected the token (HTTP \(http.statusCode))\(suffix). Check the token in Settings.")
            }
            throw AppError(502, detail.map { "Model server: \($0.prefix(300)) (HTTP \(http.statusCode))." }
                ?? "Model API returned HTTP \(http.statusCode). Check the URL, token, and model availability.")
        }
        guard let json = try? JSONSerialization.jsonObject(with: data) else { throw AppError(502, "Model API returned invalid JSON.") }
        return json
    }

    private static func describe(_ value: Any?) -> String? {
        switch value {
        case let text as String: return text
        case let number as NSNumber: return number.stringValue
        default: return nil
        }
    }

    /// Reasoning models (e.g. DeepSeek-R1) wrap private chain-of-thought in <think> blocks; keep only the answer.
    static func stripReasoning(_ text: String) -> String {
        text.replacingOccurrences(of: #"(?is)<think>.*?(</think>|$)"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func number(_ value: Any?) -> Double? {
        (value as? NSNumber).flatMap { CFGetTypeID($0) == CFBooleanGetTypeID() ? nil : $0.doubleValue }.flatMap { $0.isFinite ? $0 : nil }
    }

    /// Ready models (server default first, then by index) and models listed but not installed (by index). Mirrors `listModelCatalog`.
    static func listCatalog(_ settings: Settings) async throws -> ModelCatalog {
        let data = try await call(settings, path: "/api/models", method: "GET")
        guard let values = (data as? [Any]) ?? ((data as? [String: Any])?["models"] as? [Any]) else {
            throw AppError(502, "Model API must return an array of models (or {models: [...]}).")
        }
        let all = values.compactMap { $0 as? [String: Any] }.filter { $0["id"] is String }.map { model in
            ModelInfo(id: model["id"] as! String, name: model["name"] as? String, index: number(model["index"]),
                      purpose: describe(model["purpose"]), quant: describe(model["quant"]), size: describe(model["size"]), notes: describe(model["notes"]),
                      isDefault: model["default"] as? Bool == true, tag: describe(model["label"]), maxContext: number(model["max_context"]).map { Int($0) },
                      ready: (model["downloaded"] as? Bool) != false && (model["available"] as? Bool) != false,
                      vision: model["vision"] as? Bool == true || model["multimodal"] as? Bool == true)
        }
        let byIndex: (ModelInfo, ModelInfo) -> Bool = { ($0.index ?? .infinity) < ($1.index ?? .infinity) }
        // Automatic choice: the server's default model first, then the lowest index.
        let ready = all.filter(\.ready).sorted { $0.isDefault != $1.isDefault ? $0.isDefault : byIndex($0, $1) }
        return ModelCatalog(ready: ready, unavailable: all.filter { !$0.ready }.sorted(by: byIndex))
    }

    static func listModels(_ settings: Settings) async throws -> [ModelInfo] { try await listCatalog(settings).ready }

    /// One tiny request so the user can compare speed and tone before choosing a model. Mirrors `testModel`.
    static func test(_ settings: Settings, modelId: String) async throws -> ModelTest {
        let started = Date()
        let body = try JSONSerialization.data(withJSONObject: ["model": modelId,
            "system_prompt": "You are a warm, concise journalling companion. Reply with one short sentence.",
            "prompt": "Suggest one gentle question to start a journal entry tonight."])
        let data = try await call(settings, path: "/api/complete", method: "POST", body: body)
        guard let reply = (data as? [String: Any])?["reply"] as? String else { throw AppError(502, "Model API returned no text in its reply field.") }
        let answer = stripReasoning(reply)
        return ModelTest(reply: answer.isEmpty ? "(only hidden reasoning was returned)" : String(answer.prefix(600)), seconds: Date().timeIntervalSince(started))
    }

    /// The model requests go to: the Apple on-device model when it is chosen (or when no server is set), else the chosen
    /// server model, else the server default. Mirrors `resolveModel`.
    static func resolve(_ settings: Settings, modelId: String? = nil) async throws -> ModelInfo {
        let requested = modelId ?? settings.modelId
        if OnDeviceModel.isSelected(requested) || (requested.isEmpty && settings.modelUrl.isEmpty && OnDeviceModel.isReady) { return OnDeviceModel.info }
        let models = try await listModels(settings)
        guard !models.isEmpty else { throw AppError(502, "No available models were returned by the model API.") }
        guard let model = requested.isEmpty ? models.first : models.first(where: { $0.id == requested }) else {
            throw AppError(400, "The selected model is unavailable. Refresh models in Settings and choose another.")
        }
        return model
    }

    /// One completion. `media` (mime type and bytes) is sent base64-encoded, only to server models that list `vision`.
    /// Pass `model` (from `resolve`) to skip listing models again. Mirrors `complete` in src/models.js.
    static func complete(_ settings: Settings, system: String, prompt: String, modelId: String? = nil,
                         media: [(mime: String, data: Data)] = [], model: ModelInfo? = nil) async throws -> (reply: String, modelUsed: String) {
        var chosen = model
        if chosen == nil { chosen = try await resolve(settings, modelId: modelId) }
        guard let model = chosen else { throw AppError(502, "No model is available.") }
        if model.isOnDevice {
            let reply = stripReasoning(try await OnDeviceModel.respond(system: system, prompt: prompt))
            guard !reply.isEmpty else { throw AppError(502, "The built-in model returned no text.") }
            return (reply, OnDeviceModel.title)
        }
        var request: [String: Any] = ["model": model.id, "system_prompt": system, "prompt": prompt]
        if !media.isEmpty && model.vision { request["media"] = media.map { ["type": $0.mime, "data": $0.data.base64EncodedString()] } }
        let data = try await call(settings, path: "/api/complete", method: "POST", body: try JSONSerialization.data(withJSONObject: request))
        guard let raw = (data as? [String: Any])?["reply"] as? String, !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
            throw AppError(502, "Model API returned no text in its reply field.")
        }
        let reply = stripReasoning(raw)
        guard !reply.isEmpty else { throw AppError(502, "Model reply contained only hidden reasoning. Try another model in Settings.") }
        return (reply, model.id)
    }
}

/// Model requests never follow redirects (a redirect could carry the token elsewhere).
final class RedirectPolicy: NSObject, URLSessionTaskDelegate {
    let allowSameSite: Bool
    init(allowSameSite: Bool) { self.allowSameSite = allowSameSite }
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
                    newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) {
        guard allowSameSite, let from = task.originalRequest?.url?.host, let to = request.url?.host, request.url?.scheme == "https", from == to else {
            completionHandler(nil); return
        }
        completionHandler(request)
    }
}
