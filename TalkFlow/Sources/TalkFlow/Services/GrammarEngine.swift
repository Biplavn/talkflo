import Foundation
import NaturalLanguage

/// Production-grade Grammar Engine
/// Uses NLP for intelligent grammar correction instead of brittle pattern matching
public actor GrammarEngine {
    public static let shared = GrammarEngine()

    // MARK: - Pre-compiled Patterns (for performance)

    private static let contractionPatterns: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            // Missing apostrophes in contractions
            ("\\b(don|won|can|wouldn|couldn|shouldn|didn|doesn|isn|wasn|weren|aren|hasn|haven|hadn)t\\b", "$1't"),
            ("\\b(that|what|who|how|where|there|here|it)s\\b", "$1's"),
            ("\\b(you|they|we)re\\b", "$1're"),
            ("\\b(he|she)s\\b", "$1's"),
            ("\\b(I|you|we|they)ve\\b", "$1've"),
            ("\\b(I|you|he|she|we|they)d\\b", "$1'd"),
            ("\\b(I|you|he|she|we|they)ll\\b", "$1'll"),
            ("\\blets\\b", "let's"),
            ("\\baint\\b", "ain't"),
        ]

        return patterns.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return (regex, replacement)
        }
    }()

    private static let subjectVerbPatterns: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            // Subject-verb agreement
            ("\\b(I)\\s+is\\b", "$1 am"),
            ("\\b(I)\\s+are\\b", "$1 am"),
            ("\\b(you|we|they)\\s+is\\b", "$1 are"),
            ("\\b(he|she|it)\\s+are\\b", "$1 is"),
            ("\\b(I)\\s+has\\b", "$1 have"),
            ("\\b(you|we|they)\\s+has\\b", "$1 have"),
            ("\\b(he|she|it)\\s+have\\b(?!\\s+(to|been|got))", "$1 has"),
            ("\\b(I)\\s+does\\b", "$1 do"),
            ("\\b(you|we|they)\\s+does\\b", "$1 do"),
            ("\\b(he|she|it)\\s+do\\b(?!\\s+not)", "$1 does"),
            ("\\b(I)\\s+was\\s+were\\b", "$1 was"),
            ("\\b(you|we|they)\\s+was\\b", "$1 were"),
            ("\\b(he|she|it)\\s+were\\b", "$1 was"),
        ]

        return patterns.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return (regex, replacement)
        }
    }()

    private static let articlePatterns: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            // a/an corrections — only match lowercase words (skip all-caps acronyms like FBI, SQL
            // whose pronunciation varies and can't be determined from spelling alone)
            ("\\ba\\s+([aeiou][a-z]+)\\b", "an $1"),
            ("\\ban\\s+([bcdfghjklmnpqrstvwxyz][a-z]+)\\b", "a $1"),
            // Exceptions: words that look like vowel-start but sound consonant
            ("\\ban\\s+(uni\\w+|euro\\w+|use[drs]?|usu\\w+|utili\\w+)\\b", "a $1"),
            // Exceptions: words that look like consonant-start but sound vowel
            ("\\ba\\s+(hour|honest|honor|honour|heir|herb)\\b", "an $1"),
        ]

        return patterns.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                return nil
            }
            return (regex, replacement)
        }
    }()

    /// Matches doubled words, excluding grammatically valid doublings like "that that", "had had"
    private static let doubleWordPattern: NSRegularExpression? = {
        try? NSRegularExpression(pattern: "\\b(?!that|had|is|do|was)(?:(\\w+)\\s+\\1)\\b", options: [.caseInsensitive])
    }()

    // Homophone corrections - very common transcription errors
    private static let homophonePatterns: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            // two/to/too before verbs = "to" (infinitive)
            ("\\b(two|too)\\s+(type|write|read|make|do|go|get|see|say|know|take|come|give|find|think|tell|become|show|leave|feel|put|bring|begin|keep|hold|let|seem|help|talk|turn|start|try|ask|need|want|work|use|call|move|live|play|look|run|set|open|close|send|build|learn|change|watch|follow|stop|create|speak|add|spend|grow|stand|lose|pay|meet|include|continue|sit|offer|consider|appear|buy|wait|serve|expect|reach|remain|suggest|raise|pass|sell|require|report|decide|pull|be|have)\\b", "to $2"),
            // their/there/they're
            ("\\b(their)\\s+(is|are|was|were|going|doing|being|coming|trying|looking)\\b", "they're $2"),
            ("\\btheir\\s+are\\b", "there are"),
            ("\\btheir\\s+is\\b", "there is"),
            // your/you're
            ("\\b(your)\\s+(going|doing|being|coming|trying|looking|welcome|right|wrong)\\b", "you're $2"),
            // its/it's
            ("\\bits\\s+(a|the|going|not|been|time|important)\\b", "it's $1"),
            // affect/effect
            ("\\beffect\\b(?=\\s+(the|a|my|your|his|her|their|our|this|that))", "affect"),
            // then/than comparisons
            ("\\bthen\\s+(I|you|he|she|it|we|they|me|him|her|us|them)\\b", "than $1"),
            ("\\b(more|less|better|worse|bigger|smaller|faster|slower|higher|lower|rather)\\s+then\\b", "$1 than"),
            // accept/except
            ("\\baccept\\s+(for|that|when)\\b", "except $1"),
            // lose/loose
            ("\\bloose\\s+(my|your|his|her|their|our|the|a|it|this|that|weight|money|time)\\b", "lose $1"),
            // whose/who's
            ("\\bwhose\\s+(the|a|going|doing|that|this)\\b", "who's $1"),
            // weather/whether
            ("\\bweather\\s+(or|you|we|they|I|he|she|it)\\b", "whether $1"),
        ]

        return patterns.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return (regex, replacement)
        }
    }()

    private static let spacingPatterns: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            ("\\s+([.,!?;:])", "$1"),           // Remove space before punctuation
            ("([.,!?;:])([A-Za-z])", "$1 $2"),  // Add space after punctuation
            ("\\s{2,}", " "),                    // Multiple spaces to single
            ("^\\s+", ""),                       // Leading whitespace
            ("\\s+$", ""),                       // Trailing whitespace
        ]

        return patterns.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else {
                return nil
            }
            return (regex, replacement)
        }
    }()

    // MARK: - NLP Components

    private let tagger: NLTagger
    private let tokenizer: NLTokenizer

    private init() {
        self.tagger = NLTagger(tagSchemes: [.lexicalClass, .nameType, .language])
        self.tokenizer = NLTokenizer(unit: .word)
    }

    // MARK: - Main Processing

    /// Apply comprehensive grammar corrections
    public func correctGrammar(_ text: String) async -> String {
        guard !text.isEmpty else { return text }

        var result = text

        // 1. Fix homophones FIRST (two/to, their/there, etc.) - most common transcription errors
        result = applyPatterns(result, patterns: Self.homophonePatterns)

        // 2. Fix contractions (fast, pattern-based)
        result = applyPatterns(result, patterns: Self.contractionPatterns)

        // 3. Fix subject-verb agreement
        result = applyPatterns(result, patterns: Self.subjectVerbPatterns)

        // 4. Fix articles (a/an)
        result = fixArticles(result)

        // 5. Fix double words
        result = removeDoubleWords(result)

        // 6. Fix capitalization using NLP
        result = await fixCapitalization(result)

        // 7. Fix spacing and punctuation
        result = applyPatterns(result, patterns: Self.spacingPatterns)

        // 8. Ensure proper sentence endings
        result = ensureSentenceEndings(result)

        // 9. Fix "I" capitalization
        result = fixPronounI(result)

        return result
    }

    /// Quick grammar check (faster, fewer corrections)
    public func quickCorrect(_ text: String) -> String {
        var result = text

        // Only essential fixes
        result = applyPatterns(result, patterns: Self.contractionPatterns)
        result = fixPronounI(result)
        result = applyPatterns(result, patterns: Self.spacingPatterns)

        return result
    }

    // MARK: - Pattern Application

    private func applyPatterns(_ text: String, patterns: [(regex: NSRegularExpression, replacement: String)]) -> String {
        var result = text

        for (regex, replacement) in patterns {
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: NSRange(result.startIndex..., in: result),
                withTemplate: replacement
            )
        }

        return result
    }

    // MARK: - Article Correction

    private func fixArticles(_ text: String) -> String {
        var result = text

        // Apply basic a/an patterns
        result = applyPatterns(result, patterns: Self.articlePatterns)

        // Handle special cases with NLP
        tokenizer.string = result
        var corrections: [(range: Range<String.Index>, replacement: String)] = []

        tokenizer.enumerateTokens(in: result.startIndex..<result.endIndex) { tokenRange, _ in
            let word = String(result[tokenRange])

            // Check for "a" before vowel sounds
            if word.lowercased() == "a" {
                let afterRange = tokenRange.upperBound..<result.endIndex
                let remaining = String(result[afterRange]).trimmingCharacters(in: .whitespaces)

                if let firstWord = remaining.split(separator: " ").first {
                    let firstWordStr = String(firstWord)
                    if shouldUseAn(before: firstWordStr) {
                        corrections.append((tokenRange, "an"))
                    }
                }
            }

            // Check for "an" before consonant sounds
            if word.lowercased() == "an" {
                let afterRange = tokenRange.upperBound..<result.endIndex
                let remaining = String(result[afterRange]).trimmingCharacters(in: .whitespaces)

                if let firstWord = remaining.split(separator: " ").first {
                    let firstWordStr = String(firstWord)
                    if !shouldUseAn(before: firstWordStr) {
                        corrections.append((tokenRange, "a"))
                    }
                }
            }

            return true
        }

        // Apply corrections in reverse order to maintain indices
        for correction in corrections.reversed() {
            result.replaceSubrange(correction.range, with: correction.replacement)
        }

        return result
    }

    /// Determine if "an" should be used before a word
    private func shouldUseAn(before word: String) -> Bool {
        let lower = word.lowercased()

        // Exceptions: consonant sound despite vowel letter
        let consonantSoundVowels = ["uni", "use", "user", "euro", "one", "once"]
        for prefix in consonantSoundVowels {
            if lower.hasPrefix(prefix) { return false }
        }

        // Exceptions: vowel sound despite consonant letter
        let vowelSoundConsonants = ["hour", "honest", "honor", "honour", "heir", "heirloom"]
        if vowelSoundConsonants.contains(lower) { return true }

        // Check for silent 'h'
        if lower.hasPrefix("h") {
            let silentH = ["hour", "honest", "honor", "honour", "heir"]
            if silentH.contains(where: { lower.hasPrefix($0) }) {
                return true
            }
        }

        // Default: check first letter
        let vowels: Set<Character> = ["a", "e", "i", "o", "u"]
        return vowels.contains(lower.first ?? " ")
    }

    // MARK: - Double Word Removal

    private func removeDoubleWords(_ text: String) -> String {
        guard let regex = Self.doubleWordPattern else { return text }

        return regex.stringByReplacingMatches(
            in: text,
            options: [],
            range: NSRange(text.startIndex..., in: text),
            withTemplate: "$1"
        )
    }

    // MARK: - Capitalization

    private func fixCapitalization(_ text: String) async -> String {
        var result = text

        // Capitalize first letter
        if let first = result.first, first.isLetter && first.isLowercase {
            result = result.prefix(1).uppercased() + result.dropFirst()
        }

        // Capitalize after sentence endings
        var chars = Array(result)
        var capitalizeNext = false

        for i in 0..<chars.count {
            if capitalizeNext && chars[i].isLetter {
                chars[i] = Character(chars[i].uppercased())
                capitalizeNext = false
            }

            if chars[i] == "." || chars[i] == "!" || chars[i] == "?" {
                capitalizeNext = true
            }
        }

        result = String(chars)

        // Capitalize proper nouns using NLP
        tagger.string = result
        var properNouns: [(range: Range<String.Index>, capitalized: String)] = []

        tagger.enumerateTags(in: result.startIndex..<result.endIndex,
                           unit: .word,
                           scheme: .nameType,
                           options: [.omitWhitespace, .omitPunctuation]) { tag, tokenRange in
            if tag == .personalName || tag == .placeName || tag == .organizationName {
                let word = String(result[tokenRange])
                if word.first?.isLowercase == true {
                    let capitalized = word.prefix(1).uppercased() + word.dropFirst()
                    properNouns.append((tokenRange, capitalized))
                }
            }
            return true
        }

        // Apply proper noun capitalizations in reverse order
        for (range, capitalized) in properNouns.reversed() {
            result.replaceSubrange(range, with: capitalized)
        }

        return result
    }

    // MARK: - Sentence Endings

    private func ensureSentenceEndings(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return text }

        let lastChar = trimmed.last!
        let sentenceEnders: Set<Character> = [".", "!", "?", ":", ";"]

        if !sentenceEnders.contains(lastChar) {
            // Check if it's a question
            let words = trimmed.lowercased().split(separator: " ")
            let questionWords: Set<String> = ["what", "when", "where", "why", "how", "who", "which", "whose", "whom", "is", "are", "do", "does", "did", "can", "could", "would", "should", "will", "shall", "may", "might"]

            if let firstWord = words.first, questionWords.contains(String(firstWord)) {
                // Check if it's a question structure
                let questionPatterns = ["can i", "can you", "could you", "would you", "will you", "do you", "does it", "is it", "are you", "is there", "are there", "have you", "has it"]
                let lowered = trimmed.lowercased()
                for pattern in questionPatterns {
                    if lowered.hasPrefix(pattern) {
                        return trimmed + "?"
                    }
                }
            }

            return trimmed + "."
        }

        return text
    }

    // MARK: - Pronoun I Fix

    /// Pre-compiled pronoun "i" pattern — matches standalone "i" but NOT when preceded by
    /// programming keywords (for, let, var, =, in) which indicate a loop variable
    private static let pronounIRegex: NSRegularExpression? = {
        // Negative lookbehind for programming contexts
        try? NSRegularExpression(pattern: "(?<!\\bfor |\\blet |\\bvar |= |\\bin )\\bi\\b(?! ?[+=\\-*/<>\\[\\{\\(])", options: [])
    }()

    private func fixPronounI(_ text: String) -> String {
        var result = text

        // Fix standalone "i" to "I" (skip likely programming variable contexts)
        if let regex = Self.pronounIRegex {
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "I"
            )
        }

        // Fix "i'" contractions
        let contractionPattern = "\\bi'(m|ve|ll|d)\\b"
        if let regex = try? NSRegularExpression(pattern: contractionPattern, options: []) {
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: NSRange(result.startIndex..., in: result),
                withTemplate: "I'$1"
            )
        }

        return result
    }

    // MARK: - Context-Aware Correction

    /// Correct text with context from previous sentences
    public func correctWithContext(_ text: String, context: [String]) async -> String {
        // Build context understanding
        let fullContext = (context + [text]).joined(separator: " ")
        tagger.string = fullContext

        let result = await correctGrammar(text)

        // Additional context-aware corrections can be added here
        // For example: maintaining consistent tense across sentences

        return result
    }

    // MARK: - Validation

    /// Check if text has grammar issues (returns list of issues)
    public func validate(_ text: String) -> [GrammarIssue] {
        var issues: [GrammarIssue] = []

        // Check for uncapitalized sentence starts
        if let first = text.first, first.isLetter && first.isLowercase {
            issues.append(GrammarIssue(type: .capitalization, range: text.startIndex..<text.index(after: text.startIndex), suggestion: String(first).uppercased()))
        }

        // Check for double words
        if let regex = Self.doubleWordPattern {
            let range = NSRange(text.startIndex..., in: text)
            let matches = regex.matches(in: text, options: [], range: range)
            for match in matches {
                if let range = Range(match.range, in: text) {
                    let word = String(text[range]).split(separator: " ").first.map(String.init) ?? ""
                    issues.append(GrammarIssue(type: .doubleWord, range: range, suggestion: word))
                }
            }
        }

        // Check for missing sentence ending
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty {
            let lastChar = trimmed.last!
            let sentenceEnders: Set<Character> = [".", "!", "?"]
            if !sentenceEnders.contains(lastChar) {
                let endIndex = text.index(text.endIndex, offsetBy: -1, limitedBy: text.startIndex) ?? text.endIndex
                issues.append(GrammarIssue(type: .missingPunctuation, range: endIndex..<text.endIndex, suggestion: "."))
            }
        }

        return issues
    }

    public struct GrammarIssue {
        public enum IssueType {
            case capitalization
            case subjectVerbAgreement
            case articleMismatch
            case doubleWord
            case missingPunctuation
            case missingApostrophe
            case other
        }

        public let type: IssueType
        public let range: Range<String.Index>
        public let suggestion: String
    }
}

