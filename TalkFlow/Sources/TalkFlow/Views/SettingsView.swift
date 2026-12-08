import SwiftUI
import AVFoundation

struct SettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var selectedDestination: SettingsDestination = .overview

    init(initialTab: Int = 0) {
        let destination = SettingsDestination.legacyTab(initialTab)
        _selectedDestination = State(initialValue: destination)
    }

    private var visibleDestinations: [SettingsDestination] {
        appState.settings.uiComplexity == .simple
            ? [.overview, .dictation, .vocabulary, .updates]
            : SettingsDestination.allCases
    }

    var body: some View {
        NavigationSplitView {
            VStack(alignment: .leading, spacing: 16) {
                HStack(spacing: 10) {
                    TalkFlowLogo(size: 28)
                    VStack(alignment: .leading, spacing: 1) {
                        Text("TalkFlo")
                            .font(.title3.bold())
                        Text("Mac dictation")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                .padding(.top, 8)

                Picker("Mode", selection: $appState.settings.uiComplexity) {
                    Text("Simple").tag(UIComplexity.simple)
                    Text("Power").tag(UIComplexity.powerUser)
                }
                .pickerStyle(.segmented)

                VStack(spacing: 4) {
                    ForEach(visibleDestinations) { destination in
                        SettingsSidebarItem(
                            title: destination.title,
                            icon: destination.icon,
                            isSelected: selectedDestination == destination
                        ) {
                            selectedDestination = destination
                        }
                    }
                }

                Spacer()

                Text(sidebarFooterText)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(16)
            .navigationSplitViewColumnWidth(min: 190, ideal: 210, max: 240)
        } detail: {
            Group {
                switch selectedDestination {
                case .overview:
                    SettingsOverviewView()
                case .dictation:
                    DictationSettingsView()
                case .hotkeys:
                    HotkeySettingsView()
                case .vocabulary:
                    VocabularySnippetsSettingsView()
                case .updates:
                    UpdatesSettingsView()
                }
            }
            .background(Color(nsColor: .windowBackgroundColor))
        }
        .frame(width: 820, height: 640)
        .onAppear {
            normalizeDestinationForCurrentMode()
        }
        .onChange(of: appState.settings.uiComplexity) { _ in
            normalizeDestinationForCurrentMode()
            appState.saveSettings()
        }

    }

    private var sidebarFooterText: String {
        appState.settings.uiComplexity == .simple
            ? "Simple mode keeps daily controls visible."
            : "Power mode shows every advanced control."
    }

    private func normalizeDestinationForCurrentMode() {
        if !visibleDestinations.contains(selectedDestination) {
            selectedDestination = .overview
        }
    }
}

enum WhisperModelPreset: String, CaseIterable, Identifiable {
    case fast
    case balanced
    case mostAccurate

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .fast: return "Fast"
        case .balanced: return "Balanced"
        case .mostAccurate: return "Most Accurate"
        }
    }

    var helpText: String {
        switch self {
        case .fast: return "Fastest response, lighter accuracy."
        case .balanced: return "Recommended for daily dictation."
        case .mostAccurate: return "Better accuracy, slower and heavier."
        }
    }

    func modelName(englishOnly: Bool) -> String {
        switch self {
        case .fast:
            return englishOnly ? "tiny.en" : "tiny"
        case .balanced:
            return englishOnly ? "small.en" : "small"
        case .mostAccurate:
            return englishOnly ? "medium.en" : "medium"
        }
    }

    static func preset(for modelName: String) -> WhisperModelPreset {
        switch modelName {
        case "tiny", "tiny.en", "base", "base.en":
            return .fast
        case "medium", "medium.en", "large-v3", "large-v3-turbo", "large-v3-turbo-quantized":
            return .mostAccurate
        default:
            return .balanced
        }
    }
}

enum SettingsDestination: Int, CaseIterable, Identifiable {
    case overview
    case dictation
    case hotkeys
    case vocabulary
    case updates

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .overview: return "Overview"
        case .dictation: return "Dictation"
        case .hotkeys: return "Hotkeys"
        case .vocabulary: return "Vocabulary"
        case .updates: return "Updates"
        }
    }

    var icon: String {
        switch self {
        case .overview: return "rectangle.grid.2x2"
        case .dictation: return "mic"
        case .hotkeys: return "keyboard"
        case .vocabulary: return "doc.text.magnifyingglass"
        case .updates: return "arrow.triangle.2.circlepath"
        }
    }

    static func legacyTab(_ tab: Int) -> SettingsDestination {
        switch tab {
        case 0: return .dictation
        case 1: return .dictation
        case 2: return .hotkeys
        case 3: return .vocabulary
        case 4: return .overview
        default: return .overview
        }
    }
}

struct SettingsSidebarItem: View {
    let title: String
    let icon: String
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                Image(systemName: icon)
                    .font(.system(size: 14, weight: .medium))
                    .frame(width: 18)
                Text(title)
                    .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                Spacer()
            }
            .foregroundStyle(isSelected ? .primary : .secondary)
            .padding(.horizontal, 10)
            .padding(.vertical, 8)
            .background(
                RoundedRectangle(cornerRadius: 8)
                    .fill(isSelected ? Color.accentColor.opacity(0.16) : Color.clear)
            )
        }
        .buttonStyle(.plain)
    }
}

