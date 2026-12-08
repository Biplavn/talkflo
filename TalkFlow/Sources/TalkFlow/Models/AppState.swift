import SwiftUI
import Combine

// MARK: - Transcription Mode
enum TranscriptionMode: String, Codable, CaseIterable, Equatable {
    case native = "native"             // Speak X → Text in X's native script
    case translation = "translation"   // Speak X → Text in Y
    case codeSwitch = "codeSwitch"     // Public label: As It Is

    var displayName: String {
        switch self {
        case .native: return "Native"
        case .translation: return "Translate"
        case .codeSwitch: return "As It Is"
        }
    }

    var systemImage: String {
        switch self {
        case .native: return "character.textbox"
        case .translation: return "arrow.left.arrow.right"
        case .codeSwitch: return "text.badge.checkmark"
        }
    }

    var description: String {
        switch self {
        case .native: return "Transcribes speech in the selected language's native script"
        case .translation: return "Translates your speech into English"
        case .codeSwitch: return "Preserves the way you speak, including mixed-language chat"
        }
    }
}

enum AsItIsSpokenStyle: String, Codable, CaseIterable, Equatable {
    case autoMixed = "autoMixed"
    case english = "english"
    case hinglish = "hinglish"
    case hindiRoman = "hindiRoman"

    var displayName: String {
        switch self {
        case .autoMixed: return "Auto / Mixed"
        case .english: return "English"
        case .hinglish: return "Hinglish"
        case .hindiRoman: return "Hindi Roman"
        }
    }

    var description: String {
        switch self {
        case .autoMixed: return "Preserves mixed speech and keeps Hindi in Roman letters when detected."
        case .english: return "Types English as spoken with light cleanup."
        case .hinglish: return "Types mixed English + Hindi the way you chat. No translation."
        case .hindiRoman: return "Types Hindi speech in Roman letters instead of Hindi script."
        }
    }
}

// MARK: - Action History System
enum ActionType: String, Codable {
    case textInsert = "text_insert"
    case textDelete = "text_delete"
    case textReplace = "text_replace"
    case formatting = "formatting"
    case aiTransform = "ai_transform"
}

struct ActionRecord: Identifiable {
    let id = UUID()
    let type: ActionType
    let originalText: String
    let newText: String
    let timestamp: Date
    let commandName: String

    init(type: ActionType, originalText: String, newText: String, commandName: String = "") {
        self.type = type
        self.originalText = originalText
        self.newText = newText
        self.timestamp = Date()
        self.commandName = commandName
    }
}

@MainActor
class ActionHistory: ObservableObject {
    static let shared = ActionHistory()

    @Published private(set) var actions: [ActionRecord] = []
    private let maxHistorySize = 10

    private init() {}

    func recordAction(_ action: ActionRecord) {
        actions.insert(action, at: 0)
        if actions.count > maxHistorySize {
            actions = Array(actions.prefix(maxHistorySize))
        }
    }

    func getLastAction() -> ActionRecord? {
        return actions.first
    }

    func removeLastAction() {
        if !actions.isEmpty {
            actions.removeFirst()
        }
    }

    func clear() {
        actions.removeAll()
    }

    var canUndo: Bool {
        return !actions.isEmpty
    }

    var lastActionDescription: String? {
        guard let action = actions.first else { return nil }
        return action.commandName.isEmpty ? action.type.rawValue : action.commandName
    }
}

@MainActor
final class AppState: ObservableObject {
    static let shared = AppState()

    // MARK: - Permissions
    @Published var hasMicrophonePermission = false
    @Published var hasAccessibilityPermission = false

    // MARK: - Dictation State
    @Published var isDictating = false
    @Published var isHandsFreeMode = false
    @Published var currentTranscription = ""
    @Published var dictationMode: DictationMode = .normal
    @Published var isCommandModeActive = false

    // MARK: - Settings
    @Published var settings = TalkFlowSettings.load()

    // MARK: - Hotkeys
    @Published var hotkeys: [HotkeyConfig] = HotkeyConfig.defaults

