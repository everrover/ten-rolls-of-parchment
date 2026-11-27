import SwiftUI
import UniformTypeIdentifiers
import LocalAuthentication

struct SettingsView: View {
    @EnvironmentObject private var model: AppModel
    @Environment(\.palette) private var palette
    @State private var url = ""
    @State private var token = ""
    @State private var connection: (ok: Bool, text: String)?
    @State private var connecting = false
    @State private var catalog: ModelCatalog?
    @State private var catalogError: String?
    @State private var tests: [String: String] = [:]
    @State private var exportCredentials = false
    @State private var exportMedia = true
    @State private var shareSystem = ""
    @State private var sharePrompt = ""
    @State private var applySettings = true
    @State private var importCredentials = false
    @State private var importing = false
    @State private var exportURL: URL?
    @State private var summary: String?

    /// Settings sections, numbered like the web app; only one is open at a time.
    enum Pane: Int, CaseIterable, Identifiable {
        case display, writing, privacy, connection, model, summaries, prompts, data, about
        var id: Int { rawValue }
        var title: String { ["Display", "Writing", "Privacy", "Local AI connection", "Model", "Summaries & Ask AI", "AI prompts", "Local data", "About"][rawValue] }
    }
    @State private var open: Pane? = .display
    @State private var promptTab = PromptTab.ask
    @State private var summarizeStatus: (ok: Bool, text: String)?
    /// Every AI prompt, one tab each: a system prompt, plus a prompt template for the share drafts.
    enum PromptTab: String, CaseIterable, Identifiable {
        case ask = "Ask AI", note = "Entry notes", media = "Photos & video", day = "Daily", week = "Weekly", instagram = "Instagram", twitter = "X (Twitter)"
        var id: String { rawValue }
        var system: WritableKeyPath<Settings, String> {
            switch self { case .ask: \.askSystem; case .note: \.noteSystem; case .media: \.mediaSystem; case .day: \.daySystem; case .week: \.weekSystem
                case .instagram: \.shareInstagramSystem; case .twitter: \.shareTwitterSystem }
        }
        var prompt: WritableKeyPath<Settings, String>? { switch self { case .instagram: \.shareInstagramPrompt; case .twitter: \.shareTwitterPrompt; default: nil } }
        var note: String {
            switch self {
            case .ask: "Used by the Ask AI chat in the Search tab. The journal context, the conversation so far and your question are added after it."
            case .note: "Instructions for the AI notes of one entry. Keep the “Summary:” and “Tags:” lines so the reply can be read."
            case .media: "Instructions for describing one photo or video (sent one at a time, only to models that accept images)."
            case .day: "Instructions for the summary of a finished day. The day’s entries (or their notes) are added after it."
            case .week: "Instructions for the weekly summary posted to your feed. The daily summaries and entries are added after it."
            case .instagram, .twitter: "Placeholders: {{text}} the entry, {{mood}}, {{tags}} its #tags, {{date}}, {{media}} (e.g. “2 photos”). The entry is added even without {{text}}."
            }
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 10) {
                ForEach(Pane.allCases) { section in accordion(section) }
            }
            .padding(16)
            .frame(maxWidth: 760)
            .frame(maxWidth: .infinity)
        }
        .background(palette.canvas)
        .tint(palette.emphasis)
        .navigationTitle("Settings")
        .onAppear {
            loadPrompts()
            url = model.settings.modelUrl
            if !model.settings.modelUrl.isEmpty && catalog == nil { Task { await loadCatalog() } }
        }
        .onChange(of: promptTab) { _, _ in loadPrompts() }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.zip]) { result in
            switch result {
            case .success(let file):
                do { summary = try model.importBackup(file, applySettings: applySettings, importCredentials: importCredentials).text; model.notify("Backup imported.") }
                catch { model.fail(error) }
            case .failure(let error): model.fail(error)
            }
        }
        .sheet(item: $exportURL) { ShareSheet(items: [$0]).presentationDetents([.medium, .large]) }
    }

    private func accordion(_ section: Pane) -> some View {
        let isOpen = open == section
        return VStack(alignment: .leading, spacing: 0) {
            Button { withAnimation(.easeOut(duration: 0.2)) { open = isOpen ? nil : section } } label: {
                HStack(spacing: 12) {
                    Text(String(format: "%02d", section.rawValue)).font(Fonts.mono(12, bold: true)).foregroundStyle(palette.muted)
                    Text(section.title).font(Fonts.text(16, bold: true)).foregroundStyle(isOpen ? palette.emphasis : palette.ink)
                    Spacer()
                    Image(systemName: isOpen ? "minus" : "plus").foregroundStyle(palette.muted)
                }
                .padding(.horizontal, 16).padding(.vertical, 14)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(isOpen ? .isSelected : [])
            .accessibilityHint(isOpen ? "Collapses this section" : "Opens this section and closes the others")
            if isOpen {
                VStack(alignment: .leading, spacing: 14) { content(section) }
                    .font(Fonts.text(15))
                    .padding(.horizontal, 16).padding(.bottom, 18)
            }
        }
        .card(palette, radius: 10)
    }

    private func note(_ text: String) -> some View { Text(text).font(Fonts.text(12)).foregroundStyle(palette.muted).fixedSize(horizontal: false, vertical: true) }

    @ViewBuilder private func content(_ section: Pane) -> some View {
        switch section {
        case .display:
            Picker("Mode", selection: Binding(get: { ThemePreference.value }, set: { model.setTheme($0) })) { Text("Dark").tag("dark"); Text("Light").tag("light") }
                .pickerStyle(.segmented)
            Text("Accent colour").font(Fonts.text(13, bold: true))
            Flow(spacing: 8) {
                ForEach(Accent.all) { accent in
                    let on = model.palette.accent == accent.id
                    Button { model.setAccent(accent.id) } label: {
                        HStack(spacing: 6) {
                            Circle().fill(Color(hex: accent.dark.fill)).frame(width: 16, height: 16).overlay(Circle().strokeBorder(palette.line))
                            Text(accent.label).font(Fonts.text(13, bold: on))
                        }
                        .padding(.horizontal, 10).padding(.vertical, 5)
                        .foregroundStyle(on ? palette.emphasis : palette.ink)
                        .overlay(Capsule().strokeBorder(on ? palette.emphasis : palette.line))
                    }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(on ? .isSelected : [])
                }
            }
        case .writing:
            Text("Daily word goal").font(Fonts.text(13, bold: true))
            Picker("Daily word goal", selection: Binding(get: { model.settings.dailyGoal }, set: { value in model.update { $0.dailyGoal = value } })) {
                ForEach(Settings.goalOptions, id: \.self) { Text("\($0)").tag($0) }
            }
            .pickerStyle(.segmented)
            note("Words per day, counting every entry. Progress and streaks are on the Stats tab.")
            Toggle("Add my location to new entries", isOn: Binding(get: { model.geotag }, set: { model.setGeotag($0) }))
            note("New entries get the place you are in (iOS asks the first time). Tap Locate in an entry to add or update it; weather is chosen by hand. Kept on this device.")
        case .summaries:
            note("Your model keeps short notes so it can answer questions about long stretches of your journal within its context window: AI notes for each entry of the last 14 days (a summary, topic tags, and a description of each photo, and of a video when it fits the model), a summary of each finished day, and a weekly summary with the three most interesting moments, posted to your feed when the week (Monday–Sunday) ends.")
            Toggle("Summarize automatically", isOn: Binding(get: { model.settings.autoSummaries }, set: { value in model.update { $0.autoSummaries = value } }))
            note("Runs while the app is open: entry text and photos go only to your model server, or stay on the device with the Apple on-device model (text only). Nothing is shared outside the app.")
            HStack {
                Button { Task { await summarizeNow() } } label: { HStack { if model.summarizing { ProgressView() }; Text(model.summarizing ? "Summarizing…" : "Summarize now") } }
                    .themedButton(small: true).disabled(model.summarizing || !model.canSummarize)
                Spacer()
            }
            if let summarizeStatus { Text(summarizeStatus.text).font(Fonts.text(13)).foregroundStyle(summarizeStatus.ok ? palette.accentInk : palette.danger) }
            HStack {
                Text("Ask AI context size").font(Fonts.text(13, bold: true))
                Spacer()
                Picker("Ask AI context size", selection: Binding(get: { model.settings.askBudget }, set: { value in model.update { $0.askBudget = value } })) {
                    ForEach(Settings.askBudgets, id: \.self) { Text($0 == 0 ? "Automatic" : "\($0.formatted()) characters").tag($0) }
                }
                .labelsHidden()
            }
            note("How much journal text one question may send (automatic: from the model’s context size; 2,500 for the on-device model). Without filters a question covers the last 7 days (at most 24 entries); add “last 3 months”, “in 2025”, mood:great, weather:rainy, place:Lisbon or #tags to change that. The instructions for each summary are in AI prompts.")
        case .privacy:
            Toggle("Lock with \(biometryName)", isOn: Binding(get: { model.appLock }, set: toggleLock))
            note("Asks for \(biometryName) (or your passcode) when the app opens or returns from the background. The journal is also hidden in the app switcher.")
        case .connection:
            note("Used by the Ask AI chat (Search tab), “Draft with AI” when sharing a short entry, and — while automatic summaries are on — AI notes and daily/weekly summaries. With no server, the Apple on-device model is used where available.")
            TextField("http://192.168.1.20:8000", text: $url).keyboardType(.URL).textInputAutocapitalization(.never).autocorrectionDisabled().field(palette)
            SecureField(model.settings.modelToken.isEmpty ? "Bearer token" : "•••••• saved — leave blank to keep", text: $token).field(palette)
            Button(connecting ? "Connecting…" : "Save & connect", action: connect).themedButton(.primary, small: true).disabled(connecting)
            if let connection { Text(connection.text).foregroundStyle(connection.ok ? palette.accentInk : palette.danger).font(Fonts.text(13)) }
            note("On a phone, localhost is the phone itself: use your computer’s LAN address or .local name. Plain HTTP is allowed only to local-network hosts.")
        case .model:
            modelRow(OnDeviceModel.info, onDevice: true)
            Divider().overlay(palette.line)
            Button { model.update { $0.modelId = "" } } label: {
                HStack { Text("Automatic (server default)"); Spacer(); if model.settings.modelId.isEmpty { Image(systemName: "checkmark").foregroundStyle(palette.emphasis) } }
            }
            .buttonStyle(.plain)
            if let catalog {
                ForEach(catalog.ready) { info in Divider().overlay(palette.line); modelRow(info, onDevice: false) }
                if !catalog.unavailable.isEmpty {
                    DisclosureGroup("Not installed on the server (\(catalog.unavailable.count))") { ForEach(catalog.unavailable) { Text($0.title).foregroundStyle(palette.muted) } }
                }
            } else if let catalogError { note(catalogError) }
        case .prompts:
            note("Ask AI and share drafts run only when you ask. Notes and summaries run on their own only while “Summarize automatically” is on.")
            Picker("Prompt", selection: $promptTab) { ForEach(PromptTab.allCases) { Text($0.rawValue).tag($0) } }.pickerStyle(.menu)
            Text("System prompt").font(Fonts.text(13, bold: true))
            TextEditor(text: $shareSystem).font(Fonts.mono(13)).frame(minHeight: 120).scrollContentBackground(.hidden).field(palette)
            if promptTab.prompt != nil {
                Text("Prompt").font(Fonts.text(13, bold: true))
                TextEditor(text: $sharePrompt).font(Fonts.mono(13)).frame(minHeight: 180).scrollContentBackground(.hidden).field(palette)
            }
            note(promptTab.note)
            HStack {
                Button("Save", action: savePrompts).themedButton(.primary, small: true).disabled(!promptsChanged)
                Button("Restore defaults", action: restorePrompts).themedButton(small: true)
            }
        case .data:
            Toggle("Include the model token (unencrypted)", isOn: $exportCredentials)
            Toggle("Include photos and videos", isOn: $exportMedia)
            Button("Export backup ZIP") {
                do { exportURL = try model.exportBackup(includeCredentials: exportCredentials, includeMedia: exportMedia) } catch { model.fail(error) }
            }
            .themedButton(small: true)
            Divider().overlay(palette.line)
            Toggle("Apply the backup’s settings", isOn: $applySettings)
            Toggle("Also import a model token", isOn: $importCredentials).disabled(!applySettings)
            Button("Import backup ZIP…") { importing = true }.themedButton(small: true)
            if let summary { Text(summary).font(Fonts.text(13)) }
            note("The same ZIP format as the web app, so journals move both ways (AirDrop, Files, iCloud Drive). Import merges by entry: where both sides have an entry, the more recently edited copy wins. Nothing is deleted.")
        case .about:
            LabeledContent("Version", value: Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "—")
            note("\(Brand.name) keeps everything on this device. It talks to the network only when you connect your own model server.")
        }
    }

    private var promptsChanged: Bool {
        shareSystem != model.settings[keyPath: promptTab.system] || (promptTab.prompt.map { sharePrompt != model.settings[keyPath: $0] } ?? false)
    }

    private func summarizeNow() async {
        summarizeStatus = nil
        let result = await model.runSummaries(manual: true)
        if let reason = result.reason { summarizeStatus = (false, reason) }
        else { summarizeStatus = (true, "Made \(result.done) note\(result.done == 1 ? "" : "s") or summar\(result.done == 1 ? "y" : "ies")\(result.pending > 0 ? "; \(result.pending) still to do (run again)" : "; all up to date").") }
    }

    private var biometryName: String {
        let context = LAContext()
        _ = context.canEvaluatePolicy(.deviceOwnerAuthenticationWithBiometrics, error: nil)
        switch context.biometryType { case .faceID: return "Face ID"; case .touchID: return "Touch ID"; case .opticID: return "Optic ID"; default: return "passcode" }
    }

    private func toggleLock(_ on: Bool) {
        guard on else { model.setAppLock(false); return }
        let context = LAContext()
        var error: NSError?
        guard context.canEvaluatePolicy(.deviceOwnerAuthentication, error: &error) else { model.notify("Set a device passcode first to lock the journal.", error: true); return }
        context.evaluatePolicy(.deviceOwnerAuthentication, localizedReason: "Lock your journal") { success, _ in
            Task { @MainActor in if success { model.setAppLock(true) } }
        }
    }

    private func loadPrompts() {
        shareSystem = model.settings[keyPath: promptTab.system]
        sharePrompt = promptTab.prompt.map { model.settings[keyPath: $0] } ?? ""
    }

    private func restorePrompts() {
        let defaults = Settings()
        shareSystem = defaults[keyPath: promptTab.system]
        sharePrompt = promptTab.prompt.map { defaults[keyPath: $0] } ?? ""
    }

    private func savePrompts() {
        let blank = { (text: String) in text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
        guard !blank(shareSystem), promptTab.prompt == nil || !blank(sharePrompt) else {
            model.notify("AI prompts cannot be empty. Use Restore defaults instead.", error: true); return
        }
        let (system, prompt, tab) = (shareSystem, sharePrompt, promptTab)
        model.update { settings in
            settings[keyPath: tab.system] = system
            if let key = tab.prompt { settings[keyPath: key] = prompt }
        }
        model.notify("\(tab.rawValue) prompts saved.")
    }

    private func connect() {
        connecting = true; connection = nil
        let trimmed = url.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty, let error = (Result { try ModelClient.baseURL(trimmed) }.failure) { connection = (false, error.localizedDescription); connecting = false; return }
        model.update { $0.modelUrl = trimmed; if !token.isEmpty { $0.modelToken = token } }
        token = ""
        Task {
            if trimmed.isEmpty { connection = (false, "Model connection cleared."); catalog = nil } else { await loadCatalog() }
            connecting = false
        }
    }

    private func loadCatalog() async {
        do {
            let result = try await ModelClient.listCatalog(model.settings)
            catalog = result; catalogError = nil
            connection = (true, "Connected · \(result.ready.count) of \(result.ready.count + result.unavailable.count) models ready")
        } catch {
            catalog = nil; catalogError = (error as? AppError)?.message ?? error.localizedDescription
            connection = (false, catalogError!)
        }
    }

    @ViewBuilder private func modelRow(_ info: ModelInfo, onDevice: Bool) -> some View {
        let chosen = model.settings.modelId == info.id
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(info.title).font(Fonts.text(15, bold: true))
                if info.isDefault { Text("SERVER DEFAULT").font(Fonts.mono(10, bold: true)).foregroundStyle(palette.emphasis) }
                Spacer()
                if chosen { Image(systemName: "checkmark").foregroundStyle(palette.emphasis) }
            }
            if !info.meta.isEmpty { Text(info.meta).font(Fonts.text(12)).foregroundStyle(palette.muted) }
            if onDevice, case .unavailable(let reason) = OnDeviceModel.status { Text(reason).font(Fonts.text(12)).foregroundStyle(palette.muted) }
            else {
                HStack {
                    Button("Test") { Task { await test(info, onDevice: onDevice) } }.buttonStyle(.bordered)
                    Button(chosen ? "In use" : "Use this model") { model.update { $0.modelId = info.id } }.buttonStyle(.borderedProminent).disabled(chosen)
                }
            }
            if let reply = tests[info.id] { Text(reply).font(Fonts.text(13)).italic() }
        }
        .padding(.vertical, 4)
    }

    private func test(_ info: ModelInfo, onDevice: Bool) async {
        tests[info.id] = "Testing…"
        do {
            let result = onDevice ? try await OnDeviceModel.test() : try await ModelClient.test(model.settings, modelId: info.id)
            tests[info.id] = String(format: "%.1f s · ", result.seconds) + result.reply
        } catch { tests[info.id] = (error as? AppError)?.message ?? error.localizedDescription }
    }
}

private extension Result {
    var failure: Failure? { if case .failure(let error) = self { return error }; return nil }
}

extension Color {
    init(hex: UInt32) { self.init(red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255, blue: Double(hex & 0xFF) / 255) }
}
