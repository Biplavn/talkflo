import Foundation
import AppKit

// Do not record dictated commands, active app content, or text to disk.
private func cmdLog(_ message: @autoclosure () -> String) {}

@MainActor
class CommandExecutor: ObservableObject {
    static let shared = CommandExecutor()

    @Published var lastCommandResult: String?
    @Published var isExecuting = false
    @Published var currentAppContext: AppContext?

    // Text buffer to track what we've inserted (for undo/erase operations)
    private var textBuffer: [String] = []
    private let maxBufferSize = 50

    // Reference to action history for undo support
    private var actionHistory: ActionHistory {
        ActionHistory.shared
    }

    // Timing constants for keyboard simulation (nanoseconds)
    private enum Timing {
        static let betweenKeyPresses: UInt64 = 8_000_000     // 8ms - minimum reliable
        static let betweenWordSelections: UInt64 = 25_000_000 // 25ms - faster than before
        static let afterClipboardOp: UInt64 = 80_000_000     // 80ms - clipboard needs time
        static let afterSelectAll: UInt64 = 40_000_000       // 40ms
    }

    // macOS virtual key codes for keyboard simulation
    private enum KeyCode {
        static let a: UInt16 = 0          // A key (Select All with Cmd)
        static let z: UInt16 = 6          // Z key (Undo/Redo with Cmd)
        static let c: UInt16 = 8          // C key (Copy with Cmd)
        static let v: UInt16 = 9          // V key (Paste with Cmd)
        static let b: UInt16 = 11         // B key (Bold with Cmd)
        static let i: UInt16 = 34         // I key (Italic with Cmd)
        static let delete: UInt16 = 51    // Delete/Backspace key
        static let escape: UInt16 = 53    // Escape key
        static let leftArrow: UInt16 = 123 // Left arrow key
        static let rightArrow: UInt16 = 124 // Right arrow key
        static let downArrow: UInt16 = 125 // Down arrow key
        static let upArrow: UInt16 = 126   // Up arrow key
    }

    // App-specific key codes for undo (most use Cmd+Z, some use Ctrl+Z)
    private func getUndoModifiers(for context: AppContext) -> NSEvent.ModifierFlags {
        switch context.appCategory {
        case .terminal:
            return [.control] // Terminal uses Ctrl+Z
        default:
            return [.command] // Most apps use Cmd+Z
        }
    }

    /// Update current app context
    func updateContext() {
        currentAppContext = AppContext.current()
        cmdLog("Context updated: \(currentAppContext?.appName ?? "Unknown") (\(currentAppContext?.appCategory ?? .unknown))")
    }

    // Batch key operation for efficiency
    private func batchKeyPress(keyCode: UInt16, modifiers: NSEvent.ModifierFlags, count: Int) {
        let source = CGEventSource(stateID: .combinedSessionState)

        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }

        // Send all key events in rapid succession
        for _ in 0..<count {
            let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
            keyDown?.flags = flags
            let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)