    // MARK: - History
    @Published var history: [DictationEntry] = DictationEntry.loadHistory()
    @Published private(set) var keepsHistoryBetweenLaunches = DictationEntry.persistenceEnabled()

    // MARK: - Engines
    let audioEngine = AudioEngine()
    let transcriptionEngine = TranscriptionEngine()
    let commandExecutor = CommandExecutor.shared

    // MARK: - Action History
    let actionHistory = ActionHistory.shared

    // MARK: - Error Handling
    @Published var errorMessage: String?
    @Published var showingError = false

    // MARK: - Command Mode Buffer
    @Published var commandBuffer = ""

    private init() {
        setupAudioCallback()
        loadHotkeys()
    }

    /// Single source of truth for dictation-mode transitions.
    ///
    /// Direct `AppState.shared.dictationMode = X` writes were scattered across
    /// AppDelegate, AppState, and Combine sinks; mixed with ad-hoc
    /// `withAnimation` wrappers they produced re-render storms and animation
    /// clashes in `DictationBarView`. Funnel everything through this method so
    /// the timing/animation choice lives in one place. Views attach their own
    /// `onChange(of:)` animations against the published value.
    func setDictationMode(_ newMode: DictationMode) {
        guard dictationMode != newMode else { return }
        dictationMode = newMode
    }

    private func setupAudioCallback() {
        audioEngine.audioCallback = { [weak self] samples in
            guard let self = self else { return }
            Task { @MainActor in
                await self.transcriptionEngine.transcribe(samples: samples)
            }
        }
    }

    private func loadHotkeys() {
        if let data = UserDefaults.standard.data(forKey: "TalkFlowHotkeys"),
           let loaded = try? JSONDecoder().decode([HotkeyConfig].self, from: data) {
            let normalized = HotkeyConfig.normalizedList(loaded)
            hotkeys = normalized
            if normalized != loaded {
                saveHotkeys()
            }
        }
    }

    func saveHotkeys() {
        let normalized = HotkeyConfig.normalizedList(hotkeys)
        hotkeys = normalized
        if let data = try? JSONEncoder().encode(normalized) {
            UserDefaults.standard.set(data, forKey: "TalkFlowHotkeys")
        }
    }

    func enterCommandMode() {
        guard isDictating else { return }
        setDictationMode(.command)
        isCommandModeActive = true
        commandBuffer = ""
        playCommandModeSound()
    }

    func exitCommandMode() {
        isCommandModeActive = false

        // Process any command in buffer
        if !commandBuffer.isEmpty {
            processVoiceCommand(commandBuffer)
        }

        setDictationMode(.normal)
        commandBuffer = ""
    }

    func processVoiceCommand(_ text: String) {
        let parser = VoiceCommandParser.shared
        if let command = parser.parse(text) {
            Task {
                setDictationMode(.aiProcessing)
                let context = transcriptionEngine.currentText
                let success = await commandExecutor.execute(command, context: context)
                if success {
                    playCommandSuccessSound()
                } else {
                    playCommandFailSound()
                }
                setDictationMode(.normal)
            }
        } else {
            // Couldn't parse command, treat as regular text
            playCommandFailSound()
        }
    }

    func playCommandModeSound() {
        guard settings.playSounds else { return }
        NSSound(named: "Morse")?.play()
    }

    func playCommandSuccessSound() {
        guard settings.playSounds else { return }
        NSSound(named: "Glass")?.play()
    }

    func playCommandFailSound() {
        guard settings.playSounds else { return }
        NSSound(named: "Basso")?.play()
    }

    func playUndoSound() {
        guard settings.playSounds else { return }
        NSSound(named: "Pop")?.play()
    }

    func playProcessingSound() {
        guard settings.playSounds else { return }
        // Short morse sound to indicate processing started
        NSSound(named: "Morse")?.play()
    }

    func showError(_ message: String) {
        errorMessage = message
        showingError = true

        // Auto-dismiss after 3 seconds
        DispatchQueue.main.asyncAfter(deadline: .now() + 3) { [weak self] in
            self?.showingError = false
        }
    }

