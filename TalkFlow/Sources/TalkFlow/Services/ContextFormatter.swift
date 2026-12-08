import Foundation
import AppKit

/// Context-aware text formatting based on the active application
/// Adjusts formatting style based on where text will be inserted
actor ContextFormatter {
    static let shared = ContextFormatter()

    // MARK: - Formatting Rules by App Category

    /// Format text based on the target application context
    /// - Parameters:
    ///   - text: The text to format
    ///   - context: The application context
    /// - Returns: Formatted text appropriate for the target app
    func format(text: String, for context: AppContext) async -> String {
        guard !text.isEmpty else { return text }

        var result = text

        switch context.appCategory {
        case .terminal:
            result = formatForTerminal(result)

        case .email:
            result = formatForEmail(result)

        case .messaging:
            result = formatForMessaging(result)

        case .textEditor:
            result = formatForCodeEditor(result)

        case .notes:
            result = formatForNotes(result)

        case .spreadsheet:
            result = formatForSpreadsheet(result)

        case .browser:
            // Browser could be anything - use balanced formatting
            result = formatBalanced(result)

        case .wordProcessor, .presentation:
            // Full professional formatting
            result = formatForDocument(result)

        case .unknown:
            // Default: balanced formatting
            result = formatBalanced(result)
        }

        return result
    }

    // MARK: - Terminal Formatting

    /// Format for terminal/command line contexts
    /// - Lowercase preferred
    /// - No trailing punctuation
    /// - Preserve technical terms
    private func formatForTerminal(_ text: String) -> String {
        var result = text.lowercased()

        // Remove trailing punctuation (terminals don't need it)
        result = result.trimmingCharacters(in: CharacterSet(charactersIn: ".!?,;:"))

        // Convert common spoken commands to terminal-friendly versions
        let terminalReplacements: [(String, String)] = [
            ("change directory", "cd"),
            ("list files", "ls"),
            ("make directory", "mkdir"),
            ("remove", "rm"),
            ("copy", "cp"),
            ("move", "mv"),
            ("print working directory", "pwd"),
            ("clear screen", "clear"),
            ("pipe", "|"),
            ("redirect", ">"),
            ("and then", "&&"),
        ]

        for (spoken, terminal) in terminalReplacements {
            result = result.replacingOccurrences(of: spoken, with: terminal, options: .caseInsensitive)
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Email Formatting

    /// Format for email contexts
    /// - Complete sentences with proper punctuation
    /// - Professional tone
    /// - Proper capitalization
    private func formatForEmail(_ text: String) -> String {
        var result = text

        // Ensure proper sentence capitalization
        result = capitalizeSentences(result)

        // Ensure ending punctuation
        result = ensureEndingPunctuation(result)

        // Fix common email-specific issues
        let emailReplacements: [(String, String)] = [
            ("fyi", "For your information"),
            ("asap", "as soon as possible"),
            ("btw", "By the way"),
            ("pls", "please"),
            ("thx", "thank you"),
            ("ur", "your"),
            ("u", "you"),
        ]

        for (informal, formal) in emailReplacements {
            result = result.replacingOccurrences(
                of: "\\b\(informal)\\b",
                with: formal,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return result
    }

    // MARK: - Messaging Formatting

    /// Format for casual messaging (Slack, Discord, iMessage)
    /// - Casual tone
    /// - Contractions are fine
    /// - Brief formatting
    private func formatForMessaging(_ text: String) -> String {
        var result = text

        // Keep it casual - contractions are preferred
        let casualReplacements: [(String, String)] = [
            ("do not", "don't"),
            ("can not", "can't"),
            ("will not", "won't"),
            ("I am", "I'm"),
            ("you are", "you're"),
            ("they are", "they're"),
            ("we are", "we're"),
            ("it is", "it's"),
            ("that is", "that's"),
            ("what is", "what's"),
            ("there is", "there's"),
            ("here is", "here's"),
            ("let us", "let's"),
            ("I would", "I'd"),
            ("I will", "I'll"),
            ("you will", "you'll"),
            ("we will", "we'll"),
            ("they will", "they'll"),
        ]

        for (formal, casual) in casualReplacements {
            result = result.replacingOccurrences(
                of: "\\b\(formal)\\b",
                with: casual,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        // Ensure basic capitalization at start
        if let first = result.first, first.isLetter {
            result = first.uppercased() + String(result.dropFirst())
        }

        return result
    }

    // MARK: - Code Editor Formatting

    /// Format for code editors (VS Code, Xcode, etc.)
    /// - Preserve technical terms
    /// - Code-aware formatting
    /// - Preserve casing of identifiers
    private func formatForCodeEditor(_ text: String) -> String {
        var result = text

        // Convert common programming phrases
        let codeReplacements: [(String, String)] = [
            ("equals", "="),
            ("equal to", "=="),
            ("not equal", "!="),
            ("greater than", ">"),
            ("less than", "<"),
            ("greater than or equal", ">="),
            ("less than or equal", "<="),
            ("plus", "+"),
            ("minus", "-"),
            ("times", "*"),
            ("divided by", "/"),
            ("modulo", "%"),
            ("and", "&&"),
            ("or", "||"),
            ("not", "!"),
            ("arrow", "->"),
            ("fat arrow", "=>"),
            ("colon", ":"),
            ("semicolon", ";"),
            ("comma", ","),
            ("dot", "."),
            ("open paren", "("),
            ("close paren", ")"),
            ("open bracket", "["),
            ("close bracket", "]"),
            ("open brace", "{"),
            ("close brace", "}"),
        ]

        for (spoken, code) in codeReplacements {
            result = result.replacingOccurrences(
                of: "\\b\(spoken)\\b",
                with: code,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        // Don't add punctuation to code
        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Notes Formatting

    /// Format for notes apps (Notes, Notion, Obsidian)
    /// - Concise formatting
    /// - Bullet-friendly
    /// - Clear structure
    private func formatForNotes(_ text: String) -> String {
        var result = text

        // Basic sentence formatting
        result = capitalizeSentences(result)

        // Convert list indicators
        let listReplacements: [(String, String)] = [
            ("bullet point", "•"),
            ("bullet", "•"),
            ("dash", "-"),
            ("number one", "1."),
            ("number two", "2."),
            ("number three", "3."),
            ("first", "1."),
            ("second", "2."),
            ("third", "3."),
            ("checkbox", "☐"),
            ("checkmark", "☑"),
        ]

        for (spoken, symbol) in listReplacements {
            result = result.replacingOccurrences(
                of: "^\\s*\(spoken)\\s*",
                with: "\(symbol) ",
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return result
    }

    // MARK: - Spreadsheet Formatting

    /// Format for spreadsheets (Numbers, Excel)
    /// - Numeric focus
    /// - Cell-friendly content
    private func formatForSpreadsheet(_ text: String) -> String {
        var result = text

        // Convert number words to digits
        let numberWords: [(String, String)] = [
            ("zero", "0"),
            ("one", "1"),
            ("two", "2"),
            ("three", "3"),
            ("four", "4"),
            ("five", "5"),
            ("six", "6"),
            ("seven", "7"),
            ("eight", "8"),
            ("nine", "9"),
            ("ten", "10"),
        ]

        for (word, digit) in numberWords {
            result = result.replacingOccurrences(
                of: "\\b\(word)\\b",
                with: digit,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        // Convert common spreadsheet commands
        let spreadsheetReplacements: [(String, String)] = [
            ("equals", "="),
            ("sum", "SUM"),
            ("average", "AVERAGE"),
            ("count", "COUNT"),
            ("if", "IF"),
            ("percent", "%"),
            ("dollar", "$"),
            ("plus", "+"),
            ("minus", "-"),
            ("times", "*"),
            ("divided by", "/"),
        ]

        for (spoken, formula) in spreadsheetReplacements {
            result = result.replacingOccurrences(
                of: "\\b\(spoken)\\b",
                with: formula,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Document Formatting

    /// Format for word processors and presentations
    /// - Full professional formatting
    /// - Complete sentences
    /// - Proper punctuation
    private func formatForDocument(_ text: String) -> String {
        var result = text

        result = capitalizeSentences(result)
        result = ensureEndingPunctuation(result)

        // Expand abbreviations for documents
        let docReplacements: [(String, String)] = [
            ("etc", "etc."),
            ("eg", "e.g."),
            ("ie", "i.e."),
            ("vs", "versus"),
        ]

        for (abbrev, expanded) in docReplacements {
            result = result.replacingOccurrences(
                of: "\\b\(abbrev)\\b",
                with: expanded,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return result
    }

    // MARK: - Balanced Formatting

    /// Default balanced formatting for unknown contexts
    private func formatBalanced(_ text: String) -> String {
        var result = text

        result = capitalizeSentences(result)
        result = ensureEndingPunctuation(result)

        return result
    }

    // MARK: - Helper Methods

    /// Capitalize the first letter of each sentence
    private func capitalizeSentences(_ text: String) -> String {
        var result = ""
        var capitalizeNext = true

        for char in text {
            if capitalizeNext && char.isLetter {
                result.append(char.uppercased())
                capitalizeNext = false
            } else {
                result.append(char)
                if char == "." || char == "!" || char == "?" {
                    capitalizeNext = true
                }
            }
        }

        return result
    }

    /// Ensure text ends with appropriate punctuation
    private func ensureEndingPunctuation(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespaces)
        guard !trimmed.isEmpty else { return text }

        if !trimmed.hasSuffix(".") && !trimmed.hasSuffix("!") && !trimmed.hasSuffix("?") && !trimmed.hasSuffix(":") {
            return trimmed + "."
        }

        return trimmed
    }
}