// MARK: - Subtle utility background used by lightweight popups
struct DotGridBackground: View {
    var body: some View {
        Canvas { context, size in
            let dotSpacing: CGFloat = 28
            let dotSize: CGFloat = 1
            let cols = Int(size.width / dotSpacing) + 1
            let rows = Int(size.height / dotSpacing) + 1
            for c in 0..<cols {
                for r in 0..<rows {
                    let rect = CGRect(
                        x: CGFloat(c) * dotSpacing,
                        y: CGFloat(r) * dotSpacing,
                        width: dotSize,
                        height: dotSize
                    )
                    context.fill(Path(ellipseIn: rect), with: .color(Color.primary.opacity(0.025)))
                }
            }
        }
    }
}

// MARK: - Settings Card UI Container
struct SettingsCard<Content: View>: View {
    let title: String
    let content: Content
    
    init(_ title: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.content = content()
    }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(title)
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(.primary)
            
            content
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.72))
        .cornerRadius(8)
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}

struct SettingsSection<Content: View>: View {
    let title: String
    let subtitle: String?
    let content: Content

    init(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }

            content
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .controlBackgroundColor).opacity(0.68))
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .overlay(
            RoundedRectangle(cornerRadius: 8)
                .stroke(Color.primary.opacity(0.07), lineWidth: 1)
        )
    }
}

struct SettingsRow<Content: View>: View {
    let title: String
    let subtitle: String?
    let content: Content

    init(_ title: String, subtitle: String? = nil, @ViewBuilder content: () -> Content) {
        self.title = title
        self.subtitle = subtitle
        self.content = content()
    }

    var body: some View {
        HStack(alignment: .center, spacing: 16) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline)
                    .fontWeight(.medium)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 20)
            content
        }
        .padding(.vertical, 4)
    }
}

struct StatusPill: View {
    let text: String
    let color: Color

    var body: some View {
        Text(text)
            .font(.caption)
            .fontWeight(.semibold)
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(color.opacity(0.16))
            .foregroundStyle(color)
            .clipShape(Capsule())
    }
}

struct MetricTile: View {
    let title: String
    let value: String
    let icon: String

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(.secondary)
            Text(value)
                .font(.title3.bold())
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.55))
        .clipShape(RoundedRectangle(cornerRadius: 8))
    }
}

// MARK: - Updates Settings
struct UpdatesSettingsCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Releases").font(.headline)
            Text("Updates are installed manually. Check the release notes and build instructions on GitHub.")
            Link("View GitHub releases", destination: URL(string: "https://github.com/Biplavn/talkflo/releases")!)
        }.padding()
    }
}

struct SettingsOverviewView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            Text("TalkFlo").font(.largeTitle.bold())
            Text("Free, open-source dictation for your Mac.").font(.title2)
            Text("No account is needed. Download a speech model once, then dictate locally, without word limits.")
            Text("Choose your model and language in Dictation. Microphone and Accessibility permissions are needed to dictate into other apps.")
            Link("Source code and releases", destination: URL(string: "https://github.com/Biplavn/talkflo")!)
        }.padding(28)
    }
}

struct DictationSettingsView: View {
    @EnvironmentObject var appState: AppState

    private var secondaryPickerTitle: String {
        switch appState.settings.transcriptionMode {
        case .native: return "Language"
        case .translation: return "Speak"
        case .codeSwitch: return "Spoken Style"
        }
    }