    func addToHistory(_ text: String, cancelled: Bool = false, suggestMailCleanup: Bool? = nil) {
        guard !cancelled, !text.isEmpty else { return }
        let entry = DictationEntry(
            id: UUID(),
            text: text,
            timestamp: Date(),
            cancelled: cancelled,
            wordCount: text.split(separator: " ").count,
            suggestMailCleanup: suggestMailCleanup
        )
        history.insert(entry, at: 0)

        // Keep only last 100 entries
        if history.count > 100 {
            history = Array(history.prefix(100))
        }

        if keepsHistoryBetweenLaunches {
            DictationEntry.saveHistory(history)
        }
    }

    func setHistoryPersistence(_ enabled: Bool) {
        keepsHistoryBetweenLaunches = enabled
        DictationEntry.setPersistence(enabled)
        if enabled {
            DictationEntry.saveHistory(history)
        }
    }

    func clearDictationHistory() {
        history.removeAll()
        DictationEntry.clearSavedHistory()
    }

    func playStartSound() {
        guard settings.playSounds else { return }
        NSSound(named: "Blow")?.play()
    }

    func playStopSound() {
        guard settings.playSounds else { return }
        NSSound(named: "Pop")?.play()
    }

    func playCancelSound() {
        guard settings.playSounds else { return }
        NSSound(named: "Basso")?.play()
    }

    func saveSettings() {
        settings.save()
    }
}

enum UIComplexity: String, Codable, CaseIterable {
    case simple = "simple"
    case powerUser = "powerUser"
}

// MARK: - Settings Model
struct TalkFlowSettings: Codable, Equatable {
    var hotkeyModifiers: Int = 2048 // Option key
    var hotkeyKeyCode: Int = -1 // -1 means any key while holding modifier
    var playSounds: Bool = true
    var removeFillerWords: Bool = true
    var autoPunctuation: Bool = true
    var autoCapitalization: Bool = true
    var whisperModel: String = "small"  // Default to small (auto-upgraded by hardware detection at launch)
    var pauseMediaDuringDictation: Bool = true
    var customDictionary: [String] = []
    var snippets: [Snippet] = []
    var language: String = "auto"

    // New settings for enhanced features
    var soundsEnabled: Bool = true  // Master sound toggle
    var inlineCommandsEnabled: Bool = true  // Enable inline command detection
    var commandSensitivity: Double = 0.7  // 0.0-1.0 sensitivity for command detection
    var customAliases: [String: String] = [:]  // Custom command aliases e.g. "nuke it": "erase all"
    var smartPunctuationEnabled: Bool = true  // Smart quotes and spacing
    var showCommandPreview: Bool = true  // Show command preview in dictation bar

    // LLM Enhancement settings
    var llmEnhancementEnabled: Bool = true  // Master toggle for LLM enhancement
    var enhancementLevel: String = "balanced"  // "minimal", "balanced", "aggressive"
    var contextAwareFormatting: Bool = true  // Format text based on active app
    var courseCorrectionEnabled: Bool = true  // Detect and handle "scratch that", "actually", etc.
    var autoLearningEnabled: Bool = false  // Auto-learn from user corrections

    // Language mode settings
    var transcriptionMode: TranscriptionMode = .native
    var translationSourceLanguage: String = "auto"
    var translationTargetLanguage: String = "en"
    var codeSwitchPrimaryLanguage: String = "en"
    var codeSwitchSecondaryLanguage: String = "hi"
    var asItIsSpokenStyle: AsItIsSpokenStyle = .autoMixed

    // UI Complexity setting
    var uiComplexity: UIComplexity = .simple

    // Visibility settings
    var showMenuBarIcon: Bool = true
    var showDockIcon: Bool = false

    enum CodingKeys: String, CodingKey {
        case hotkeyModifiers, hotkeyKeyCode, playSounds, removeFillerWords, autoPunctuation, autoCapitalization
        case whisperModel, pauseMediaDuringDictation, customDictionary, snippets, language
        case soundsEnabled, inlineCommandsEnabled, commandSensitivity, customAliases, smartPunctuationEnabled, showCommandPreview
        case llmEnhancementEnabled, enhancementLevel, contextAwareFormatting, courseCorrectionEnabled, autoLearningEnabled
        case transcriptionMode, translationSourceLanguage, translationTargetLanguage, codeSwitchPrimaryLanguage, codeSwitchSecondaryLanguage, asItIsSpokenStyle
        case uiComplexity
        case showMenuBarIcon, showDockIcon
    }

