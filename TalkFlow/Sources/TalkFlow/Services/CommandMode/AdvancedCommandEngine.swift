import Foundation
import AppKit
import Combine

/// Best-in-class Command Engine with state machine, intent recognition, and smart execution
@MainActor
public class AdvancedCommandEngine: ObservableObject {
    public static let shared = AdvancedCommandEngine()

    // MARK: - Published State

    @Published public private(set) var state: CommandState = .idle
    /// Counter incremented on each state change — used to cancel stale delayed transitions
    private var stateGeneration: Int = 0
    @Published public private(set) var currentCommand: RecognizedCommand?
    @Published public private(set) var commandHistory: [CommandHistoryEntry] = []
    @Published public private(set) var suggestions: [CommandSuggestion] = []
    @Published public private(set) var isProcessing = false
    @Published public private(set) var confidenceLevel: Float = 0

    // MARK: - Subsystems

    private let nlParser = NaturalLanguageCommandParser.shared
    private let macroSystem = CommandMacroSystem.shared
    private let suggester = ContextualCommandSuggester.shared
    private let feedback = CommandFeedbackSystem.shared

    // MARK: - State Machine

    public enum CommandState: Equatable {
        case idle                           // Not in command mode
        case listening                      // Listening for command
        case recognizing(partial: String)   // Actively recognizing
        case confirming(command: String)    // Awaiting confirmation for low-confidence
        case executing                      // Command being executed
        case awaitingFollowUp               // Waiting for additional input
        case error(message: String)         // Error state

        public var isActive: Bool {
            switch self {
            case .idle:
                return false
            default:
                return true
            }
        }
    }

    // MARK: - Command Types

    public struct RecognizedCommand: Identifiable, Sendable {
        public let id = UUID()
        public let intent: CommandIntent
        public let confidence: Float
        public let rawText: String
        public let parameters: [String: String]
        public let alternatives: [CommandAlternative]
        public let timestamp: Date

        public init(intent: CommandIntent, confidence: Float, rawText: String,
                   parameters: [String: String] = [:], alternatives: [CommandAlternative] = []) {
            self.intent = intent
            self.confidence = confidence
            self.rawText = rawText
            self.parameters = parameters
            self.alternatives = alternatives
            self.timestamp = Date()
        }

        public var parametersCopy: [String: String] { parameters }
    }

    public struct CommandAlternative: Sendable {
        public let intent: CommandIntent
        public let confidence: Float
        public let display: String
    }

    public enum CommandIntent: String, CaseIterable, Sendable {
        // Text Manipulation
        case delete
        case deleteWords
        case deleteSentence
        case deleteParagraph
        case deleteAll
        case replace
        case insert
        case undo
        case redo

        // Cursor & Selection
        case select
        case selectAll
        case selectWord
        case selectSentence
        case selectParagraph
        case moveCursor
        case goToStart
        case goToEnd

        // Formatting
        case bold
        case italic
        case underline
        case strikethrough
        case heading
        case bulletList
        case numberedList
        case codeBlock
        case quote

        // AI Operations
        case rewrite
        case summarize
        case expand
        case simplify
        case fixGrammar
        case fixSpelling
        case makeFormal
        case makeCasual
        case translate
        case explain

        // Clipboard
        case copy
        case cut
        case paste

        // Navigation
        case newLine
        case newParagraph
        case tab
        case scrollUp
        case scrollDown

        // Control
        case confirm
        case cancel
        case help
        case repeat_last = "repeat"

        // Custom/Macro
        case macro

        public var category: CommandCategory {
            switch self {
            case .delete, .deleteWords, .deleteSentence, .deleteParagraph, .deleteAll,
                 .replace, .insert, .undo, .redo:
                return .textManipulation
            case .select, .selectAll, .selectWord, .selectSentence, .selectParagraph,
                 .moveCursor, .goToStart, .goToEnd:
                return .selection
            case .bold, .italic, .underline, .strikethrough, .heading,
                 .bulletList, .numberedList, .codeBlock, .quote:
                return .formatting
            case .rewrite, .summarize, .expand, .simplify, .fixGrammar, .fixSpelling,
                 .makeFormal, .makeCasual, .translate, .explain:
                return .ai
            case .copy, .cut, .paste:
                return .clipboard
            case .newLine, .newParagraph, .tab, .scrollUp, .scrollDown:
                return .navigation
            case .confirm, .cancel, .help, .repeat_last:
                return .control
            case .macro:
                return .custom
            }
        }