    private var outputModeHint: String {
        switch appState.settings.transcriptionMode {
        case .native:
            return "Clean dictation in the selected language."
        case .translation:
            return "Translates speech into English output."
        case .codeSwitch:
            return appState.settings.asItIsSpokenStyle == .hinglish || appState.settings.asItIsSpokenStyle == .autoMixed
                ? "Types mixed English + Hindi the way you chat. Example: Sure man. Karta hu call."
                : appState.settings.asItIsSpokenStyle.description
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                pageHeader(
                    title: "Dictation",
                    subtitle: "Choose output style, model, shortcuts, and system behavior."
                )

                SettingsSection("Output", subtitle: outputModeHint) {
                    SettingsRow("Output Mode", subtitle: "Native, Translate, or preserve speech as-is.") {
                        Picker("Output Mode", selection: Binding(
                            get: { appState.settings.transcriptionMode },
                            set: { newMode in
                                appState.settings.applyOutputModeDefaults(newMode)
                                saveAndConfigure()
                            }
                        )) {
                            ForEach(TranscriptionMode.allCases, id: \.self) { mode in
                                Text(mode.displayName).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 320)
                    }

                    Divider()

                    SettingsRow(secondaryPickerTitle) {
                        secondaryPicker
                            .frame(width: 220)
                    }
                }

                SettingsSection("Cleanup", subtitle: "Dictation preserves your wording. For optional local cleanup, open a result in History and choose Clean Up.") {
                    Text("Your original stays in History.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                SettingsSection("Model", subtitle: "Use multilingual models for Hindi, Hinglish, Translate, and Auto / Mixed.") {
                    SettingsRow("Whisper Model", subtitle: modelHelpText) {
                        modelPicker
                    }

                    HStack {
                        StatusPill(text: modelStatusText, color: modelStatusColor)
                        Spacer()
                        Button(appState.transcriptionEngine.modelState == .notLoaded ? "Download Model" : "Reload Model") {
                            Task { await appState.transcriptionEngine.reloadModel() }
                        }
                    }
                }

                SettingsSection("Permissions & Shortcuts") {
                    PermissionRow(
                        title: "Microphone",
                        description: "Required to capture your voice for transcription",
                        systemImage: "mic.fill",
                        isGranted: appState.hasMicrophonePermission,
                        action: {
                            Task { @MainActor in
                                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                                    appState.hasMicrophonePermission = await appState.audioEngine.requestPermission()
                                } else {
                                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                                }
                            }
                        }
                    )
                    PermissionRow(
                        title: "Accessibility",
                        description: "Required to insert text into other applications",
                        systemImage: "accessibility",
                        isGranted: appState.hasAccessibilityPermission,
                        action: {
                            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                        }
                    )

                    HStack {
                        Button {
                            NSApp.activate(ignoringOtherApps: true)
                            NotificationCenter.default.post(name: .showOnboarding, object: nil)
                        } label: {
                            Label("Onboarding", systemImage: "info.circle")
                        }
                    }
                }
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
        .onChange(of: appState.settings.removeFillerWords) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.autoPunctuation) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.autoCapitalization) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.smartPunctuationEnabled) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.whisperModel) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.language) { _ in saveAndConfigure() }
        .onChange(of: appState.settings.translationSourceLanguage) { _ in saveAndConfigure() }
        .onChange(of: appState.settings.asItIsSpokenStyle) { _ in
            appState.settings.applyAsItIsStyleDefaults()
            saveAndConfigure()
        }
    }

    @ViewBuilder
    private var secondaryPicker: some View {
        switch appState.settings.transcriptionMode {
        case .native:
            Picker("Language", selection: $appState.settings.language) {
                Text("Auto-detect").tag("auto")
                Text("English").tag("en")
                Text("Hindi (हिन्दी)").tag("hi")
                Text("Spanish").tag("es")
                Text("French").tag("fr")
                Text("German").tag("de")
                Text("Italian").tag("it")
                Text("Portuguese").tag("pt")
                Text("Dutch").tag("nl")
                Text("Japanese").tag("ja")
                Text("Korean").tag("ko")
                Text("Chinese").tag("zh")
            }
            .pickerStyle(.menu)
        case .translation:
            Picker("Speak", selection: $appState.settings.translationSourceLanguage) {
                Text("Auto-detect").tag("auto")
                Text("English").tag("en")
                Text("Hindi").tag("hi")
                Text("Spanish").tag("es")
                Text("French").tag("fr")
                Text("German").tag("de")
                Text("Italian").tag("it")
                Text("Portuguese").tag("pt")
                Text("Japanese").tag("ja")
                Text("Korean").tag("ko")
                Text("Chinese").tag("zh")
            }
            .pickerStyle(.menu)
        case .codeSwitch:
            Picker("Spoken Style", selection: $appState.settings.asItIsSpokenStyle) {
                ForEach(AsItIsSpokenStyle.allCases, id: \.self) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var modelChoices: [String] {
        needsEnglishOnlyModel ? ["tiny.en", "base.en", "small.en", "medium.en", "large-v3-turbo"] : ["tiny", "base", "small", "medium", "large-v3", "large-v3-turbo"]
    }

    private var visibleModelChoices: [String] {
        modelChoices.contains(appState.settings.whisperModel)
            ? modelChoices
            : [appState.settings.whisperModel] + modelChoices
    }

    @ViewBuilder
    private var modelPicker: some View {
        if appState.settings.uiComplexity == .simple {
            Picker("Whisper Model", selection: Binding(
                get: { WhisperModelPreset.preset(for: appState.settings.whisperModel) },
                set: { preset in
                    appState.settings.whisperModel = preset.modelName(englishOnly: needsEnglishOnlyModel)
                    saveAndConfigure()
                }
            )) {
                ForEach(WhisperModelPreset.allCases) { preset in
                    Text(preset.displayName).tag(preset)
                }
            }
            .pickerStyle(.segmented)
            .frame(width: 320)
        } else {
            Picker("Whisper Model", selection: $appState.settings.whisperModel) {
                ForEach(visibleModelChoices, id: \.self) { model in
                    Text(model).tag(model)
                }
            }
            .pickerStyle(.menu)
            .frame(width: 220)
        }
    }

    private var needsEnglishOnlyModel: Bool {
        switch appState.settings.transcriptionMode {
        case .native:
            return appState.settings.language == "en"
        case .translation:
            return false
        case .codeSwitch:
            return appState.settings.asItIsSpokenStyle == .english
        }
    }

    private var modelHelpText: String {
        if appState.settings.uiComplexity == .simple {
            return WhisperModelPreset.preset(for: appState.settings.whisperModel).helpText
        }
        return needsEnglishOnlyModel ? "English-only models are smaller and faster." : "Multilingual model recommended."
    }

    private var modelStatusText: String {
        if appState.transcriptionEngine.isModelLoading { return "Loading" }
        return appState.transcriptionEngine.modelState == .ready ? "Ready" : "Not ready"
    }

    private var modelStatusColor: Color {
        appState.transcriptionEngine.modelState == .ready ? .green : .orange
    }

    private func saveAndConfigure() {
        appState.saveSettings()
        appState.transcriptionEngine.configureMode(from: appState.settings)
    }
}

struct UpdatesSettingsView: View {
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                pageHeader(
                    title: "Updates",
                    subtitle: "View release notes and manual updates on GitHub."
                )
                UpdatesSettingsCard()
            }
            .padding(20)
        }
        .scrollContentBackground(.hidden)
    }
}

private func pageHeader(title: String, subtitle: String) -> some View {
    VStack(alignment: .leading, spacing: 4) {
        Text(title)
            .font(.largeTitle.bold())
        Text(subtitle)
            .font(.subheadline)
            .foregroundStyle(.secondary)
    }
    .frame(maxWidth: .infinity, alignment: .leading)
    .padding(.bottom, 2)
}

// MARK: - General Settings
struct GeneralSettingsView: View {
    @EnvironmentObject var appState: AppState

    /// Whether the current mode configuration needs a multilingual Whisper model
    private var needsMultilingualModel: Bool {
        switch appState.settings.transcriptionMode {
        case .native:
            return appState.settings.language != "en"
        case .translation:
            let src = appState.settings.translationSourceLanguage
            return src != "en" && src != "auto"
        case .codeSwitch:
            return appState.settings.asItIsSpokenStyle != .english
        }
    }

