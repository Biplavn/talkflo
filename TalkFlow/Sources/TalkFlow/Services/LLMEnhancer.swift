import Foundation
import AppKit

/// LLM-powered real-time text enhancement for transcription
/// Provides course correction, filler removal, and intelligent text improvement
actor LLMEnhancer {
    static let shared = LLMEnhancer()

    // MARK: - Enhancement Levels

    enum EnhancementLevel: String, Codable, Sendable {
        case minimal     // Only course correction
        case balanced    // Course correction + filler removal
        case aggressive  // Full LLM enhancement
    }

    // MARK: - Correction Actions (Static for nonisolated access)

    private enum CorrectionAction: Sendable {
        case deleteLast(words: Int)  // 0 = entire previous segment
        case replaceWithFollowing
    }

    // MARK: - Static Course Correction Patterns (for nonisolated access)

    /// Patterns that indicate the user wants to delete/replace previous content
    private static let deletionPatterns: [(pattern: String, action: CorrectionAction)] = [
        // Delete last phrase patterns
        ("scratch that", .deleteLast(words: 0)),  // Delete entire previous phrase
        ("delete that", .deleteLast(words: 0)),
        ("erase that", .deleteLast(words: 0)),
        ("no wait", .deleteLast(words: 0)),
        ("never mind", .deleteLast(words: 0)),
        ("forget that", .deleteLast(words: 0)),

        // Explicit replacement patterns
        ("actually", .replaceWithFollowing),
        ("i mean", .replaceWithFollowing),
        ("sorry", .replaceWithFollowing),
        ("correction", .replaceWithFollowing),
    ]

    /// Regex patterns for more complex corrections
    private static let regexPatterns: [(regex: NSRegularExpression, handler: @Sendable (String, NSTextCheckingResult) -> String?)] = {
        var patterns: [(NSRegularExpression, @Sendable (String, NSTextCheckingResult) -> String?)] = []

        // "not X but Y" pattern - replaces X with Y
        if let regex = try? NSRegularExpression(pattern: "\\bnot\\s+(\\w+)\\s+but\\s+(\\w+)\\b", options: .caseInsensitive) {
            patterns.append((regex, { text, match in
                guard match.numberOfRanges >= 3 else { return nil }
                guard let wrongRange = Range(match.range(at: 1), in: text),
                      let correctRange = Range(match.range(at: 2), in: text),
                      let fullRange = Range(match.range, in: text) else { return nil }
                let correct = String(text[correctRange])
                return text.replacingCharacters(in: fullRange, with: correct)
            }))
        }

        // "at X actually Y" pattern - for time/number corrections
        if let regex = try? NSRegularExpression(pattern: "\\bat\\s+(\\d+)\\s*(?:o'?clock)?\\s*(?:actually|no|wait)\\s+(\\d+)\\b", options: .caseInsensitive) {
            patterns.append((regex, { text, match in
                guard match.numberOfRanges >= 3 else { return nil }
                guard let correctRange = Range(match.range(at: 2), in: text),
                      let fullRange = Range(match.range, in: text) else { return nil }
                let correct = String(text[correctRange])
                return text.replacingCharacters(in: fullRange, with: "at \(correct)")
            }))
        }

        return patterns
    }()

    /// Filler words to remove
    private static let fillerWords: Set<String> = [
        "um", "uh", "uhm", "er", "ah", "like", "you know", "basically",
        "literally", "actually", "so", "well", "right", "okay so",
        "i mean", "kind of", "sort of", "you see"
    ]

    /// Common phonetic/homophone corrections for Whisper mishearings
    private static let phoneticCorrections: [(wrong: String, correct: String)] = [
        // Common homophones
        ("sims to be", "seems to be"),
        ("sims two be", "seems to be"),
        ("seems two be", "seems to be"),
        ("seams to be", "seems to be"),
        ("their going", "they're going"),
        ("there going", "they're going"),
        ("your going", "you're going"),
        ("its a", "it's a"),
        ("wont be", "won't be"),
        ("cant be", "can't be"),
        ("dont know", "don't know"),
        ("im going", "I'm going"),
        ("i m going", "I'm going"),
        ("were going", "we're going"),
        ("hes going", "he's going"),
        ("shes going", "she's going"),
        ("thats right", "that's right"),
        ("whats up", "what's up"),
        ("lets go", "let's go"),
        ("lets have", "let's have"),
        ("lets see", "let's see"),
        ("lets try", "let's try"),
        ("shouldnt", "shouldn't"),
        ("couldnt", "couldn't"),
        ("wouldnt", "wouldn't"),
        // Number homophones
        ("two the", "to the"),
        ("too the", "to the"),
        ("for the", "for the"),
        ("won the", "one the"),
        // Common mishearings
        ("gonna", "going to"),
        ("wanna", "want to"),
        ("gotta", "got to"),
        ("kinda", "kind of"),
        ("sorta", "sort of"),
        ("coulda", "could have"),
        ("shoulda", "should have"),
        ("woulda", "would have"),
        ("musta", "must have"),
        ("oughta", "ought to"),
        // Single word mishearings - common Whisper errors
        ("luk", "look"),
        ("luks", "looks"),
        ("luking", "looking"),
        ("lok", "look"),
        ("loks", "looks"),
        ("loking", "looking"),
        ("gud", "good"),
        ("cuz", "because"),
        ("bcuz", "because"),
        ("tho", "though"),
        ("thru", "through"),
        ("ur", "your"),
        ("u", "you"),
        ("r", "are"),
        ("b", "be"),
        ("n", "and"),
        ("wat", "what"),
        ("wen", "when"),
        ("wer", "where"),
        ("hav", "have"),
        ("havnt", "haven't"),
        ("hasnt", "hasn't"),
        ("didnt", "didn't"),
        ("doesnt", "doesn't"),
        ("isnt", "isn't"),
        ("wasnt", "wasn't"),
        ("werent", "weren't"),
        ("arent", "aren't"),
        // More Whisper-specific mishearings
        ("werk", "work"),
        ("werks", "works"),
        ("werking", "working"),
        ("rite", "right"),
        ("wright", "right"),
        ("nite", "night"),
        ("lite", "light"),
        ("mite", "might"),
        ("wich", "which"),
        ("witch", "which"),
        ("wile", "while"),
        ("ther", "there"),
        ("theyre", "they're"),
        ("youre", "you're"),
        ("were ", "we're "),
        ("hes ", "he's "),
        ("shes ", "she's "),
        ("whos", "who's"),
        ("howz", "how's"),
        ("itz", "it's"),
        ("dats", "that's"),
        ("dis", "this"),
        ("da", "the"),
        ("fo", "for"),
        ("wit", "with"),
        ("widout", "without"),
        ("evry", "every"),
        ("evrything", "everything"),
        ("sumthing", "something"),
        ("nuthing", "nothing"),
        ("anythin", "anything"),
        // Number/word confusions - very common
        ("two i four", "to have"),
        ("two i for", "to have"),
        ("two eye four", "to have"),
        ("too i four", "to have"),
        ("two have", "to have"),
        ("too have", "to have"),
        ("two be", "to be"),
        ("too be", "to be"),
        ("two a", "to a"),
        ("too a", "to a"),
        // Headline/headband confusion
        ("headband", "headline"),
        ("hedline", "headline"),
        ("hadline", "headline"),
        // Needs mishearings
        ("nids", "needs"),
        ("neads", "needs"),
        ("knees to be", "needs to be"),
        ("knees to have", "needs to have"),
        // Context mishearings
        ("contexed", "context"),
        ("contex", "context"),
        // More common Whisper errors
        ("sed", "said"),
        ("sayed", "said"),
        ("goe", "go"),
        ("gos", "goes"),
        ("dose", "does"),
        ("dosent", "doesn't"),
    ]

    // MARK: - Public API

    /// Settings cache to avoid repeated MainActor calls
    private struct EnhancementSettings: Sendable {
        let level: EnhancementLevel
        let courseCorrectionEnabled: Bool
        let contextFormattingEnabled: Bool
    }

    /// Get all settings in one MainActor call for efficiency
    private func getSettings() async -> EnhancementSettings {
        return await MainActor.run {
            let settings = AppState.shared.settings
            return EnhancementSettings(
                level: EnhancementLevel(rawValue: settings.enhancementLevel) ?? .balanced,
                courseCorrectionEnabled: settings.courseCorrectionEnabled,
                contextFormattingEnabled: settings.contextAwareFormatting
            )
        }
    }

    /// Main enhancement entry point
    /// - Parameters:
    ///   - text: The transcribed text to enhance
    ///   - isFinal: Whether this is a final transcription (vs partial)
    ///   - appContext: The current app context for formatting
    /// - Returns: Enhanced text
    func enhance(text: String, isFinal: Bool, appContext: AppContext?) async -> String {
        guard !text.isEmpty else { return text }

        // Get all settings in one call for efficiency
        let settings = await getSettings()

        var result = text

        // Step 1: Course correction (fast, <5ms - pure regex)
        if settings.courseCorrectionEnabled {
            result = applyCourseCorrection(result)
        }

        // For partial transcriptions, return immediately after course correction
        if !isFinal {
            return result
        }

        // Step 2: Phonetic corrections (fast, <5ms - string replacement)
        result = applyPhoneticCorrections(result)

        // Step 3: Filler removal (fast, <5ms - pure regex)
        if settings.level != .minimal {
            result = removeFillers(result)
        }

        // Step 4: Smart punctuation (fast, <10ms - local rules)
        // Apply for balanced and aggressive modes
        if settings.level != .minimal {
            result = await applySmartPunctuation(result)
        }

        // Step 5: Context-aware formatting (fast, <10ms - local rules)
        if settings.contextFormattingEnabled, let context = appContext {
            result = await ContextFormatter.shared.format(text: result, for: context)
        }

        // Step 6: Full LLM enhancement (only for aggressive mode - may be slow)
        if settings.level == .aggressive {
            result = await fullEnhance(result, context: appContext)
        }

        return result
    }

    // MARK: - Smart Punctuation

    /// Apply intelligent punctuation to transcribed text using SmartTextEnhancer
    private func applySmartPunctuation(_ text: String) async -> String {
        return await SmartTextEnhancer.shared.enhance(text)
    }

    /// Instant course correction - pure synchronous regex, no async
    /// Call this for real-time display updates
    nonisolated func instantCourseCorrection(_ text: String) -> String {
        guard !text.isEmpty else { return text }
        return applyCourseCorrection(text)
    }

    /// Quick enhancement for partial transcriptions (<10ms target)
    /// Only applies local rules, no async calls except settings check
    func quickEnhance(_ text: String) async -> String {
        guard !text.isEmpty else { return text }

        let courseCorrectionEnabled = await MainActor.run {
            AppState.shared.settings.courseCorrectionEnabled
        }

        if courseCorrectionEnabled {
            return applyCourseCorrection(text)
        }

        return text
    }

    /// Full LLM-powered enhancement for final transcriptions
    /// - Parameters:
    ///   - text: The text to enhance
    ///   - context: Optional app context for formatting guidance
    /// - Returns: Enhanced text
    func fullEnhance(_ text: String, context: AppContext?) async -> String {
        guard !text.isEmpty else { return text }

        // Build enhancement prompt based on context
        var instruction = "Improve this dictated text. Fix any grammar issues, remove filler words, and make it sound natural while preserving the original meaning."

        if let context = context {
            switch context.appCategory {
            case .terminal:
                instruction += " This will be used in a terminal/command line, so keep it lowercase and technical."
            case .email:
                instruction += " This is for an email, so maintain a professional tone with proper punctuation."
            case .messaging:
                instruction += " This is for casual messaging, so keep it conversational and brief."
            case .textEditor:
                instruction += " This is for a code editor, so preserve any technical terms or code references."
            default:
                break
            }
        }

        // Use LLMService for enhancement
        if let enhanced = await LLMService.shared.process(text: text, instruction: instruction) {
            return enhanced
        }

        return text
    }

    // MARK: - Course Correction

    /// Apply course correction patterns to detect and handle user corrections
    /// This is nonisolated because it uses only static data
    private nonisolated func applyCourseCorrection(_ text: String) -> String {
        let originalText = text

        // Check for deletion patterns (case-insensitive search on original text)
        for (pattern, action) in Self.deletionPatterns {
            if let range = originalText.range(of: pattern, options: .caseInsensitive) {
                switch action {
                case .deleteLast:
                    let afterCorrection = String(originalText[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                    if afterCorrection.isEmpty {
                        return ""
                    } else {
                        return afterCorrection
                    }

                case .replaceWithFollowing:
                    // "I want pizza actually sushi" -> "I want sushi"
                    let beforeCorrection = String(originalText[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
                    let afterCorrection = String(originalText[range.upperBound...]).trimmingCharacters(in: .whitespaces)

                    if !afterCorrection.isEmpty {
                        let words = beforeCorrection.split(separator: " ")
                        if words.count > 1 {
                            let prefix = words.dropLast().joined(separator: " ")
                            return "\(prefix) \(afterCorrection)"
                        } else {
                            return afterCorrection
                        }
                    }
                }
            }
        }

        // Apply regex patterns (use original text with case-insensitive matching)
        for (regex, handler) in Self.regexPatterns {
            let range = NSRange(originalText.startIndex..., in: originalText)
            if let match = regex.firstMatch(in: originalText, options: [], range: range) {
                if let corrected = handler(originalText, match) {
                    return corrected
                }
            }
        }

        return originalText
    }

    /// Preserve original casing while applying corrections (static for nonisolated access)
    private static func preserveCase(from original: String, applying corrected: String) -> String {
        // Simple approach: if original started with uppercase, capitalize result
        if let firstChar = original.first, firstChar.isUppercase {
            return corrected.prefix(1).uppercased() + corrected.dropFirst()
        }
        return corrected
    }

    // MARK: - Phonetic Corrections

    /// Apply common phonetic/homophone corrections with word boundary awareness
    private nonisolated func applyPhoneticCorrections(_ text: String) -> String {
        var result = text

        for (wrong, correct) in Self.phoneticCorrections {
            // Use word boundary regex for accurate replacement
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: wrong))\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(result.startIndex..., in: result)

                // Find all matches and replace while preserving case
                let matches = regex.matches(in: result, options: [], range: range)

                // Replace from end to start to preserve indices
                for match in matches.reversed() {
                    if let matchRange = Range(match.range, in: result) {
                        let original = String(result[matchRange])
                        let replacement = Self.preserveCaseForWord(original: original, replacement: correct)
                        result.replaceSubrange(matchRange, with: replacement)
                    }
                }
            }
        }

        return result
    }

    /// Preserve case when replacing a word
    private static func preserveCaseForWord(original: String, replacement: String) -> String {
        guard !original.isEmpty else { return replacement }

        // Check if all uppercase
        if original == original.uppercased() {
            return replacement.uppercased()
        }

        // Check if first letter is uppercase (Title Case)
        if let first = original.first, first.isUppercase {
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        }

        // Otherwise return as-is (lowercase)
        return replacement
    }

    // MARK: - Filler Removal

    /// Remove filler words from text
    private func removeFillers(_ text: String) -> String {
        var result = text

        // Remove filler words (case insensitive, word boundaries)
        for filler in Self.fillerWords {
            // Use word boundary regex for accurate replacement
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: filler))\\b,?\\s*"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    options: [],
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: ""
                )
            }
        }

        // Clean up extra spaces
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Settings Helpers

    private func getEnhancementLevel() async -> EnhancementLevel {
        let levelString = await MainActor.run { AppState.shared.settings.enhancementLevel }
        return EnhancementLevel(rawValue: levelString) ?? .balanced
    }

    private func isCourseCorrectionEnabled() async -> Bool {
        return await MainActor.run { AppState.shared.settings.courseCorrectionEnabled }
    }

    private func isContextFormattingEnabled() async -> Bool {
        return await MainActor.run { AppState.shared.settings.contextAwareFormatting }
    }
}