        public var requiresSelection: Bool {
            switch self {
            case .bold, .italic, .underline, .strikethrough, .copy, .cut,
                 .rewrite, .summarize, .expand, .simplify, .fixGrammar, .fixSpelling,
                 .makeFormal, .makeCasual, .translate, .explain:
                return true
            default:
                return false
            }
        }

        public var isAIPowered: Bool {
            category == .ai
        }
    }

    public enum CommandCategory: String, CaseIterable {
        case textManipulation = "Text"
        case selection = "Selection"
        case formatting = "Format"
        case ai = "AI"
        case clipboard = "Clipboard"
        case navigation = "Navigate"
        case control = "Control"
        case custom = "Custom"
    }

    public struct CommandHistoryEntry: Identifiable {
        public let id = UUID()
        public let command: RecognizedCommand
        public let result: CommandResult
        public let timestamp: Date
        public let contextSnapshot: String?
    }

    public struct CommandResult {
        public let success: Bool
        public let message: String?
        public let affectedText: String?
        public let canUndo: Bool
    }

    public struct CommandSuggestion: Identifiable {
        public let id = UUID()
        public let intent: CommandIntent
        public let displayText: String
        public let confidence: Float
        public let reason: SuggestionReason

        public enum SuggestionReason {
            case contextual      // Based on current app/selection
            case frequent        // User uses this often
            case recent          // Recently used
            case followUp        // Natural follow-up to last command
        }
    }

    // MARK: - Configuration

    public struct Configuration {
        public var confirmationThreshold: Float = 0.7  // Below this, ask for confirmation
        public var autoExecuteThreshold: Float = 0.9   // Above this, execute immediately
        public var enableMacros: Bool = true
        public var enableSuggestions: Bool = true
        public var enableAudioFeedback: Bool = true
        public var maxHistorySize: Int = 100
        public var suggestionCount: Int = 5

        public init() {}
    }

    private var config = Configuration()

    // MARK: - Private State

    private var cancellables = Set<AnyCancellable>()
    private var lastCommand: RecognizedCommand?
    private var pendingConfirmation: RecognizedCommand?
    private var commandStartTime: Date?

    // MARK: - Initialization

    private init() {
        setupBindings()
        loadHistory()
    }

    private func setupBindings() {
        // React to state changes
        $state
            .removeDuplicates()
            .sink { [weak self] newState in
                self?.handleStateChange(newState)
            }
            .store(in: &cancellables)
    }

    // MARK: - Public API

    /// Enter command mode
    public func enterCommandMode() {
        guard state == .idle else { return }

        state = .listening
        commandStartTime = Date()
        feedback.playEnterCommandMode()

        // Update suggestions based on context
        if config.enableSuggestions {
            Task {
                await updateSuggestions()
            }
        }

        NSLog("AdvancedCommandEngine: Entered command mode")
    }

    /// Exit command mode
    public func exitCommandMode() {
        let wasActive = state.isActive

        state = .idle
        currentCommand = nil
        pendingConfirmation = nil
        suggestions.removeAll()

        if wasActive {
            feedback.playExitCommandMode()
        }

        NSLog("AdvancedCommandEngine: Exited command mode")
    }

    /// Process voice input for command recognition
    public func processInput(_ text: String, isFinal: Bool) async {
        guard state.isActive else { return }

        let trimmedText = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedText.isEmpty else { return }

        // Update state with partial recognition
        if !isFinal {
            state = .recognizing(partial: trimmedText)
            return
        }

        isProcessing = true
        defer { isProcessing = false }


        // Check for macro first
        if config.enableMacros, let macroResult = await macroSystem.checkMacro(trimmedText) {
            await executeMacro(macroResult)
            return
        }

        // Parse command using NL parser
        let recognized = await nlParser.parseCommand(
            text: trimmedText,
            context: getCurrentContext()
        )

        currentCommand = recognized
        confidenceLevel = recognized.confidence

        // Decide action based on confidence
        if recognized.confidence >= config.autoExecuteThreshold {
            // High confidence - execute immediately
            await executeCommand(recognized)
        } else if recognized.confidence >= config.confirmationThreshold {
            // Medium confidence - execute but allow undo
            await executeCommand(recognized, allowUndo: true)
        } else if recognized.confidence > 0.3 {
            // Low confidence - ask for confirmation
            state = .confirming(command: recognized.rawText)
            pendingConfirmation = recognized
            feedback.playNeedsConfirmation()

            // Show alternatives if available
            if !recognized.alternatives.isEmpty {
                suggestions = recognized.alternatives.map { alt in
                    CommandSuggestion(
                        intent: alt.intent,
                        displayText: alt.display,
                        confidence: alt.confidence,
                        reason: .contextual
                    )
                }
            }
        } else {
            // Very low confidence - might not be a command
            state = .error(message: "Didn't understand: \(trimmedText)")
            feedback.playError()
        }
    }