    init() {}

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        self.hotkeyModifiers = try container.decodeIfPresent(Int.self, forKey: .hotkeyModifiers) ?? 2048
        self.hotkeyKeyCode = try container.decodeIfPresent(Int.self, forKey: .hotkeyKeyCode) ?? -1
        self.playSounds = try container.decodeIfPresent(Bool.self, forKey: .playSounds) ?? true
        self.removeFillerWords = try container.decodeIfPresent(Bool.self, forKey: .removeFillerWords) ?? true
        self.autoPunctuation = try container.decodeIfPresent(Bool.self, forKey: .autoPunctuation) ?? true
        self.autoCapitalization = try container.decodeIfPresent(Bool.self, forKey: .autoCapitalization) ?? true
        self.whisperModel = try container.decodeIfPresent(String.self, forKey: .whisperModel) ?? "small"
        self.pauseMediaDuringDictation = try container.decodeIfPresent(Bool.self, forKey: .pauseMediaDuringDictation) ?? true
        self.customDictionary = try container.decodeIfPresent([String].self, forKey: .customDictionary) ?? []
        self.snippets = try container.decodeIfPresent([Snippet].self, forKey: .snippets) ?? []
        self.language = try container.decodeIfPresent(String.self, forKey: .language) ?? "auto"

        self.soundsEnabled = try container.decodeIfPresent(Bool.self, forKey: .soundsEnabled) ?? true
        self.inlineCommandsEnabled = try container.decodeIfPresent(Bool.self, forKey: .inlineCommandsEnabled) ?? true
        self.commandSensitivity = try container.decodeIfPresent(Double.self, forKey: .commandSensitivity) ?? 0.7
        self.customAliases = try container.decodeIfPresent([String: String].self, forKey: .customAliases) ?? [:]
        self.smartPunctuationEnabled = try container.decodeIfPresent(Bool.self, forKey: .smartPunctuationEnabled) ?? true
        self.showCommandPreview = try container.decodeIfPresent(Bool.self, forKey: .showCommandPreview) ?? true

        self.llmEnhancementEnabled = try container.decodeIfPresent(Bool.self, forKey: .llmEnhancementEnabled) ?? true
        self.enhancementLevel = try container.decodeIfPresent(String.self, forKey: .enhancementLevel) ?? "balanced"
        self.contextAwareFormatting = try container.decodeIfPresent(Bool.self, forKey: .contextAwareFormatting) ?? true
        self.courseCorrectionEnabled = try container.decodeIfPresent(Bool.self, forKey: .courseCorrectionEnabled) ?? true
        self.autoLearningEnabled = try container.decodeIfPresent(Bool.self, forKey: .autoLearningEnabled) ?? false

