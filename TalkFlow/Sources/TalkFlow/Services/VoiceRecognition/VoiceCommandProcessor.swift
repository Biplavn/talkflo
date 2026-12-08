import Foundation

/// Voice command processor for handling dictation commands
/// Supports course correction, navigation, formatting, and custom macros
public actor VoiceCommandProcessor {
    public static let shared = VoiceCommandProcessor()

    // MARK: - Command Types

    public enum CommandCategory: String, Sendable, CaseIterable {
        case deletion       // scratch that, delete that
        case correction     // actually, I mean, not X but Y
        case navigation     // go back, next line, select all
        case formatting     // make that bold, new paragraph
        case punctuation    // period, comma, question mark
        case control        // stop, pause, resume
        case custom         // user-defined macros
    }

    // MARK: - Command Definitions

    private struct CommandPattern: Sendable {
        let pattern: String
        let category: CommandCategory
        let handler: @Sendable (String, [String]) -> VoiceCommand
    }

    private static let commandPatterns: [(pattern: String, category: CommandCategory, action: CommandAction)] = [
        // Deletion commands
        ("scratch that", .deletion, .deleteAll),
        ("delete that", .deletion, .deleteAll),
        ("erase that", .deletion, .deleteAll),
        ("undo that", .deletion, .deleteAll),
        ("take that back", .deletion, .deleteAll),
        ("never mind", .deletion, .deleteAll),
        ("forget that", .deletion, .deleteAll),
        ("no wait", .deletion, .deleteAll),
        ("cancel", .deletion, .deleteAll),

        // Partial deletion
        ("delete last word", .deletion, .deleteWords(1)),
        ("delete last two words", .deletion, .deleteWords(2)),
        ("delete last three words", .deletion, .deleteWords(3)),
        ("delete last sentence", .deletion, .deleteSentence),
        ("delete last line", .deletion, .deleteLine),

        // Correction commands
        ("actually", .correction, .replaceWithFollowing),
        ("i mean", .correction, .replaceWithFollowing),
        ("sorry", .correction, .replaceWithFollowing),
        ("correction", .correction, .replaceWithFollowing),
        ("change that to", .correction, .replaceWithFollowing),
        ("make that", .correction, .replaceWithFollowing),

        // Navigation commands
        ("go back", .navigation, .moveCursor(.back)),
        ("go forward", .navigation, .moveCursor(.forward)),
        ("new line", .navigation, .insert("\n")),
        ("next line", .navigation, .insert("\n")),
        ("new paragraph", .navigation, .insert("\n\n")),
        ("next paragraph", .navigation, .insert("\n\n")),
        ("tab", .navigation, .insert("\t")),
        ("indent", .navigation, .insert("\t")),

        // Formatting commands
        ("all caps", .formatting, .format(.uppercase)),
        ("lowercase", .formatting, .format(.lowercase)),
        ("capitalize", .formatting, .format(.capitalize)),
        ("bold", .formatting, .format(.bold)),
        ("italic", .formatting, .format(.italic)),
        ("underline", .formatting, .format(.underline)),

        // Punctuation commands
        ("period", .punctuation, .insert(".")),
        ("full stop", .punctuation, .insert(".")),
        ("comma", .punctuation, .insert(",")),
        ("question mark", .punctuation, .insert("?")),
        ("exclamation mark", .punctuation, .insert("!")),
        ("exclamation point", .punctuation, .insert("!")),
        ("colon", .punctuation, .insert(":")),
        ("semicolon", .punctuation, .insert(";")),
        ("hyphen", .punctuation, .insert("-")),
        ("dash", .punctuation, .insert("—")),
        ("open parenthesis", .punctuation, .insert("(")),
        ("close parenthesis", .punctuation, .insert(")")),
        ("open bracket", .punctuation, .insert("[")),
        ("close bracket", .punctuation, .insert("]")),
        ("open quote", .punctuation, .insert("\"")),
        ("close quote", .punctuation, .insert("\"")),
        ("quote", .punctuation, .insert("\"")),
        ("apostrophe", .punctuation, .insert("'")),
        ("at sign", .punctuation, .insert("@")),
        ("hashtag", .punctuation, .insert("#")),
        ("dollar sign", .punctuation, .insert("$")),
        ("percent", .punctuation, .insert("%")),
        ("ampersand", .punctuation, .insert("&")),
        ("asterisk", .punctuation, .insert("*")),
        ("plus sign", .punctuation, .insert("+")),
        ("equals sign", .punctuation, .insert("=")),
        ("slash", .punctuation, .insert("/")),
        ("backslash", .punctuation, .insert("\\")),

        // Control commands
        ("stop listening", .control, .stopListening),
        ("pause", .control, .pause),
        ("resume", .control, .resume),
    ]

    // Regex patterns for complex commands
    private static let regexPatterns: [(regex: String, category: CommandCategory, handler: @Sendable (NSTextCheckingResult, String) -> CommandAction?)] = [
        // "not X but Y" pattern
        (
            "\\bnot\\s+(\\w+)\\s+but\\s+(\\w+)\\b",
            .correction,
            { match, text in
                guard match.numberOfRanges >= 3,
                      let wrongRange = Range(match.range(at: 1), in: text),
                      let correctRange = Range(match.range(at: 2), in: text) else { return nil }
                return .replaceWord(String(text[wrongRange]), with: String(text[correctRange]))
            }
        ),

        // "delete last N words" pattern
        (
            "delete\\s+last\\s+(\\d+|one|two|three|four|five|six|seven|eight|nine|ten)\\s+words?",
            .deletion,
            { match, text in
                guard match.numberOfRanges >= 2,
                      let numRange = Range(match.range(at: 1), in: text) else { return nil }
                let numStr = String(text[numRange]).lowercased()
                let count = parseNumber(numStr)
                return .deleteWords(count)
            }
        ),

        // "replace X with Y" pattern
        (
            "replace\\s+(.+?)\\s+with\\s+(.+?)(?:\\s*$|\\s*\\.)",
            .correction,
            { match, text in
                guard match.numberOfRanges >= 3,
                      let oldRange = Range(match.range(at: 1), in: text),
                      let newRange = Range(match.range(at: 2), in: text) else { return nil }
                return .replaceWord(String(text[oldRange]), with: String(text[newRange]))
            }
        ),

        // "insert X" pattern
        (
            "insert\\s+(.+?)(?:\\s*$|\\s*\\.)",
            .navigation,
            { match, text in
                guard match.numberOfRanges >= 2,
                      let insertRange = Range(match.range(at: 1), in: text) else { return nil }
                return .insert(String(text[insertRange]))
            }
        ),
    ]

    // MARK: - Custom Macros

    private var customMacros: [String: String] = [:]

    // MARK: - Public API

    /// Check if text contains a voice command
    public func checkForCommand(
        text: String,
        sessionHistory: [VoiceRecognitionEngine.TranscriptionSegment]
    ) async -> VoiceCommand? {
        let normalizedText = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // Check simple patterns first (faster)
        for (pattern, category, action) in Self.commandPatterns {
            if normalizedText.hasPrefix(pattern) || normalizedText.contains(" \(pattern)") {
                let followingText = extractFollowingText(from: text, after: pattern)
                return VoiceCommand(
                    category: category,
                    action: action,
                    originalText: text,
                    parameter: followingText
                )
            }
        }

        // Check regex patterns for complex commands
        for (regexPattern, category, handler) in Self.regexPatterns {
            if let regex = try? NSRegularExpression(pattern: regexPattern, options: .caseInsensitive) {
                let range = NSRange(normalizedText.startIndex..., in: normalizedText)
                if let match = regex.firstMatch(in: normalizedText, options: [], range: range),
                   let action = handler(match, normalizedText) {
                    return VoiceCommand(
                        category: category,
                        action: action,
                        originalText: text,
                        parameter: nil
                    )
                }
            }
        }

        // Check custom macros
        if let macroResult = customMacros[normalizedText] {
            return VoiceCommand(
                category: .custom,
                action: .insert(macroResult),
                originalText: text,
                parameter: macroResult
            )
        }

        return nil
    }

    /// Execute a voice command
    public func execute(
        command: VoiceCommand,
        sessionHistory: [VoiceRecognitionEngine.TranscriptionSegment],
        currentSegment: VoiceRecognitionEngine.TranscriptionSegment
    ) async -> VoiceRecognitionEngine.VoiceCommandResult {
        switch command.action {
        case .deleteAll:
            // Delete everything in current segment before the command
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: "",
                affectedRange: nil
            )

        case .deleteWords(let count):
            let result = deleteLastWords(count, from: sessionHistory)
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: result,
                affectedRange: nil
            )

        case .deleteSentence:
            let result = deleteLastSentence(from: sessionHistory)
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: result,
                affectedRange: nil
            )

        case .deleteLine:
            let result = deleteLastLine(from: sessionHistory)
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: result,
                affectedRange: nil
            )

        case .replaceWithFollowing:
            // Replace last word/phrase with what follows the command
            if let parameter = command.parameter, !parameter.isEmpty {
                let result = replaceLastPhrase(with: parameter, in: sessionHistory)
                return VoiceRecognitionEngine.VoiceCommandResult(
                    command: command,
                    executed: true,
                    resultText: result,
                    affectedRange: nil
                )
            }
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: false,
                resultText: nil,
                affectedRange: nil
            )

        case .replaceWord(let old, let new):
            let combinedText = sessionHistory.map { $0.finalText }.joined(separator: " ")
            let result = combinedText.replacingOccurrences(of: old, with: new, options: .caseInsensitive)
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: result,
                affectedRange: nil
            )

        case .insert(let text):
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: text,
                affectedRange: nil
            )

        case .moveCursor:
            // Cursor movement would need to be handled by the text inserter
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: nil,
                affectedRange: nil
            )

        case .format(let style):
            let lastText = sessionHistory.last?.finalText ?? ""
            let formatted = applyFormatting(lastText, style: style)
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: formatted,
                affectedRange: nil
            )

        case .stopListening, .pause, .resume:
            // Control commands handled by the engine
            return VoiceRecognitionEngine.VoiceCommandResult(
                command: command,
                executed: true,
                resultText: nil,
                affectedRange: nil
            )
        }
    }

    /// Add a custom macro
    public func addMacro(trigger: String, replacement: String) {
        customMacros[trigger.lowercased()] = replacement
    }

    /// Remove a custom macro
    public func removeMacro(trigger: String) {
        customMacros.removeValue(forKey: trigger.lowercased())
    }

    /// Get all custom macros
    public func getMacros() -> [String: String] {
        return customMacros
    }

    // MARK: - Helper Methods

    private func extractFollowingText(from text: String, after pattern: String) -> String? {
        let normalized = text.lowercased()
        guard let range = normalized.range(of: pattern) else { return nil }

        let following = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
        return following.isEmpty ? nil : following
    }

    private func deleteLastWords(_ count: Int, from history: [VoiceRecognitionEngine.TranscriptionSegment]) -> String {
        let combinedText = history.map { $0.finalText }.joined(separator: " ")
        var words = combinedText.split(separator: " ").map { String($0) }

        let deleteCount = min(count, words.count)
        words.removeLast(deleteCount)

        return words.joined(separator: " ")
    }

    private func deleteLastSentence(from history: [VoiceRecognitionEngine.TranscriptionSegment]) -> String {
        let combinedText = history.map { $0.finalText }.joined(separator: " ")

        // Find last sentence ending
        let sentenceEndingChars: Set<Character> = [".", "!", "?"]
        if let lastEndingIndex = combinedText.lastIndex(where: { sentenceEndingChars.contains($0) }) {
            // Find the start of that sentence
            let beforeEnding = combinedText[..<lastEndingIndex]
            if let previousEndingIndex = beforeEnding.lastIndex(where: { sentenceEndingChars.contains($0) }) {
                return String(combinedText[...previousEndingIndex])
            } else {
                // No previous sentence, delete everything
                return ""
            }
        }

        // No sentence ending found, delete last segment
        if history.count > 1 {
            return history.dropLast().map { $0.finalText }.joined(separator: " ")
        }
        return ""
    }

    private func deleteLastLine(from history: [VoiceRecognitionEngine.TranscriptionSegment]) -> String {
        let combinedText = history.map { $0.finalText }.joined(separator: " ")

        if let lastNewline = combinedText.lastIndex(of: "\n") {
            return String(combinedText[..<lastNewline])
        }

        // No newline, delete last segment
        if history.count > 1 {
            return history.dropLast().map { $0.finalText }.joined(separator: " ")
        }
        return ""
    }

    private func replaceLastPhrase(with replacement: String, in history: [VoiceRecognitionEngine.TranscriptionSegment]) -> String {
        let combinedText = history.map { $0.finalText }.joined(separator: " ")
        var words = combinedText.split(separator: " ").map { String($0) }

        // Remove last word and add replacement
        if !words.isEmpty {
            words.removeLast()
            words.append(replacement)
        } else {
            words.append(replacement)
        }

        return words.joined(separator: " ")
    }

    private func applyFormatting(_ text: String, style: FormatStyle) -> String {
        switch style {
        case .uppercase:
            return text.uppercased()
        case .lowercase:
            return text.lowercased()
        case .capitalize:
            return text.capitalized
        case .bold:
            return "**\(text)**"  // Markdown
        case .italic:
            return "*\(text)*"   // Markdown
        case .underline:
            return "_\(text)_"   // Markdown-ish
        }
    }

    private static func parseNumber(_ str: String) -> Int {
        let numberWords: [String: Int] = [
            "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
            "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10
        ]
        return numberWords[str] ?? (Int(str) ?? 1)
    }
}

// MARK: - Command Types

public struct VoiceCommand: Sendable {
    public let category: VoiceCommandProcessor.CommandCategory
    public let action: CommandAction
    public let originalText: String
    public let parameter: String?
}

public enum CommandAction: Sendable {
    case deleteAll
    case deleteWords(Int)
    case deleteSentence
    case deleteLine
    case replaceWithFollowing
    case replaceWord(String, with: String)
    case insert(String)
    case moveCursor(CursorDirection)
    case format(FormatStyle)
    case stopListening
    case pause
    case resume
}

public enum CursorDirection: Sendable {
    case back
    case forward
    case up
    case down
    case startOfLine
    case endOfLine
}

public enum FormatStyle: Sendable {
    case uppercase
    case lowercase
    case capitalize
    case bold
    case italic
    case underline
}