    /// Whether to show a hint about using multilingual models
    private var needsMultilingualHint: Bool {
        switch appState.settings.transcriptionMode {
        case .native:
            return ["hi", "auto"].contains(appState.settings.language)
        case .translation:
            return true
        case .codeSwitch:
            return appState.settings.asItIsSpokenStyle != .english
        }
    }

    private var usesEnglishOnlyModel: Bool {
        switch appState.settings.transcriptionMode {
        case .native:
            return appState.settings.language == "en"
        case .translation:
            return false
        case .codeSwitch:
            return appState.settings.asItIsSpokenStyle == .english
        }
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                UpdatesSettingsCard()

                SettingsCard("Voice Processing") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Remove filler words (um, uh, like)", isOn: $appState.settings.removeFillerWords)
                        Toggle("Auto-punctuation", isOn: $appState.settings.autoPunctuation)
                        Toggle("Auto-capitalization", isOn: $appState.settings.autoCapitalization)
                        Toggle("Smart punctuation & spacing", isOn: $appState.settings.smartPunctuationEnabled)
                    }
                }

                SettingsCard("Audio & Sound Settings") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Enable all sounds", isOn: $appState.settings.soundsEnabled)
                        
                        if appState.settings.soundsEnabled {
                            Toggle("Play sound on start/stop dictation", isOn: $appState.settings.playSounds)
                                .padding(.leading, 16)
                        }
                        
                        Toggle("Pause media playback during dictation", isOn: $appState.settings.pauseMediaDuringDictation)
                    }
                }

                SettingsCard("AI Whisper Model") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Whisper Model", selection: $appState.settings.whisperModel) {
                            if usesEnglishOnlyModel {
                                Text("Tiny English (Fastest)").tag("tiny.en")
                                    .font(.system(.body, design: .monospaced))
                                Text("Base English").tag("base.en")
                                    .font(.system(.body, design: .monospaced))
                                Text("Small English (Better accuracy)").tag("small.en")
                                    .font(.system(.body, design: .monospaced))
                                Text("Medium English").tag("medium.en")
                                    .font(.system(.body, design: .monospaced))
                                Text("Large V3 Turbo (Recommended)").tag("large-v3-turbo")
                                    .font(.system(.body, design: .monospaced))
                            } else {
                                Text("Tiny Multilingual (Fastest)").tag("tiny")
                                    .font(.system(.body, design: .monospaced))
                                Text("Base Multilingual").tag("base")
                                    .font(.system(.body, design: .monospaced))
                                Text("Small Multilingual (Better accuracy)").tag("small")
                                    .font(.system(.body, design: .monospaced))
                                Text("Medium Multilingual").tag("medium")
                                    .font(.system(.body, design: .monospaced))
                                Text("Large V3").tag("large-v3")
                                    .font(.system(.body, design: .monospaced))
                                Text("Large V3 Turbo (Recommended)").tag("large-v3-turbo")
                                    .font(.system(.body, design: .monospaced))
                            }
                        }
                        .pickerStyle(.menu)
                        
                        Text("Larger models are more accurate but slower.")
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        HStack {
                            Button("Reload Model Now") {
                                Task {
                                    await appState.transcriptionEngine.reloadModel()
                                }
                            }
                            .buttonStyle(.bordered)

                            if appState.transcriptionEngine.isModelLoading {
                                ProgressView()
                                    .scaleEffect(0.7)
                                Text("Loading...")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else if appState.transcriptionEngine.modelState == .ready {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(.green)
                                Text("Model ready")
                                    .font(.caption)
                                    .foregroundStyle(.green)
                            }
                        }

                        if needsMultilingualHint {
                            Text("For best multilingual results, use Small or Medium multilingual model.")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }

                        if needsMultilingualModel && appState.settings.whisperModel.hasSuffix(".en") {
                            HStack {
                                Image(systemName: "exclamationmark.triangle.fill")
                                    .foregroundStyle(.red)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text("Model Mismatch!")
                                        .font(.caption)
                                        .fontWeight(.bold)
                                        .foregroundStyle(.red)
                                    Text("English-only models (.en) cannot transcribe non-English languages. Switch to a multilingual model above.")
                                        .font(.caption)
                                        .foregroundStyle(.red)
                                }
                            }
                            .padding(.vertical, 4)
                            .padding(.horizontal, 8)
                            .background(Color.red.opacity(0.1))
                            .cornerRadius(6)
                        }
                    }
                }

                SettingsCard("Language Mode") {
                    VStack(alignment: .leading, spacing: 10) {
                        Picker("Output Mode", selection: Binding(
                            get: { appState.settings.transcriptionMode },
                            set: { newMode in
                                appState.settings.applyOutputModeDefaults(newMode)
                                appState.saveSettings()
                                appState.transcriptionEngine.configureMode(from: appState.settings)
                            }
                        )) {
                            ForEach(TranscriptionMode.allCases, id: \.self) { mode in
                                Label(mode.displayName, systemImage: mode.systemImage).tag(mode)
                            }
                        }
                        .pickerStyle(.segmented)

                        Text(appState.settings.transcriptionMode.description)
                            .font(.caption)
                            .foregroundStyle(.secondary)

                        switch appState.settings.transcriptionMode {
                        case .native:
                            Picker("Language", selection: $appState.settings.language) {
                                Text("Auto-detect").tag("auto")
                                Divider()
                                Text("English").tag("en")
                                Text("Hindi (हिन्दी)").tag("hi")
                                Divider()
                                Text("Spanish").tag("es")
                                Text("French").tag("fr")
                                Text("German").tag("de")
                                Text("Italian").tag("it")
                                Text("Portuguese").tag("pt")
                                Text("Dutch").tag("nl")
                                Text("Japanese").tag("ja")
                                Text("Korean").tag("ko")
                                Text("Chinese").tag("zh")
                            }
                            .pickerStyle(.menu)

                            if appState.settings.language == "auto" {
                                Text("Auto-detect identifies the spoken language automatically.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                        case .translation:
                            HStack {
                                VStack(alignment: .leading) {
                                    Text("Speak").font(.caption).foregroundStyle(.secondary)
                                    Picker("Speak", selection: $appState.settings.translationSourceLanguage) {
                                        Text("Auto-detect").tag("auto")
                                        Divider()
                                        Text("English").tag("en")
                                        Text("Hindi").tag("hi")
                                        Text("Spanish").tag("es")
                                        Text("French").tag("fr")
                                        Text("German").tag("de")
                                        Text("Italian").tag("it")
                                        Text("Portuguese").tag("pt")
                                        Text("Japanese").tag("ja")
                                        Text("Korean").tag("ko")
                                        Text("Chinese").tag("zh")
                                    }
                                    .pickerStyle(.menu)
                                    .labelsHidden()
                                }

                                Image(systemName: "arrow.right")
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 4)

                                VStack(alignment: .leading) {
                                    Text("Type as").font(.caption).foregroundStyle(.secondary)
                                    Picker("Type as", selection: $appState.settings.translationTargetLanguage) {
                                        Text("English").tag("en")
                                        Text("Hindi").tag("hi")
                                        Text("Spanish").tag("es")
                                        Text("French").tag("fr")
                                        Text("German").tag("de")
                                        Text("Italian").tag("it")
                                        Text("Portuguese").tag("pt")
                                        Text("Japanese").tag("ja")
                                        Text("Korean").tag("ko")
                                        Text("Chinese").tag("zh")
                                    }
                                    .pickerStyle(.menu)
                                    .labelsHidden()
                                }

                                Button {
                                    let temp = appState.settings.translationSourceLanguage
                                    appState.settings.translationSourceLanguage = appState.settings.translationTargetLanguage
                                    appState.settings.translationTargetLanguage = temp
                                } label: {
                                    Image(systemName: "arrow.left.arrow.right")
                                        .font(.caption)
                                }
                                .buttonStyle(.plain)
                                .disabled(appState.settings.translationSourceLanguage == "auto")
                            }

                            if appState.settings.translationTargetLanguage == "en" {
                                Text("Translation to English uses Whisper's built-in translation — fast and free.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            } else {
                                Text("Uses Apple Translation (macOS 14+). Download language packs in System Settings > General > Language & Region.")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }

                        case .codeSwitch:
                            Picker("Spoken Style", selection: Binding(
                                get: { appState.settings.asItIsSpokenStyle },
                                set: { newStyle in
                                    appState.settings.asItIsSpokenStyle = newStyle
                                    appState.settings.applyAsItIsStyleDefaults()
                                    appState.saveSettings()
                                    appState.transcriptionEngine.configureMode(from: appState.settings)
                                }
                            )) {
                                ForEach(AsItIsSpokenStyle.allCases, id: \.self) { style in
                                    Text(style.displayName).tag(style)
                                }
                            }
                            .pickerStyle(.menu)

                            Text(appState.settings.asItIsSpokenStyle.description)
                                .font(.caption)
                                .foregroundStyle(.secondary)

                            if appState.settings.asItIsSpokenStyle == .hinglish || appState.settings.asItIsSpokenStyle == .autoMixed {
                                Text("Example: Sure man. Karta hu call.")
                                    .font(.caption)
                                    .foregroundStyle(.blue)
                            }
                        }
                    }
                }

                SettingsCard("System Integration") {
                    VStack(alignment: .leading, spacing: 10) {
                        Toggle("Show icon in Menu Bar", isOn: $appState.settings.showMenuBarIcon)
                        Toggle("Show app in Dock", isOn: $appState.settings.showDockIcon)
                        
                        Text("If you hide both, you can open settings at any time by relaunching TalkFlo from Spotlight or Applications.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                SettingsCard("System Permissions") {
                    VStack(spacing: 12) {
                        PermissionRow(
                            title: "Microphone",
                            description: "Required to capture your voice for transcription",
                            systemImage: "mic.fill",
                            isGranted: appState.hasMicrophonePermission,
                            action: {
                                Task { @MainActor in
                                if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
                                    appState.hasMicrophonePermission = await appState.audioEngine.requestPermission()
                                } else {
                                    NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
                                }
                            }
                            }
                        )

                        PermissionRow(
                            title: "Accessibility",
                            description: "Required to insert text into other applications",
                            systemImage: "accessibility",
                            isGranted: appState.hasAccessibilityPermission,
                            action: {
                                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")!)
                            }
                        )
                    }
                }
            }
            .padding(.horizontal)
            .padding(.bottom, 20)
        }
        .scrollContentBackground(.hidden)
        .onChange(of: appState.settings.removeFillerWords) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.autoPunctuation) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.autoCapitalization) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.smartPunctuationEnabled) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.soundsEnabled) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.playSounds) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.pauseMediaDuringDictation) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.whisperModel) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.showMenuBarIcon) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.showDockIcon) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.language) { newLanguage in
            appState.saveSettings()
            appState.transcriptionEngine.setLanguage(newLanguage)
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.transcriptionMode) { _ in
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.translationSourceLanguage) { _ in
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.translationTargetLanguage) { _ in
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.codeSwitchPrimaryLanguage) { _ in
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.codeSwitchSecondaryLanguage) { _ in
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.asItIsSpokenStyle) { _ in
            appState.settings.applyAsItIsStyleDefaults()
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
    }
}