        self.transcriptionMode = try container.decodeIfPresent(TranscriptionMode.self, forKey: .transcriptionMode) ?? .native
        self.translationSourceLanguage = try container.decodeIfPresent(String.self, forKey: .translationSourceLanguage) ?? "auto"
        self.translationTargetLanguage = try container.decodeIfPresent(String.self, forKey: .translationTargetLanguage) ?? "en"
        self.codeSwitchPrimaryLanguage = try container.decodeIfPresent(String.self, forKey: .codeSwitchPrimaryLanguage) ?? "en"
        self.codeSwitchSecondaryLanguage = try container.decodeIfPresent(String.self, forKey: .codeSwitchSecondaryLanguage) ?? "hi"
        self.asItIsSpokenStyle = try container.decodeIfPresent(AsItIsSpokenStyle.self, forKey: .asItIsSpokenStyle) ?? .autoMixed
        self.uiComplexity = try container.decodeIfPresent(UIComplexity.self, forKey: .uiComplexity) ?? .simple
        self.showMenuBarIcon = try container.decodeIfPresent(Bool.self, forKey: .showMenuBarIcon) ?? true
        self.showDockIcon = try container.decodeIfPresent(Bool.self, forKey: .showDockIcon) ?? false
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(hotkeyModifiers, forKey: .hotkeyModifiers)
        try container.encode(hotkeyKeyCode, forKey: .hotkeyKeyCode)
        try container.encode(playSounds, forKey: .playSounds)
        try container.encode(removeFillerWords, forKey: .removeFillerWords)
        try container.encode(autoPunctuation, forKey: .autoPunctuation)
        try container.encode(autoCapitalization, forKey: .autoCapitalization)
        try container.encode(whisperModel, forKey: .whisperModel)
        try container.encode(pauseMediaDuringDictation, forKey: .pauseMediaDuringDictation)
        try container.encode(customDictionary, forKey: .customDictionary)
        try container.encode(snippets, forKey: .snippets)
        try container.encode(language, forKey: .language)
        try container.encode(soundsEnabled, forKey: .soundsEnabled)
        try container.encode(inlineCommandsEnabled, forKey: .inlineCommandsEnabled)
        try container.encode(commandSensitivity, forKey: .commandSensitivity)
        try container.encode(customAliases, forKey: .customAliases)
        try container.encode(smartPunctuationEnabled, forKey: .smartPunctuationEnabled)
        try container.encode(showCommandPreview, forKey: .showCommandPreview)
        try container.encode(llmEnhancementEnabled, forKey: .llmEnhancementEnabled)
        try container.encode(enhancementLevel, forKey: .enhancementLevel)
        try container.encode(contextAwareFormatting, forKey: .contextAwareFormatting)
        try container.encode(courseCorrectionEnabled, forKey: .courseCorrectionEnabled)
        try container.encode(autoLearningEnabled, forKey: .autoLearningEnabled)
        try container.encode(transcriptionMode, forKey: .transcriptionMode)
        try container.encode(translationSourceLanguage, forKey: .translationSourceLanguage)
        try container.encode(translationTargetLanguage, forKey: .translationTargetLanguage)
        try container.encode(codeSwitchPrimaryLanguage, forKey: .codeSwitchPrimaryLanguage)
        try container.encode(codeSwitchSecondaryLanguage, forKey: .codeSwitchSecondaryLanguage)
        try container.encode(asItIsSpokenStyle, forKey: .asItIsSpokenStyle)
        try container.encode(uiComplexity, forKey: .uiComplexity)
        try container.encode(showMenuBarIcon, forKey: .showMenuBarIcon)
        try container.encode(showDockIcon, forKey: .showDockIcon)
    }

    static func load() -> TalkFlowSettings {
        guard let data = UserDefaults.standard.data(forKey: "TalkFlowSettings"),
              var settings = try? JSONDecoder().decode(TalkFlowSettings.self, from: data) else {
            // First launch: auto-select best model for this hardware
            var defaults = TalkFlowSettings()
            defaults.whisperModel = TranscriptionEngine.recommendedModel(forLanguage: defaults.language)
            NSLog("TalkFlowSettings: First launch - auto-selected model '%@' for hardware (RAM: %llu MB, cores: %d)",
                  defaults.whisperModel,
                  ProcessInfo.processInfo.physicalMemory / (1024 * 1024),
                  ProcessInfo.processInfo.processorCount)
            defaults.save()
            return defaults
        }

        // Migrate the old Native + Hinglish option into the clearer As It Is mode.
        if settings.transcriptionMode == .native && settings.language == "hinglish" {
            settings.transcriptionMode = .codeSwitch
            settings.asItIsSpokenStyle = .hinglish
            settings.language = "auto"
            settings.codeSwitchPrimaryLanguage = "en"
            settings.codeSwitchSecondaryLanguage = "hi"
            settings.save()
        }

        // Auto-correct: If language is not English but model is English-only, switch to multilingual
        if settings.language != "en" && settings.whisperModel.hasSuffix(".en") {
            let multilingualModel = settings.whisperModel.replacingOccurrences(of: ".en", with: "")
            NSLog("TalkFlowSettings: ⚠️ Auto-correcting model from '%@' to '%@' for language '%@'",
                  settings.whisperModel, multilingualModel, settings.language)
            settings.whisperModel = multilingualModel
            // Save the corrected settings
            settings.save()
        }

        NSLog("TalkFlowSettings: Loaded settings - whisperModel=%@, language=%@", settings.whisperModel, settings.language)
        return settings
    }

    func save() {
        if let data = try? JSONEncoder().encode(self) {
            UserDefaults.standard.set(data, forKey: "TalkFlowSettings")
        }
    }
}