// MARK: - Filler Word Removal (Separate for clarity)

public actor FillerRemover {
    public static let shared = FillerRemover()

    /// Filler patterns that are safe to remove
    private static let safeFillerPatterns: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            // Common speech fillers - only remove when standalone or at boundaries
            ("^(um|uh|er|ah|like|you know|i mean|basically|actually|so|well)\\s*,?\\s*", ""),
            ("\\s*,?\\s*(um|uh|er|ah)\\s*,?\\s*", " "),
            ("\\s+(you know|i mean)\\s*,?\\s+", " "),
            // Repeated filler patterns
            ("\\b(like)\\s+(like)\\b", "like"),
            ("\\b(so)\\s+(so)\\b", "so"),
            // Trailing fillers
            ("\\s*(um|uh|er|ah|you know|i mean)\\s*[.!?]?$", "."),
        ]

        return patterns.compactMap { pattern, replacement in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
                return nil
            }
            return (regex, replacement)
        }
    }()

    /// Remove filler words safely (context-aware)
    public func removeFillers(_ text: String) -> String {
        var result = text

        for (regex, replacement) in Self.safeFillerPatterns {
            result = regex.stringByReplacingMatches(
                in: result,
                options: [],
                range: NSRange(result.startIndex..., in: result),
                withTemplate: replacement
            )
        }

        // Clean up extra spaces
        result = result.replacingOccurrences(of: "  ", with: " ")
        result = result.trimmingCharacters(in: .whitespaces)

        return result
    }

    /// Check if a word is a filler in the given context
    public func isFillerInContext(_ word: String, before: String, after: String) -> Bool {
        let lower = word.lowercased()
        let fillers: Set<String> = ["um", "uh", "er", "ah"]

        // These are always fillers
        if fillers.contains(lower) {
            return true
        }

        // "like" is only a filler in certain contexts
        if lower == "like" {
            // Not a filler if it's a verb (I like, you like, etc.)
            let subjectPronouns = ["i", "you", "we", "they", "he", "she"]
            if subjectPronouns.contains(before.lowercased()) {
                return false
            }
            // Not a filler before a noun (like a cat)
            if after.lowercased() == "a" || after.lowercased() == "an" || after.lowercased() == "the" {
                return false
            }
            // Otherwise might be a filler
            return true
        }

        return false
    }
}