// MARK: - Merged Vocabulary & Snippets Settings
struct VocabularySnippetsSettingsView: View {
    @State private var viewMode = 0 // 0: Dictionary, 1: Snippets

    var body: some View {
        VStack(spacing: 12) {
            Picker("Vocabulary Type", selection: $viewMode) {
                Text("Custom Dictionary").tag(0)
                Text("Voice Snippets").tag(1)
            }
            .pickerStyle(.segmented)
            .padding(.horizontal)
            .padding(.top, 4)

            Divider()

            if viewMode == 0 {
                DictionarySettingsView()
            } else {
                SnippetsSettingsView()
            }
        }
    }
}

// MARK: - Dictionary Settings
struct DictionarySettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var newWord = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a name for exact casing, or enter what TalkFlo hears → the correct spelling. Changes stay on this Mac.")
                .font(.caption)
                .foregroundStyle(.secondary)

            HStack {
                TextField("Name or heard → correct", text: $newWord)
                    .textFieldStyle(.roundedBorder)

                Button("Add") {
                    let entry = newWord.trimmingCharacters(in: .whitespacesAndNewlines)
                    if !entry.isEmpty && !appState.settings.customDictionary.contains(entry) {
                        appState.settings.customDictionary.append(entry)
                        appState.saveSettings()
                        newWord = ""
                    }
                }
                .disabled(newWord.isEmpty)
            }

            if appState.settings.customDictionary.isEmpty {
                EmptyStateView(
                    title: "No custom words",
                    systemImage: "text.book.closed",
                    description: "Add words that should always be spelled a specific way"
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(appState.settings.customDictionary, id: \.self) { word in
                        HStack {
                            Text(word)
                            Spacer()
                            Button(action: {
                                appState.settings.customDictionary.removeAll { $0 == word }
                                appState.saveSettings()
                            }) {
                                Image(systemName: "trash")
                                    .foregroundStyle(.red)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
            }
        }
        .padding()
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

// MARK: - Snippets Settings
struct SnippetsSettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var showingAddSheet = false
    @State private var editingSnippet: Snippet?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("Say the trigger phrase to insert the content.")
                    .font(.caption)
                    .foregroundStyle(.secondary)

                Spacer()

                Button(action: { showingAddSheet = true }) {
                    Label("Add Snippet", systemImage: "plus")
                }
            }

            if appState.settings.snippets.isEmpty {
                EmptyStateView(
                    title: "No snippets",
                    systemImage: "text.quote",
                    description: "Create voice shortcuts to quickly insert text"
                )
                .frame(maxHeight: .infinity)
            } else {
                List {
                    ForEach(appState.settings.snippets) { snippet in
                        VStack(alignment: .leading, spacing: 4) {
                            HStack {
                                Text("\"\(snippet.trigger)\"")
                                    .font(.headline)
                                
                                Spacer()
                                
                                HStack(spacing: 12) {
                                    Button(action: { editingSnippet = snippet }) {
                                        Image(systemName: "pencil")
                                            .foregroundStyle(.blue)
                                    }
                                    .buttonStyle(.plain)

                                    Button(action: {
                                        appState.settings.snippets.removeAll { $0.id == snippet.id }
                                        appState.saveSettings()
                                    }) {
                                        Image(systemName: "trash")
                                            .foregroundStyle(.red)
                                    }
                                    .buttonStyle(.plain)
                                }
                            }

                            Text(snippet.content)
                                .font(.system(.body, design: .monospaced))
                                .lineLimit(2)
                                .foregroundStyle(.secondary)
                            
                            if !snippet.description.isEmpty {
                                Text(snippet.description)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .listStyle(.inset)
                .scrollContentBackground(.hidden)
                .background(Color.clear)
            }
        }
        .padding()
        .background(Color(nsColor: .windowBackgroundColor).opacity(0.3))
        .cornerRadius(12)
        .overlay(
            RoundedRectangle(cornerRadius: 12)
                .stroke(Color.primary.opacity(0.08), lineWidth: 1)
        )
        .sheet(isPresented: $showingAddSheet) {
            SnippetEditorView(snippet: nil) { newSnippet in
                appState.settings.snippets.append(newSnippet)
                appState.saveSettings()
            }
        }
        .sheet(item: $editingSnippet) { snippet in
            SnippetEditorView(snippet: snippet) { updatedSnippet in
                if let index = appState.settings.snippets.firstIndex(where: { $0.id == snippet.id }) {
                    appState.settings.snippets[index] = updatedSnippet
                    appState.saveSettings()
                }
            }
        }
    }
}

// MARK: - Snippet Editor
struct SnippetEditorView: View {
    let snippet: Snippet?
    let onSave: (Snippet) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var trigger = ""
    @State private var content = ""
    @State private var description = ""

    var body: some View {
        VStack(spacing: 20) {
            Text(snippet == nil ? "New Snippet" : "Edit Snippet")
                .font(.headline)

            Form {
                TextField("Trigger phrase (what you say)", text: $trigger)
                    .textFieldStyle(.roundedBorder)

                TextField("Content (what gets inserted)", text: $content, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(3...6)

                TextField("Description (optional)", text: $description)
                    .textFieldStyle(.roundedBorder)
            }

            HStack {
                Button("Cancel") {
                    dismiss()
                }
                .keyboardShortcut(.escape)

                Spacer()

                Button("Save") {
                    let newSnippet = Snippet(
                        id: snippet?.id ?? UUID(),
                        trigger: trigger,
                        content: content,
                        description: description
                    )
                    onSave(newSnippet)
                    dismiss()
                }
                .keyboardShortcut(.return)
                .disabled(trigger.isEmpty || content.isEmpty)
            }
        }
        .padding()
        .frame(width: 400)
        .onAppear {
            if let snippet = snippet {
                trigger = snippet.trigger
                content = snippet.content
                description = snippet.description
            }
        }
    }
}

// MARK: - Empty State View Helper
struct EmptyStateView: View {
    let title: String
    let systemImage: String
    let description: String

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.system(size: 40))
                .foregroundStyle(.secondary)

            Text(title)
                .font(.headline)
                .foregroundStyle(.secondary)

            Text(description)
                .font(.caption)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding()
    }
}

// MARK: - Permission Row Helper
struct PermissionRow: View {
    let title: String
    let description: String
    let systemImage: String
    let isGranted: Bool
    let action: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: systemImage)
                .font(.title2)
                .foregroundStyle(isGranted ? .green : .orange)
                .frame(width: 32)

            VStack(alignment: .leading, spacing: 2) {
                HStack {
                    Text(title)
                        .font(.headline)

                    if isGranted {
                        Image(systemName: "checkmark.circle.fill")
                            .foregroundStyle(.green)
                    }
                }

                Text(description)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer()

            if !isGranted {
                Button("Grant Access") {
                    action()
                }
            }
        }
        .padding()
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(8)
    }
}

