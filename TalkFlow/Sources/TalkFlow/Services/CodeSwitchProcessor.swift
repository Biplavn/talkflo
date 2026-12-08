import Foundation
import NaturalLanguage

/// Processes code-switched (mixed-language) speech output from Whisper.
///
/// When users speak in mixed languages (e.g. Hinglish: "I was thinking aaj waha ja sakte h"),
/// Whisper outputs a mix of scripts (English + Devanagari). This processor:
///   1. Segments text by Unicode script (Latin vs Devanagari vs CJK etc.)
///   2. Romanizes non-Latin segments using CFStringTransform (built-in, zero dependencies)
///   3. Smart-merges everything into natural mixed-language Roman text
///   4. Applies language-specific corrections (Hinglish mishearings etc.)
///
/// This is the most novel feature — no commercial desktop app does code-switching.
public actor CodeSwitchProcessor {

    public static let shared = CodeSwitchProcessor()

    // Romanization cache for performance
    private var romanizationCache: [String: String] = [:]
    private let maxCacheSize = 2000

    private init() {
        NSLog("CodeSwitchProcessor: Initialized")
    }

    // MARK: - Main Processing

    /// Process code-switched text from Whisper into natural mixed-language Roman output.
    public func process(
        _ text: String,
        primaryLanguage: String,
        secondaryLanguage: String
    ) async -> String {
        guard !text.isEmpty else { return text }

        let startTime = Date()

        // Step 1: Segment text into script-homogeneous runs
        let segments = segmentByScript(text)

        // Step 2: Romanize non-Latin segments
        var processedParts: [String] = []
        for segment in segments {
            if segment.needsRomanization {
                let romanized = romanize(segment.text, fromScript: segment.script)
                processedParts.append(romanized)
            } else {
                processedParts.append(segment.text)
            }
        }

        // Step 3: Smart merge with proper spacing
        var merged = smartMerge(processedParts)

        // Step 4: Apply code-switch-specific corrections
        if secondaryLanguage == "hi" {
            merged = applyHinglishCorrections(merged)
            merged = formatHinglishChat(merged)
        } else if secondaryLanguage == "es" {
            merged = applySpanglishCorrections(merged)
        }

        // Step 5: Clean up
        merged = cleanupText(merged)

        let ms = Date().timeIntervalSince(startTime) * 1000
        NSLog("CodeSwitchProcessor: Processed in %.1fms", ms)

        return merged
    }

    // MARK: - Script Segmentation

    private struct TextSegment {
        let text: String
        let script: Script
        let needsRomanization: Bool
    }

    private enum Script: String {
        case latin = "Latin"
        case devanagari = "Devanagari"
        case cjk = "CJK"
        case japanese = "Japanese"
        case korean = "Korean"
        case arabic = "Arabic"
        case cyrillic = "Cyrillic"
        case other = "Other"
    }

    /// Segment text into consecutive runs of the same script
    private func segmentByScript(_ text: String) -> [TextSegment] {
        var segments: [TextSegment] = []
        var currentChars: [Character] = []
        var currentScript: Script = .latin

        for char in text {
            let charScript = detectCharScript(char)

            // Whitespace and punctuation inherit the current script
            if char.isWhitespace || char.isPunctuation {
                currentChars.append(char)
                continue
            }

            if charScript != currentScript && !currentChars.isEmpty {
                // Script changed — flush current run
                let runText = String(currentChars)
                let trimmed = runText.trimmingCharacters(in: .whitespaces)
                if !trimmed.isEmpty {
                    segments.append(TextSegment(
                        text: runText,
                        script: currentScript,
                        needsRomanization: currentScript != .latin
                    ))
                }
                currentChars = []
            }

            currentChars.append(char)
            currentScript = charScript
        }

        // Flush remaining
        if !currentChars.isEmpty {
            let runText = String(currentChars)
            let trimmed = runText.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                segments.append(TextSegment(
                    text: runText,
                    script: currentScript,
                    needsRomanization: currentScript != .latin
                ))
            }
        }

        return segments
    }

    /// Detect the Unicode script of a single character
    private func detectCharScript(_ char: Character) -> Script {
        guard let scalar = char.unicodeScalars.first else { return .latin }
        let value = scalar.value

        // Devanagari: U+0900–U+097F, U+A8E0–U+A8FF (Extended)
        if (0x0900...0x097F).contains(value) || (0xA8E0...0xA8FF).contains(value) {
            return .devanagari
        }
        // CJK Unified Ideographs
        if (0x4E00...0x9FFF).contains(value) || (0x3400...0x4DBF).contains(value) {
            return .cjk
        }
        // Japanese Hiragana + Katakana
        if (0x3040...0x309F).contains(value) || (0x30A0...0x30FF).contains(value) {
            return .japanese
        }
        // Korean Hangul
        if (0xAC00...0xD7AF).contains(value) || (0x1100...0x11FF).contains(value) {
            return .korean
        }
        // Arabic
        if (0x0600...0x06FF).contains(value) || (0x0750...0x077F).contains(value) {
            return .arabic
        }
        // Cyrillic
        if (0x0400...0x04FF).contains(value) || (0x0500...0x052F).contains(value) {
            return .cyrillic
        }

        return .latin
    }

    // MARK: - Romanization

    /// Romanize non-Latin text using macOS built-in CFStringTransform
    private func romanize(_ text: String, fromScript: Script) -> String {
        // Check cache
        if let cached = romanizationCache[text] {
            return cached
        }

        let mutableText = NSMutableString(string: text)

        switch fromScript {
        case .devanagari:
            // Devanagari → Latin (IAST-like romanization)
            CFStringTransform(mutableText, nil, kCFStringTransformToLatin, false)
            // Strip diacritics for casual Hinglish output
            CFStringTransform(mutableText, nil, kCFStringTransformStripDiacritics, false)

        case .cjk:
            // Chinese → Pinyin
            CFStringTransform(mutableText, nil, kCFStringTransformMandarinLatin, false)
            CFStringTransform(mutableText, nil, kCFStringTransformStripDiacritics, false)

        case .japanese:
            // Japanese → Romaji (reverse Latin-Hiragana transform)
            CFStringTransform(mutableText, nil, kCFStringTransformLatinHiragana, true)

        case .korean:
            // Korean → Romanized
            CFStringTransform(mutableText, nil, kCFStringTransformToLatin, false)
            CFStringTransform(mutableText, nil, kCFStringTransformStripDiacritics, false)

        case .arabic:
            CFStringTransform(mutableText, nil, kCFStringTransformToLatin, false)
            CFStringTransform(mutableText, nil, kCFStringTransformStripDiacritics, false)

        case .cyrillic:
            CFStringTransform(mutableText, nil, kCFStringTransformToLatin, false)

        default:
            break
        }

        let result = mutableText as String

        // Cache result
        if romanizationCache.count < maxCacheSize {
            romanizationCache[text] = result
        }

        return result
    }

    // MARK: - Smart Merging

    /// Merge processed segments with natural spacing
    private func smartMerge(_ parts: [String]) -> String {
        return parts
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
            .joined(separator: " ")
    }

    // MARK: - Language-Specific Corrections

    /// Apply Hinglish-specific corrections to romanized output
    private func applyHinglishCorrections(_ text: String) -> String {
        var result = text

        // Common CFStringTransform romanization artifacts for Hindi
        // CFStringTransform produces IAST-style output which needs casual Hinglish normalization
        let hinglishNormalizations: [(String, String)] = [
            // Long vowel simplification for casual Hinglish
            ("karana", "karna"), ("karanaa", "karna"),
            ("karata", "karta"), ("karataa", "karta"),
            ("khaana", "khana"), ("khaanaa", "khana"),
            ("jaana", "jana"), ("jaanaa", "jana"),
            ("aana", "aana"),

            // Common Hindi words that CFStringTransform over-romanizes
            ("accha", "accha"),  // Already correct
            ("namaste", "namaste"),
            ("shukriya", "shukriya"),
            ("bahut", "bahut"),

            // Devanagari punctuation artifacts
            ("।", "."),
            ("॥", "."),
        ]

        for (from, to) in hinglishNormalizations {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: from))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: to)
            }
        }

        return result
    }

    /// Preserve mixed-language wording while making chat-style Hinglish readable.
    /// This avoids translation and keeps Hindi words in Roman script.
    private func formatHinglishChat(_ text: String) -> String {
        var result = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !result.isEmpty else { return result }

        result = splitOpeningChatAcknowledgement(result)
        result = ensureTerminalPunctuation(result)
        result = capitalizeSentenceStarts(result)

        return result
    }

    private func splitOpeningChatAcknowledgement(_ text: String) -> String {
        if let alreadySplit = try? NSRegularExpression(
            pattern: "(?i)^\\s*(sure|ok|okay|haan|han|nahi|nahin|yes|no)\\s+(?:man|bro|yaar|dude)[.!?]",
            options: []
        ), alreadySplit.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) != nil {
            return text
        }

        guard let regex = try? NSRegularExpression(
            pattern: "(?i)^\\s*(sure|ok|okay|haan|han|nahi|nahin|yes|no)(\\s+(?:man|bro|yaar|dude))?\\s+(.{4,})$",
            options: []
        ) else { return text }

        let range = NSRange(text.startIndex..., in: text)
        guard let match = regex.firstMatch(in: text, range: range),
              let ackRange = Range(match.range(at: 1), in: text),
              let restRange = Range(match.range(at: 3), in: text)
        else { return text }

        let ack = String(text[ackRange])
        let address = match.range(at: 2).location != NSNotFound
            ? String(text[Range(match.range(at: 2), in: text)!])
            : ""
        let rest = String(text[restRange]).trimmingCharacters(in: .whitespaces)

        return "\(ack)\(address). \(rest)"
    }

    private func ensureTerminalPunctuation(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let last = trimmed.last else { return trimmed }
        return last.isPunctuation ? trimmed : "\(trimmed)."
    }

    private func capitalizeSentenceStarts(_ text: String) -> String {
        var result = ""
        var shouldCapitalize = true

        for character in text {
            if shouldCapitalize && character.isLetter {
                result.append(contentsOf: character.uppercased())
                shouldCapitalize = false
                continue
            }

            result.append(character)

            if character == "." || character == "!" || character == "?" {
                shouldCapitalize = true
            } else if !character.isWhitespace {
                shouldCapitalize = false
            }
        }

        return result
    }

    /// Apply Spanglish-specific corrections
    private func applySpanglishCorrections(_ text: String) -> String {
        // Spanglish is mostly Latin script so minimal corrections needed
        // Just handle common accent-stripped words
        var result = text

        let corrections: [(String, String)] = [
            ("manana", "ma\u{00F1}ana"),     // Restore ñ
            ("espanol", "espa\u{00F1}ol"),
            ("senor", "se\u{00F1}or"),
        ]

        for (from, to) in corrections {
            result = result.replacingOccurrences(of: from, with: to, options: .caseInsensitive)
        }

        return result
    }

    // MARK: - Text Cleanup

    private func cleanupText(_ text: String) -> String {
        var result = text

        // Remove double spaces
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }

        // Remove spaces before punctuation
        result = result.replacingOccurrences(of: " .", with: ".")
        result = result.replacingOccurrences(of: " ,", with: ",")
        result = result.replacingOccurrences(of: " ?", with: "?")
        result = result.replacingOccurrences(of: " !", with: "!")

        return result.trimmingCharacters(in: .whitespaces)
    }

    /// Clear the romanization cache
    public func clearCache() {
        romanizationCache.removeAll()
    }
}