extension TalkFlowSettings {
    mutating func applyOutputModeDefaults(_ mode: TranscriptionMode) {
        transcriptionMode = mode

        switch mode {
        case .native:
            if language == "hinglish" {
                language = "auto"
            }
            if language != "en" && whisperModel.hasSuffix(".en") {
                whisperModel = whisperModel.replacingOccurrences(of: ".en", with: "")
            }
        case .translation:
            translationSourceLanguage = "auto"
            translationTargetLanguage = "en"
            if whisperModel.hasSuffix(".en") {
                whisperModel = whisperModel.replacingOccurrences(of: ".en", with: "")
            }
        case .codeSwitch:
            applyAsItIsStyleDefaults()
        }
    }

    mutating func applyAsItIsStyleDefaults() {
        transcriptionMode = .codeSwitch

        switch asItIsSpokenStyle {
        case .autoMixed:
            codeSwitchPrimaryLanguage = "en"
            codeSwitchSecondaryLanguage = "hi"
        case .english:
            codeSwitchPrimaryLanguage = "en"
            codeSwitchSecondaryLanguage = "en"
        case .hinglish:
            codeSwitchPrimaryLanguage = "en"
            codeSwitchSecondaryLanguage = "hi"
        case .hindiRoman:
            codeSwitchPrimaryLanguage = "hi"
            codeSwitchSecondaryLanguage = "hi"
        }

        if asItIsSpokenStyle != .english && whisperModel.hasSuffix(".en") {
            whisperModel = whisperModel.replacingOccurrences(of: ".en", with: "")
        }
    }
}

// MARK: - Snippet Model
struct Snippet: Codable, Identifiable, Equatable, Hashable {
    let id: UUID
    var trigger: String  // Voice command to activate
    var content: String  // Text to insert
    var description: String

    init(id: UUID = UUID(), trigger: String, content: String, description: String = "") {
        self.id = id
        self.trigger = trigger
        self.content = content
        self.description = description
    }
}

// MARK: - Dictation Entry Model
struct DictationEntry: Codable, Identifiable, Hashable {
    let id: UUID
    let text: String
    let timestamp: Date
    let cancelled: Bool
    let wordCount: Int
    let suggestMailCleanup: Bool?

    init(id: UUID, text: String, timestamp: Date, cancelled: Bool, wordCount: Int, suggestMailCleanup: Bool? = nil) {
        self.id = id
        self.text = text
        self.timestamp = timestamp
        self.cancelled = cancelled
        self.wordCount = wordCount
        self.suggestMailCleanup = suggestMailCleanup
    }

    private static let preferenceKey = "TalkFloPersistDictationHistory"
    private static let entriesKey = "TalkFlowHistory"

    static func persistenceEnabled(defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: preferenceKey)
    }

    static func setPersistence(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: preferenceKey)
        if !enabled { clearSavedHistory(defaults: defaults) }
    }

    static func loadHistory(defaults: UserDefaults = .standard) -> [DictationEntry] {
        guard persistenceEnabled(defaults: defaults),
              let data = defaults.data(forKey: entriesKey),
              let entries = try? JSONDecoder().decode([DictationEntry].self, from: data) else {
            return []
        }
        return entries.filter { !$0.cancelled }
    }

    static func saveHistory(_ entries: [DictationEntry], defaults: UserDefaults = .standard) {
        guard persistenceEnabled(defaults: defaults),
              let data = try? JSONEncoder().encode(entries.filter { !$0.cancelled })
        else { return }
        defaults.set(data, forKey: entriesKey)
    }

    static func clearSavedHistory(defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: entriesKey)
    }

}