// MARK: - Subscription Settings
// MARK: - Simple Settings UI
struct SimpleSettingsView: View {
    @EnvironmentObject var appState: AppState
    @State private var showingCheatSheet = false
    @State private var showingOnboarding = false

    private var simpleSecondaryPickerTitle: String {
        switch appState.settings.transcriptionMode {
        case .native: return "Language"
        case .translation: return "Speak"
        case .codeSwitch: return "Spoken Style"
        }
    }

    @ViewBuilder
    private var simpleSecondaryPicker: some View {
        switch appState.settings.transcriptionMode {
        case .native:
            nativeLanguagePicker
        case .translation:
            Picker("Speak", selection: $appState.settings.translationSourceLanguage) {
                Text("Auto-detect").tag("auto")
                Divider()
                Text("English").tag("en")
                Text("Hindi").tag("hi")
                Text("Spanish").tag("es")
                Text("French").tag("fr")
                Text("German").tag("de")
                Text("Italian").tag("it")
                Text("Portuguese").tag("pt")
                Text("Japanese").tag("ja")
                Text("Korean").tag("ko")
                Text("Chinese").tag("zh")
            }
            .pickerStyle(.menu)
        case .codeSwitch:
            Picker("Spoken Style", selection: Binding(
                get: { appState.settings.asItIsSpokenStyle },
                set: { newStyle in
                    appState.settings.asItIsSpokenStyle = newStyle
                    appState.settings.applyAsItIsStyleDefaults()
                    appState.saveSettings()
                    appState.transcriptionEngine.configureMode(from: appState.settings)
                }
            )) {
                ForEach(AsItIsSpokenStyle.allCases, id: \.self) { style in
                    Text(style.displayName).tag(style)
                }
            }
            .pickerStyle(.menu)
        }
    }