            keyDown?.post(tap: .cghidEventTap)
            keyUp?.post(tap: .cghidEventTap)
            // No usleep — CGEvent queue is FIFO; sleeping blocks main thread for N*8ms
        }
    }

    func execute(_ command: ParsedVoiceCommand, context: String = "") async -> Bool {
        isExecuting = true
        defer { isExecuting = false }

        // Capture app context before execution
        updateContext()
        let appContext = currentAppContext ?? AppContext.current()

        cmdLog("Executing: \(command.type.displayName) with context='\(context)' in app=\(appContext.appName)")

        switch command.type {
        // Text manipulation commands
        case .eraseLastWords:
            return await eraseLastWords(count: Int(command.argument ?? "1") ?? 1)

        case .eraseLastSentence:
            return await eraseLastSentence()

        case .eraseAll:
            return await eraseAll()

        case .replaceWord:
            guard let args = command.argument?.components(separatedBy: "|"),
                  args.count == 2 else { return false }
            return await replaceWord(target: args[0], replacement: args[1])

        case .undo:
            return simulateUndo()

        case .redo:
            return simulateRedo()

        case .newLine:
            return insertText("\n")

        case .newParagraph:
            return insertText("\n\n")

        // AI-powered commands
        case .summarize:
            return await processWithAI(text: context, instruction: "Summarize this text concisely")

        case .expandText:
            return await processWithAI(text: context, instruction: "Expand and elaborate on this text with more detail")

        case .improveGrammar:
            return await processWithAI(text: context, instruction: "Fix grammar and improve the writing quality of this text")

        case .makeFormal:
            return await processWithAI(text: context, instruction: "Rewrite this text in a formal, professional tone")

        case .makeCasual:
            return await processWithAI(text: context, instruction: "Rewrite this text in a casual, friendly tone")

        case .fixSpelling:
            return await processWithAI(text: context, instruction: "Fix all spelling errors in this text")

        case .translateTo:
            let language = command.argument ?? "Spanish"
            return await processWithAI(text: context, instruction: "Translate this text to \(language)")

        // Selection commands
        case .selectAll:
            return simulateSelectAll()

        case .selectLastSentence:
            return await selectLastSentence()

        case .selectLastParagraph:
            return await selectLastParagraph()

        // Formatting commands
        case .makeBold:
            return simulateBold()

        case .makeItalic:
            return simulateItalic()

        case .makeHeading:
            return await makeHeading()

        case .makeBulletList:
            return await makeBulletList()

        default:
            print("CommandExecutor: Unknown command")
            return false
        }
    }

    /// Execute a compound command (multiple commands in sequence)
    func executeCompound(_ compound: CompoundCommand, context: String = "") async -> Bool {
        cmdLog("Executing compound command with \(compound.commands.count) commands")

        var allSucceeded = true
        var currentContext = context

        for (index, cmd) in compound.commands.enumerated() {
            cmdLog("  Executing command \(index + 1): \(cmd.type.displayName)")

            let success = await execute(cmd, context: currentContext)
            if !success {
                cmdLog("  Command \(index + 1) failed, stopping chain")
                allSucceeded = false
                break
            }

            // Small delay between chained commands
            try? await Task.sleep(nanoseconds: 100_000_000) // 100ms

            // Update context for next command (use current transcription)
            currentContext = await MainActor.run {
                AppState.shared.transcriptionEngine.currentText
            }
        }

        return allSucceeded
    }

    // MARK: - Text Manipulation

    private func eraseLastWords(count: Int) async -> Bool {
        cmdLog("Erasing last \(count) words (optimized)...")

        // Record action for undo
        let action = ActionRecord(
            type: .textDelete,
            originalText: "\(count) words",
            newText: "",
            commandName: "Erase \(count) word\(count > 1 ? "s" : "")"
        )
        actionHistory.recordAction(action)

        // Optimized: Batch select all words at once with minimal delays
        cmdLog("  Batch selecting \(count) words...")

        // Use batch key press for word selection (Shift+Option+Left Arrow)
        batchKeyPress(keyCode: KeyCode.leftArrow, modifiers: [.shift, .option], count: count)

        // Brief pause to let selection complete
        try? await Task.sleep(nanoseconds: Timing.betweenWordSelections)

        // Delete selection
        cmdLog("  Deleting selection...")
        simulateKeyPress(keyCode: KeyCode.delete, modifiers: [])
        cmdLog("Erase complete (took ~\(count * 8 + 25)ms)")
        return true
    }

    private func eraseLastSentence() async -> Bool {
        cmdLog("Erasing last sentence (optimized)...")

        // Record action for undo
        let action = ActionRecord(
            type: .textDelete,
            originalText: "last sentence",
            newText: "",
            commandName: "Erase Last Sentence"
        )
        actionHistory.recordAction(action)

        // Optimized: Batch select ~10 words worth of text
        batchKeyPress(keyCode: KeyCode.leftArrow, modifiers: [.shift, .option], count: 10)
        try? await Task.sleep(nanoseconds: Timing.betweenWordSelections)
        simulateKeyPress(keyCode: KeyCode.delete, modifiers: [])
        return true
    }

    private func eraseAll() async -> Bool {
        cmdLog("Erasing all text...")

        // Record action for undo
        let action = ActionRecord(
            type: .textDelete,
            originalText: "all text",
            newText: "",
            commandName: "Erase All"
        )
        actionHistory.recordAction(action)

        simulateSelectAll()
        simulateKeyPress(keyCode: KeyCode.delete, modifiers: [])
        return true
    }

    private func replaceWord(target: String, replacement: String) async -> Bool {
        cmdLog("Replacing '\(target)' with '\(replacement)'...")

        // Record action for undo
        let action = ActionRecord(
            type: .textReplace,
            originalText: target,
            newText: replacement,
            commandName: "Replace '\(target)' with '\(replacement)'"
        )
        actionHistory.recordAction(action)

        // Use Cmd+H (Find and Replace) or manual approach
        // For simplicity, we'll select all, copy, modify, and paste back
        // This is a simplified implementation
        simulateSelectAll()

        // Get current text from clipboard after copying
        simulateKeyPress(keyCode: KeyCode.c, modifiers: [.command])

        try? await Task.sleep(nanoseconds: 100_000_000) // 100ms

        if let text = NSPasteboard.general.string(forType: .string) {
            let newText = text.replacingOccurrences(of: target, with: replacement)
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(newText, forType: .string)
            simulateKeyPress(keyCode: KeyCode.v, modifiers: [.command])
            return true
        }
        return false
    }

    // MARK: - Selection Commands

    private func selectLastSentence() async -> Bool {
        // Optimized: Batch select backwards to approximate sentence start (~15 words)
        batchKeyPress(keyCode: KeyCode.leftArrow, modifiers: [.shift, .option], count: 15)
        return true
    }

    private func selectLastParagraph() async -> Bool {
        // Select current paragraph (select to line start)
        simulateKeyPress(keyCode: KeyCode.leftArrow, modifiers: [.shift, .command])
        return true
    }

    // MARK: - Formatting Commands

    private func makeHeading() async -> Bool {
        // Select line, then make it a heading (app-dependent)
        // For Markdown: prepend with "# "
        simulateKeyPress(keyCode: KeyCode.leftArrow, modifiers: [.command]) // Move to line start
        insertText("# ")
        return true
    }

    private func makeBulletList() async -> Bool {
        simulateKeyPress(keyCode: KeyCode.leftArrow, modifiers: [.command]) // Move to line start
        insertText("• ")
        return true
    }

    // MARK: - AI Processing

    private func processWithAI(text: String, instruction: String) async -> Bool {
        cmdLog("processWithAI - instruction: '\(instruction)'")
        cmdLog("processWithAI - text to process: '\(text)'")

        guard !text.isEmpty else {
            cmdLog("ERROR: No text to process!")
            // Notify user about the error
            await MainActor.run {
                AppState.shared.showError("No text available to process. Please dictate some text first.")
            }
            return false
        }

        // Play processing sound to indicate AI is working
        Task { @MainActor in
            AppState.shared.playProcessingSound()
        }

        // Use LLMService (falls back to local processing if not configured)
        cmdLog("Calling LLMService...")
        let result = await LLMService.shared.process(text: text, instruction: instruction)

        if let result = result {
            cmdLog("AI result: '\(result)'")

            // Record action for undo
            let action = ActionRecord(
                type: .aiTransform,
                originalText: text,
                newText: result,
                commandName: instruction
            )
            actionHistory.recordAction(action)

            // Select all and replace with result
            simulateSelectAll()
            try? await Task.sleep(nanoseconds: 50_000_000)
            insertText(result)
            cmdLog("Text replaced successfully")
            return true
        }
        cmdLog("ERROR: LLMService returned nil")
        // Notify user about the AI processing failure
        await MainActor.run {
            AppState.shared.showError("AI processing failed. Please check your AI settings or try again.")
        }
        return false
    }

    // MARK: - Keyboard Simulation Helpers

    private func simulateKeyPress(keyCode: UInt16, modifiers: NSEvent.ModifierFlags) {
        let source = CGEventSource(stateID: .combinedSessionState)

        var flags: CGEventFlags = []
        if modifiers.contains(.command) { flags.insert(.maskCommand) }
        if modifiers.contains(.shift) { flags.insert(.maskShift) }
        if modifiers.contains(.option) { flags.insert(.maskAlternate) }
        if modifiers.contains(.control) { flags.insert(.maskControl) }

        let keyDown = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: true)
        keyDown?.flags = flags
        let keyUp = CGEvent(keyboardEventSource: source, virtualKey: keyCode, keyDown: false)

        keyDown?.post(tap: .cghidEventTap)
        keyUp?.post(tap: .cghidEventTap)
        // No usleep — CGEvent queue is FIFO; sleeping blocks main thread
    }

    private func simulateUndo() -> Bool {
        cmdLog("Executing undo...")

        // Check if we have an action in history to provide feedback
        if let lastAction = actionHistory.getLastAction() {
            cmdLog("Undoing: \(lastAction.commandName) (\(lastAction.type.rawValue))")
        }

        // Use context-aware undo (Cmd+Z for most apps, Ctrl+Z for terminal)
        let context = currentAppContext ?? AppContext.current()

        if context.appCategory == .terminal {
            cmdLog("Using Ctrl+Z for terminal")
            simulateKeyPress(keyCode: KeyCode.z, modifiers: [.control])
        } else {
            simulateKeyPress(keyCode: KeyCode.z, modifiers: [.command])
        }

        // Play undo sound for feedback
        Task { @MainActor in
            AppState.shared.playUndoSound()
        }

        // Remove from our history after undo
        actionHistory.removeLastAction()

        return true
    }

    private func simulateRedo() -> Bool {
        simulateKeyPress(keyCode: KeyCode.z, modifiers: [.command, .shift])
        return true
    }

    @discardableResult
    private func simulateSelectAll() -> Bool {
        simulateKeyPress(keyCode: KeyCode.a, modifiers: [.command])
        return true
    }

    private func simulateBold() -> Bool {
        simulateKeyPress(keyCode: KeyCode.b, modifiers: [.command])
        return true
    }

    private func simulateItalic() -> Bool {
        simulateKeyPress(keyCode: KeyCode.i, modifiers: [.command])
        return true
    }

    @discardableResult
    private func insertText(_ text: String, recordInHistory: Bool = false, commandName: String = "Insert Text") -> Bool {
        let pasteboard = NSPasteboard.general
        let oldContents = pasteboard.string(forType: .string)

        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)

        simulateKeyPress(keyCode: KeyCode.v, modifiers: [.command])

        // Restore clipboard
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
            if let old = oldContents {
                pasteboard.clearContents()
                pasteboard.setString(old, forType: .string)
            }
        }

        // Track in buffer
        textBuffer.append(text)
        if textBuffer.count > maxBufferSize {
            textBuffer.removeFirst()
        }

        // Optionally record in history for undo support
        if recordInHistory {
            let action = ActionRecord(
                type: .textInsert,
                originalText: "",
                newText: text,
                commandName: commandName
            )
            actionHistory.recordAction(action)
        }

        return true
    }

    // MARK: - Public API for undo

    /// Undo the last action using history
    func undoLastAction() -> Bool {
        return simulateUndo()
    }

    /// Check if undo is available
    var canUndo: Bool {
        return actionHistory.canUndo
    }

    /// Get description of what will be undone
    var undoDescription: String? {
        return actionHistory.lastActionDescription
    }

    // MARK: - Context Awareness (Selected Text Support)

    /// Get currently selected text in the active application
    /// Returns nil if no text is selected or if unable to access
    func getSelectedText() async -> String? {
        cmdLog("Getting selected text...")

        // Save current clipboard contents
        let pasteboard = NSPasteboard.general
        let oldContents = pasteboard.string(forType: .string)

        // Clear clipboard
        pasteboard.clearContents()

        // Simulate Cmd+C to copy selection
        simulateKeyPress(keyCode: KeyCode.c, modifiers: [.command])

        // Small delay to allow copy to complete
        try? await Task.sleep(nanoseconds: 100_000_000) // 100ms

        // Get copied text
        let selectedText = pasteboard.string(forType: .string)

        // Restore original clipboard contents
        pasteboard.clearContents()
        if let old = oldContents {
            pasteboard.setString(old, forType: .string)
        }

        // If selectedText is same as old contents, nothing was selected
        if selectedText == oldContents || selectedText?.isEmpty == true {
            cmdLog("No text selected")
            return nil
        }

        cmdLog("Selected text: '\(selectedText ?? "")'")
        return selectedText
    }

    /// Check if there's selected text and use it as context for commands
    func getContextForCommand() async -> String {
        // First try to get selected text
        if let selected = await getSelectedText(), !selected.isEmpty {
            cmdLog("Using selected text as context")
            return selected
        }

        // Fall back to transcription context
        let context = await MainActor.run {
            AppState.shared.transcriptionEngine.currentText
        }
        cmdLog("Using transcription context: '\(context)'")
        return context
    }
}