    /// Confirm a pending command
    public func confirmCommand() async {
        guard let command = pendingConfirmation else { return }

        pendingConfirmation = nil
        await executeCommand(command)
    }

    /// Select an alternative command
    public func selectAlternative(_ index: Int) async {
        guard let command = currentCommand,
              index < command.alternatives.count else { return }

        let alternative = command.alternatives[index]
        let newCommand = RecognizedCommand(
            intent: alternative.intent,
            confidence: 1.0,  // User selected, so full confidence
            rawText: command.rawText
        )

        pendingConfirmation = nil
        await executeCommand(newCommand)
    }

    /// Cancel current command
    public func cancelCommand() {
        pendingConfirmation = nil
        state = .listening
        feedback.playCancel()
    }

    /// Repeat last command
    public func repeatLastCommand() async {
        guard let last = lastCommand else {
            feedback.playError()
            return
        }

        await executeCommand(last)
    }

    /// Get help for available commands
    public func getHelp() -> [CommandCategory: [CommandIntent]] {
        var help: [CommandCategory: [CommandIntent]] = [:]

        for intent in CommandIntent.allCases {
            let category = intent.category
            if help[category] == nil {
                help[category] = []
            }
            help[category]?.append(intent)
        }

        return help
    }

    /// Configure the engine
    public func configure(_ config: Configuration) {
        self.config = config
    }

    // MARK: - Command Execution

    private func executeCommand(_ command: RecognizedCommand, allowUndo: Bool = true) async {
        state = .executing
        feedback.playExecuting()

        NSLog("AdvancedCommandEngine: Executing \(command.intent.rawValue) with confidence \(command.confidence)")

        // Get context for execution
        let context = await getExecutionContext()

        // Execute based on intent
        let result = await executeIntent(command.intent, parameters: command.parametersCopy, context: context)

        // Record in history
        let entry = CommandHistoryEntry(
            command: command,
            result: result,
            timestamp: Date(),
            contextSnapshot: context.selectedText
        )
        addToHistory(entry)

        // Update state (don't record control commands as lastCommand to prevent repeat_last recursion)
        if result.success {
            let controlIntents: Set<CommandIntent> = [.confirm, .cancel, .repeat_last, .help]
            if !controlIntents.contains(command.intent) {
                lastCommand = command
            }
            feedback.playSuccess()

            // Check for follow-up suggestions
            if config.enableSuggestions {
                await updateSuggestionsForFollowUp(command)
            }

            state = .awaitingFollowUp
        } else {
            state = .error(message: result.message ?? "Command failed")
            feedback.playError()
        }
    }