    private var nativeLanguagePicker: some View {
        Picker("Language", selection: $appState.settings.language) {
            Text("Auto-detect").tag("auto")
            Divider()
            Text("English").tag("en")
            Text("Hindi (हिन्दी)").tag("hi")
            Divider()
            Text("Spanish").tag("es")
            Text("French").tag("fr")
            Text("German").tag("de")
            Text("Italian").tag("it")
            Text("Portuguese").tag("pt")
            Text("Dutch").tag("nl")
            Text("Japanese").tag("ja")
            Text("Korean").tag("ko")
            Text("Chinese").tag("zh")
        }
        .pickerStyle(.menu)
    }

    private var simpleOutputModeHint: String {
        switch appState.settings.transcriptionMode {
        case .native:
            return "Clean dictation in the selected language."
        case .translation:
            return "Translates what you say into English."
        case .codeSwitch:
            return appState.settings.asItIsSpokenStyle == .hinglish || appState.settings.asItIsSpokenStyle == .autoMixed
                ? "Types mixed English + Hindi the way you chat. Example: Sure man. Karta hu call."
                : appState.settings.asItIsSpokenStyle.description
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Local dictation · No account required")
                UpdatesSettingsCard()

                // Section 1: Dictation Settings
                VStack(alignment: .leading, spacing: 12) {
                    Text("Dictation Settings")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    
                    HStack(alignment: .top, spacing: 16) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Output Mode")
                                .font(.subheadline)
                                .fontWeight(.medium)

                            Picker("Output Mode", selection: Binding(
                                get: { appState.settings.transcriptionMode },
                                set: { newMode in
                                    appState.settings.applyOutputModeDefaults(newMode)
                                    appState.saveSettings()
                                    appState.transcriptionEngine.configureMode(from: appState.settings)
                                }
                            )) {
                                ForEach(TranscriptionMode.allCases, id: \.self) { mode in
                                    Text(mode.displayName).tag(mode)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(width: 200)
                        }

                        VStack(alignment: .leading, spacing: 6) {
                            Text(simpleSecondaryPickerTitle)
                                .font(.subheadline)
                                .fontWeight(.medium)

                            simpleSecondaryPicker
                                .frame(width: 220)
                        }
                    }

                    Text(simpleOutputModeHint)
                        .font(.caption)
                        .foregroundStyle(appState.settings.transcriptionMode == .codeSwitch ? .blue : .secondary)
                }
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)
                
                // Section 2: Quick Improvements
                VStack(alignment: .leading, spacing: 12) {
                    Text("Quick Enhancements")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    
                    Toggle("Clean up filler words (um, uh, like)", isOn: $appState.settings.removeFillerWords)
                    
                    Toggle("Automatically add punctuation", isOn: $appState.settings.autoPunctuation)
                    
                    Toggle("Automatically capitalize sentences", isOn: $appState.settings.autoCapitalization)
                }
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)