    private func executeIntent(
        _ intent: CommandIntent,
        parameters: [String: String],
        context: ExecutionContext
    ) async -> CommandResult {
        let executor = CommandExecutor.shared

        switch intent {
        // Text Manipulation
        case .delete, .deleteWords:
            let count = Int(parameters["count"] ?? "1") ?? 1
            let success = await executor.execute(
                ParsedVoiceCommand(type: .eraseLastWords, argument: "\(count)", rawText: ""),
                context: context.selectedText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .deleteSentence:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .eraseLastSentence, rawText: ""),
                context: context.selectedText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .deleteAll:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .eraseAll, rawText: ""),
                context: context.selectedText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .undo:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .undo, rawText: ""),
                context: ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: false)

        case .redo:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .redo, rawText: ""),
                context: ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: false)

        case .newLine:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .newLine, rawText: ""),
                context: ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .newParagraph:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .newParagraph, rawText: ""),
                context: ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        // Formatting
        case .bold:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .makeBold, rawText: ""),
                context: context.selectedText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .italic:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .makeItalic, rawText: ""),
                context: context.selectedText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        // AI Operations
        case .fixGrammar:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .improveGrammar, rawText: ""),
                context: context.selectedText ?? context.recentText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .fixSpelling:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .fixSpelling, rawText: ""),
                context: context.selectedText ?? context.recentText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .makeFormal:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .makeFormal, rawText: ""),
                context: context.selectedText ?? context.recentText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .makeCasual:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .makeCasual, rawText: ""),
                context: context.selectedText ?? context.recentText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .summarize:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .summarize, rawText: ""),
                context: context.selectedText ?? context.recentText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .expand:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .expandText, rawText: ""),
                context: context.selectedText ?? context.recentText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .translate:
            let language = parameters["language"] ?? "Spanish"
            let success = await executor.execute(
                ParsedVoiceCommand(type: .translateTo, argument: language, rawText: ""),
                context: context.selectedText ?? context.recentText ?? ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: true)

        case .selectAll:
            let success = await executor.execute(
                ParsedVoiceCommand(type: .selectAll, rawText: ""),
                context: ""
            )
            return CommandResult(success: success, message: nil, affectedText: nil, canUndo: false)

        case .confirm:
            await confirmCommand()
            return CommandResult(success: true, message: nil, affectedText: nil, canUndo: false)

        case .cancel:
            cancelCommand()
            return CommandResult(success: true, message: nil, affectedText: nil, canUndo: false)

        case .repeat_last:
            await repeatLastCommand()
            return CommandResult(success: true, message: nil, affectedText: nil, canUndo: false)

        case .help:
            // Show help UI
            return CommandResult(success: true, message: "Help displayed", affectedText: nil, canUndo: false)

        default:
            NSLog("AdvancedCommandEngine: Unhandled intent: \(intent)")
            return CommandResult(success: false, message: "Command not implemented", affectedText: nil, canUndo: false)
        }
    }

    private func executeMacro(_ macro: CommandMacroSystem.MacroResult) async {

        for step in macro.steps {
            let stepCommand = RecognizedCommand(
                intent: step.intent,
                confidence: 1.0,
                rawText: macro.name,
                parameters: step.parameters
            )
            await executeCommand(stepCommand, allowUndo: false)

            // Small delay between steps
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
    }

    // MARK: - Context & Suggestions

    private struct ExecutionContext {
        let appContext: AppContext
        let selectedText: String?
        let recentText: String?
        let cursorPosition: CursorPosition

        enum CursorPosition {
            case start
            case middle
            case end
            case unknown
        }
    }

    private func getCurrentContext() -> NaturalLanguageCommandParser.CommandContext {
        let appContext = AppContext.current()
        return NaturalLanguageCommandParser.CommandContext(
            appContext: appContext,
            recentCommands: commandHistory.suffix(5).map { $0.command.intent },
            selectedText: nil,  // Would need to fetch
            recentText: AppState.shared.transcriptionEngine.currentText
        )
    }

    private func getExecutionContext() async -> ExecutionContext {
        let appContext = AppContext.current()
        let selectedText = await CommandExecutor.shared.getSelectedText()
        let recentText = AppState.shared.transcriptionEngine.currentText

        return ExecutionContext(
            appContext: appContext,
            selectedText: selectedText,
            recentText: recentText,
            cursorPosition: .unknown
        )
    }

    private func updateSuggestions() async {
        let context = getCurrentContext()
        suggestions = await suggester.getSuggestions(context: context, limit: config.suggestionCount)
    }

    private func updateSuggestionsForFollowUp(_ command: RecognizedCommand) async {
        suggestions = await suggester.getFollowUpSuggestions(
            after: command.intent,
            limit: config.suggestionCount
        )
    }

    // MARK: - History Management

    private func addToHistory(_ entry: CommandHistoryEntry) {
        commandHistory.insert(entry, at: 0)

        if commandHistory.count > config.maxHistorySize {
            commandHistory.removeLast()
        }

        saveHistory()
    }

    private func loadHistory() {
        // Would load from UserDefaults or file
    }

    private func saveHistory() {
        // Would save to UserDefaults or file
    }

    // MARK: - State Handling

    private func handleStateChange(_ newState: CommandState) {
        NSLog("AdvancedCommandEngine: State changed to \(newState)")
        stateGeneration += 1
        let gen = stateGeneration

        switch newState {
        case .idle:
            isProcessing = false
        case .listening:
            isProcessing = false
        case .recognizing:
            isProcessing = true
        case .confirming:
            isProcessing = false
        case .executing:
            isProcessing = true
        case .awaitingFollowUp:
            isProcessing = false
            // Auto-transition back to listening after delay (cancelled if state changes again)
            Task {
                try? await Task.sleep(nanoseconds: 500_000_000)
                if case .awaitingFollowUp = state, stateGeneration == gen {
                    state = .listening
                }
            }
        case .error:
            isProcessing = false
            // Auto-recover after showing error (cancelled if state changes again)
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if case .error = state, stateGeneration == gen {
                    state = .listening
                }
            }
        }
    }
}