                // Visibility & Integration Settings
                VStack(alignment: .leading, spacing: 12) {
                    Text("System Integration")
                        .font(.headline)
                        .foregroundStyle(.secondary)

                    Toggle("Show on Menu Bar", isOn: $appState.settings.showMenuBarIcon)
                    Toggle("Show in Dock", isOn: $appState.settings.showDockIcon)

                    Text("If you hide both, relaunch TalkFlo from Spotlight or Applications to access settings again.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .padding(.top, 2)
                }
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)

                // Section 3: How to Dictate (Visual Guide)
                VStack(alignment: .leading, spacing: 12) {
                    Text("How to Use")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    
                    HStack(spacing: 16) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack(spacing: 8) {
                                Image(systemName: "keyboard")
                                    .foregroundStyle(.blue)
                                Text("Hold the **Option (⌥)** key to start speaking.")
                            }
                            HStack(spacing: 8) {
                                Image(systemName: "hand.wave")
                                    .foregroundStyle(.green)
                                Text("Press **Option + Space** for hands-free mode.")
                            }
                            HStack(spacing: 8) {
                                Image(systemName: "escape")
                                    .foregroundStyle(.red)
                                Text("Press **Escape** to cancel transcription.")
                            }
                        }
                        .font(.subheadline)
                        
                        Spacer()
                        
                        // Shortcut keys representation
                        VStack(spacing: 8) {
                            Text("⌥")
                                .font(.system(.title, design: .monospaced))
                                .padding(.horizontal, 16)
                                .padding(.vertical, 8)
                                .background(Color.secondary.opacity(0.15))
                                .cornerRadius(8)
                            Text("Hold to speak")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)
                
                // Section 4: System Status
                VStack(alignment: .leading, spacing: 12) {
                    Text("System Status")
                        .font(.headline)
                        .foregroundStyle(.secondary)
                    
                    HStack(spacing: 20) {
                        StatusIndicator(
                            title: "Microphone",
                            isOk: appState.hasMicrophonePermission,
                            errorText: "Permission required"
                        )
                        
                        StatusIndicator(
                            title: "Accessibility",
                            isOk: appState.hasAccessibilityPermission,
                            errorText: "Permission required"
                        )
                        
                        StatusIndicator(
                            title: "AI Model",
                            isOk: appState.transcriptionEngine.modelState == .ready,
                            errorText: appState.transcriptionEngine.isModelLoading ? "Loading..." : "Not ready"
                        )
                    }
                }
                .padding()
                .background(Color.secondary.opacity(0.05))
                .cornerRadius(12)
                
                // Section 5: Help & Walkthrough
                HStack(spacing: 16) {
                    Button(action: {
                        NSApp.activate(ignoringOtherApps: true)
                        NotificationCenter.default.post(name: .showOnboarding, object: nil)
                    }) {
                        Label("Show Onboarding Tour", systemImage: "info.circle")
                    }
                    .buttonStyle(.bordered)
                    
                }
                .padding(.top, 8)
            }
            .padding(.horizontal)
            .padding(.bottom)
        }
        .scrollContentBackground(.hidden)
        .onChange(of: appState.settings.showMenuBarIcon) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.showDockIcon) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.removeFillerWords) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.autoPunctuation) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.autoCapitalization) { _ in appState.saveSettings() }
        .onChange(of: appState.settings.translationSourceLanguage) { _ in
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.asItIsSpokenStyle) { _ in
            appState.settings.applyAsItIsStyleDefaults()
            appState.saveSettings()
            appState.transcriptionEngine.configureMode(from: appState.settings)
        }
        .onChange(of: appState.settings.language) { newLanguage in
            appState.saveSettings()
            appState.transcriptionEngine.setLanguage(newLanguage)
            appState.transcriptionEngine.configureMode(from: appState.settings)
            
            // Auto-switch to multilingual model if language is non-English and current model is English-only
            if newLanguage != "en" && appState.settings.whisperModel.hasSuffix(".en") {
                let currentModel = appState.settings.whisperModel
                if currentModel == "tiny.en" {
                    appState.settings.whisperModel = "tiny"
                } else if currentModel == "base.en" {
                    appState.settings.whisperModel = "base"
                } else if currentModel == "small.en" {
                    appState.settings.whisperModel = "small"
                } else if currentModel == "medium.en" {
                    appState.settings.whisperModel = "medium"
                }
                appState.saveSettings()
                Task {
                    await appState.transcriptionEngine.reloadModel()
                }
            }
        }
    }

}

struct StatusIndicator: View {
    let title: String
    let isOk: Bool
    let errorText: String
    
    var body: some View {
        HStack(spacing: 6) {
            Image(systemName: isOk ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .foregroundStyle(isOk ? .green : .orange)
            
            VStack(alignment: .leading, spacing: 1) {
                Text(title)
                    .font(.caption)
                    .fontWeight(.medium)
                Text(isOk ? "Active" : errorText)
                    .font(.system(size: 9))
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(Color.secondary.opacity(0.08))
        .cornerRadius(6)
    }
}

#Preview {
    SettingsView()
        .environmentObject(AppState.shared)
}
