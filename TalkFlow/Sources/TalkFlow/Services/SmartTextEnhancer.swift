import Foundation
import NaturalLanguage

/// Best-in-class local text enhancement for transcribed speech
/// Uses NLP heuristics and pattern matching for intelligent punctuation and grammar
actor SmartTextEnhancer {
    static let shared = SmartTextEnhancer()

    // MARK: - Configuration

    struct EnhancementConfig: Sendable {
        var addPunctuation: Bool = true
        var fixGrammar: Bool = true
        var removeFillers: Bool = true
        var detectQuestions: Bool = true
        var detectExclamations: Bool = true
        var addCommas: Bool = true
        var fixCapitalization: Bool = true
        var preserveTechnicalTerms: Bool = true
    }

    private var config = EnhancementConfig()

    func configure(_ config: EnhancementConfig) {
        self.config = config
    }

    // MARK: - Main Enhancement API

    /// Enhance transcribed text with intelligent punctuation and grammar
    /// - Parameters:
    ///   - skipPreProcessed: When true, skips filler removal and grammar correction
    ///     (use when called from OfflineBrain Stage 6, where Stages 2 & 4 already ran)
    func enhance(_ text: String, skipPreProcessed: Bool = false) async -> String {
        guard !text.isEmpty else { return text }

        var result = text

        // Step 1: Remove filler words (skip if already done by OfflineBrain Stage 2)
        if config.removeFillers && !skipPreProcessed {
            result = await FillerRemover.shared.removeFillers(result)
        }

        // Step 2: Apply grammar corrections (skip if already done by OfflineBrain Stage 4)
        if config.fixGrammar && !skipPreProcessed {
            result = await GrammarEngine.shared.correctGrammar(result)
        }

        // Step 3: Apply curated dictation patterns learned from real transcripts.
        result = applyDictationTrainingPatterns(result)

        // Step 4: Detect and fix sentence boundaries
        result = detectSentenceBoundaries(result)

        // Step 5: Add intelligent punctuation
        if config.addPunctuation {
            result = addSmartPunctuation(result)
        }

        // Step 6: Add commas for natural pauses
        if config.addCommas {
            result = addSmartCommas(result)
        }

        // Step 7: Fix capitalization
        if config.fixCapitalization {
            result = fixCapitalization(result)
        }

        // Step 8: Final cleanup
        result = finalCleanup(result)

        return result
    }

    // MARK: - Filler Removal (Comprehensive)

    /// Pre-compiled filler patterns (avoids recompiling ~35 regexes per call)
    private static let compiledFillerPatterns: [NSRegularExpression] = {
        let patterns = [
            "\\bum+\\b", "\\buh+\\b", "\\buhm+\\b", "\\bah+\\b",
            "\\beh+\\b", "\\ber+\\b", "\\bmm+\\b", "\\bhmm+\\b",
            "\\blike\\b(?=\\s+(?:you|I|he|she|it|we|they|the|a|an|this|that|there|so|um|uh))",
            "\\byou know\\b",
            "\\bI mean\\b(?!\\s+(?:it|that|this|what))",
            "\\bbasically\\b(?=\\s*,?\\s*(?:the|I|you|we|it|this|that))",
            "\\bliterally\\b(?=\\s*,?\\s*(?:the|I|you|we|it|this|that|just|every))",
            "\\bactually\\b(?=\\s*,?\\s*(?:the|I|you|we|it|this|that|,))",
            "\\bhonestly\\b(?=\\s*,?\\s*(?:the|I|you|we|it))",
            "\\bkind of\\b(?=\\s*,?\\s*(?:like|just|a|the))",
            "\\bsort of\\b(?=\\s*,?\\s*(?:like|just|a|the))",
            "\\blet me think\\b", "\\blet me see\\b",
            "\\bhold on\\b(?!\\s+(?:to|tight))",
            "\\bwait\\b(?=\\s*,?\\s*(?:um|uh|so|let))",
            "\\bso yeah\\b",
            "\\banyway\\b(?=\\s*,?\\s*(?:so|the|I|let|moving))",
            "\\banyways\\b",
            "^(?:so|okay so|alright so|right so)\\s*,?\\s*",
            "^(?:well|like|okay)\\s*,\\s*",
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }()

    private func removeFillers(_ text: String) -> String {
        var result = text

        for regex in Self.compiledFillerPatterns {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "")
        }

        // Clean up multiple spaces
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Sentence Boundary Detection

    /// Curated fixes for high-confidence dictation phrasing observed during app smoke tests.
    /// These intentionally stay narrow so normal prose is not rewritten aggressively.
    private static let dictationTrainingRegexes: [(regex: NSRegularExpression, template: String)] = {
        let patterns: [(String, String)] = [
            ("(?i)^\\s*(quick update|small update|one quick update)\\s+(?=i\\b|we\\b|the\\b|this\\b|that\\b)", "$1. "),
            ("(?i)\\b(check|testing|test)\\s+one\\s+two\\s+three\\b", "$1 1 2 3"),
            ("(?i)\\b(check|testing|test)\\s+1\\s+2\\s+3\\s+(?=do\\b|please\\b|can\\b|could\\b|this\\b|that\\b)", "$1 1 2 3. "),
            ("(?i)\\b(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\\s*(a\\.?m\\.?|p\\.?m\\.?)\\b", "$1 $2")
        ]

        return patterns.compactMap { pattern, template in
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            return (regex: regex, template: template)
        }
    }()

    private static let timeWordRegex: NSRegularExpression? = {
        try? NSRegularExpression(
            pattern: "(?i)\\b(one|two|three|four|five|six|seven|eight|nine|ten|eleven|twelve)\\s+(am|pm|a\\.m\\.|p\\.m\\.)\\b",
            options: []
        )
    }()

    private static let spokenNumberWords: [String: String] = [
        "one": "1", "two": "2", "three": "3", "four": "4",
        "five": "5", "six": "6", "seven": "7", "eight": "8",
        "nine": "9", "ten": "10", "eleven": "11", "twelve": "12"
    ]

    private func applyDictationTrainingPatterns(_ text: String) -> String {
        var result = text

        for (regex, template) in Self.dictationTrainingRegexes {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
        }

        result = normalizeSpokenTimes(result)

        return result
    }

    private func normalizeSpokenTimes(_ text: String) -> String {
        guard let regex = Self.timeWordRegex else { return text }
        var result = text
        let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))

        for match in matches.reversed() {
            guard
                let fullRange = Range(match.range(at: 0), in: result),
                let numberRange = Range(match.range(at: 1), in: result),
                let meridiemRange = Range(match.range(at: 2), in: result)
            else { continue }

            let numberWord = String(result[numberRange]).lowercased()
            let meridiem = String(result[meridiemRange])
                .replacingOccurrences(of: ".", with: "")
                .uppercased()

            if let digit = Self.spokenNumberWords[numberWord] {
                result.replaceSubrange(fullRange, with: "\(digit) \(meridiem)")
            }
        }

        return result
    }

    /// Words that typically start new sentences
    private let sentenceStarters: Set<String> = [
        "i", "you", "we", "they", "he", "she", "it", "the", "this", "that", "there",
        "but", "however", "although", "though", "while", "when", "if", "unless",
        "so", "therefore", "thus", "hence", "consequently",
        "also", "additionally", "furthermore", "moreover",
        "first", "second", "third", "finally", "lastly", "next", "then",
        "let", "let's", "please", "maybe", "perhaps",
        "what", "why", "how", "where", "who", "which",
        "my", "our", "your", "his", "her", "their"
    ]

    /// Words that indicate end of thought
    private let thoughtEnders: Set<String> = [
        "right", "okay", "yes", "no", "yeah", "sure", "fine", "good", "great",
        "thanks", "please", "done", "finished", "agreed", "alright"
    ]

    /// Detect likely sentence boundaries in run-on text
    private func detectSentenceBoundaries(_ text: String) -> String {
        let words = text.split(separator: " ", omittingEmptySubsequences: true).map { String($0) }
        guard words.count > 3 else { return text }

        var result: [String] = []
        var currentSentence: [String] = []

        for (index, word) in words.enumerated() {
            let lowerWord = word.lowercased().trimmingCharacters(in: .punctuationCharacters)
            let prevWord = index > 0 ? words[index - 1].lowercased().trimmingCharacters(in: .punctuationCharacters) : ""
            let nextWord = index < words.count - 1 ? words[index + 1].lowercased().trimmingCharacters(in: .punctuationCharacters) : ""

            currentSentence.append(word)

            // Check if this looks like end of sentence
            let shouldBreak = detectSentenceBreak(
                currentWord: lowerWord,
                prevWord: prevWord,
                nextWord: nextWord,
                sentenceLength: currentSentence.count,
                remainingWords: words.count - index - 1
            )

            if shouldBreak && currentSentence.count >= 2 {
                // End current sentence
                var sentence = currentSentence.joined(separator: " ")
                if !sentence.hasSuffix(".") && !sentence.hasSuffix("!") && !sentence.hasSuffix("?") {
                    sentence += "."
                }
                result.append(sentence)
                currentSentence = []
            }
        }

        // Add remaining words
        if !currentSentence.isEmpty {
            result.append(currentSentence.joined(separator: " "))
        }

        return result.joined(separator: " ")
    }

    private func detectSentenceBreak(currentWord: String, prevWord: String, nextWord: String, sentenceLength: Int, remainingWords: Int) -> Bool {
        // Don't break too early
        if sentenceLength < 3 { return false }

        // Don't leave orphan words
        if remainingWords < 2 { return false }

        // Break before conjunctions starting new thought
        if ["but", "however", "although", "so", "therefore"].contains(nextWord) && sentenceLength >= 4 {
            return true
        }

        // Break after thought enders if next word starts new thought
        if thoughtEnders.contains(currentWord) && sentenceStarters.contains(nextWord) {
            return true
        }

        // Break before "I" or "you" after reasonable sentence length
        if ["i", "you", "we"].contains(nextWord) &&
            sentenceLength >= 5 &&
            !["and", "or", "but", "that", "if", "when", "while", "because", "so", "whatever", "think"].contains(currentWord) {
            return true
        }

        // Break before question words
        if ["what", "why", "how", "where", "who", "when"].contains(nextWord) && sentenceLength >= 4 {
            return true
        }

        return false
    }

    // MARK: - Smart Punctuation

    /// Exclamatory words/phrases
    private let exclamatoryWords: Set<String> = [
        "sure", "okay", "ok", "great", "wow", "yes", "no", "yeah", "yep", "nope",
        "nice", "cool", "awesome", "perfect", "excellent", "amazing", "fantastic",
        "wonderful", "incredible", "brilliant", "superb", "outstanding",
        "alright", "right", "exactly", "absolutely", "definitely", "certainly",
        "fine", "good", "done", "agreed", "thanks", "please",
        "hello", "hi", "hey", "bye", "goodbye", "welcome", "sorry", "oops",
        "wait", "stop", "go", "come", "look", "listen", "watch", "careful",
        "congratulations", "congrats", "cheers", "bravo", "hurray", "yay"
    ]

    /// Question words
    private let questionWords: Set<String> = [
        "what", "when", "where", "why", "how", "who", "which", "whose", "whom"
    ]

    /// Question patterns (word sequences that indicate questions) — pre-compiled
    private static let compiledQuestionPatterns: [(regex: NSRegularExpression, confidence: Float)] = {
        let patterns: [(String, Float)] = [
            ("\\bwhat (is|are|was|were|do|does|did|would|could|should|will)\\b", 0.95),
            ("\\bwhen (is|are|was|were|do|does|did|would|could|should|will)\\b", 0.95),
            ("\\bwhere (is|are|was|were|do|does|did|would|could|should|will)\\b", 0.95),
            ("\\bwhy (is|are|was|were|do|does|did|would|could|should|will)\\b", 0.95),
            ("\\bhow (is|are|was|were|do|does|did|would|could|should|will|can|many|much|long|far|often)\\b", 0.95),
            ("\\bwho (is|are|was|were|would|could|should|will)\\b", 0.95),
            ("\\bwhich (is|are|was|were|one|do|does)\\b", 0.9),
            ("\\b(can|could|would|should|will|shall|may|might) (you|I|we|they|he|she|it)\\b", 0.9),
            ("\\b(is|are|was|were) (this|that|it|there|he|she)\\b(?!.*\\bthat\\b)", 0.8),
            ("\\b(do|does|did) (you|I|we|they|he|she|it)\\b", 0.85),
            ("\\b(have|has|had) (you|I|we|they|he|she|it)\\b(?!.*\\balready\\b)", 0.8),
            ("\\bisn't (it|that|this|he|she)\\b", 0.9),
            ("\\baren't (you|we|they)\\b", 0.9),
            ("\\bwasn't (it|that|this|he|she)\\b", 0.9),
            ("\\bweren't (you|we|they)\\b", 0.9),
            ("\\bdon't you\\b", 0.85),
            ("\\bdoesn't (it|he|she|that)\\b", 0.85),
            ("\\bdidn't (you|I|we|they|he|she|it)\\b", 0.85),
            ("\\bwouldn't (you|it)\\b", 0.85),
            ("\\bcouldn't (you|I|we)\\b", 0.85),
            ("\\bshouldn't (you|I|we)\\b", 0.85),
            ("\\bright\\b$", 0.7),
            ("\\bokay\\b$", 0.6),
            ("\\byes\\b$", 0.5),
        ]
        return patterns.compactMap { p, c in
            guard let regex = try? NSRegularExpression(pattern: p, options: .caseInsensitive) else { return nil }
            return (regex: regex, confidence: c)
        }
    }()

    private func addSmartPunctuation(_ text: String) -> String {
        // Split into sentences (already detected)
        var sentences = text.components(separatedBy: ". ")

        for i in 0..<sentences.count {
            var sentence = sentences[i].trimmingCharacters(in: .whitespaces)
            guard !sentence.isEmpty else { continue }

            // Remove existing terminal punctuation for analysis
            let hadPunctuation = sentence.hasSuffix(".") || sentence.hasSuffix("!") || sentence.hasSuffix("?")
            if hadPunctuation {
                sentence = String(sentence.dropLast())
            }

            // Detect sentence type
            let words = sentence.split(separator: " ").map { String($0).lowercased() }
            guard let firstWord = words.first?.trimmingCharacters(in: .punctuationCharacters) else { continue }

            // Check for question
            if isQuestion(sentence, firstWord: firstWord) {
                sentences[i] = sentence + "?"
                continue
            }

            // Check for exclamation
            if isExclamation(sentence, words: words) {
                sentences[i] = sentence + "!"
                continue
            }

            // Default to period
            sentences[i] = sentence + "."
        }

        return sentences.joined(separator: " ")
    }

    private func isQuestion(_ sentence: String, firstWord: String) -> Bool {
        let lowerSentence = sentence.lowercased()
        let range = NSRange(lowerSentence.startIndex..., in: lowerSentence)

        for (regex, confidence) in Self.compiledQuestionPatterns {
            if regex.firstMatch(in: lowerSentence, options: [], range: range) != nil {
                if confidence >= 0.8 {
                    return true
                }
            }
        }

        if questionWords.contains(firstWord) {
            return true
        }

        return false
    }

    /// Pre-compiled exclamatory patterns
    private static let compiledExclamatoryPatterns: [NSRegularExpression] = {
        let patterns = [
            "\\bwow\\b", "\\bamazing\\b", "\\bincredible\\b", "\\bfantastic\\b",
            "\\bwonderful\\b", "\\bbrilliant\\b", "\\bperfect\\b", "\\bexcellent\\b",
            "\\bawesome\\b", "\\bgreat job\\b", "\\bwell done\\b",
            "\\bcongratulations\\b", "\\bcongrats\\b",
            "\\boh my\\b", "\\boh no\\b", "\\bno way\\b",
            "\\byes\\b(?!.*\\?)", "\\bfinally\\b", "\\bat last\\b",
        ]
        return patterns.compactMap { try? NSRegularExpression(pattern: $0, options: .caseInsensitive) }
    }()

    private func isExclamation(_ sentence: String, words: [String]) -> Bool {
        let lowerSentence = sentence.lowercased()

        // Short exclamatory phrases (1-2 words)
        if words.count <= 2 {
            if let first = words.first?.trimmingCharacters(in: .punctuationCharacters),
               exclamatoryWords.contains(first) {
                return true
            }
        }

        let range = NSRange(lowerSentence.startIndex..., in: lowerSentence)
        for regex in Self.compiledExclamatoryPatterns {
            if regex.firstMatch(in: lowerSentence, options: [], range: range) != nil {
                return true
            }
        }

        return false
    }

    // MARK: - Smart Commas

    /// Words/phrases that typically need a comma before them
    private let commaBeforeWords: Set<String> = [
        "but", "however", "although", "though", "yet", "so", "because",
        "which", "who", "where", "when", "while", "whereas", "since",
        "including", "especially", "particularly", "namely"
    ]

    // NOTE: commaAfterWords and introductoryPhrases are now inlined into
    // compiledTransitionalRegexes and compiledIntroductoryPhraseRegexes (pre-compiled)

    /// Pre-compiled comma insertion patterns
    private static let compiledIntroductoryPhraseRegexes: [(regex: NSRegularExpression, template: String)] = {
        let phrases = [
            "in my opinion", "in fact", "for example", "for instance",
            "on the other hand", "on the contrary", "in addition",
            "as a result", "in other words", "in conclusion",
            "first of all", "last but not least", "by the way",
            "to be honest", "to be fair", "to be clear",
            "in general", "in particular", "in summary",
            "at first", "at last", "at the same time",
            "after all", "above all", "all in all"
        ]
        return phrases.compactMap { phrase in
            let pattern = "(?i)^(\(NSRegularExpression.escapedPattern(for: phrase)))\\s+(?!,)"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            return (regex: regex, template: "$1, ")
        }
    }()

    private static let compiledCoordinatingRegexes: [(regex: NSRegularExpression, template: String)] = {
        return ["but", "yet", "so"].compactMap { word in
            let pattern = "(?i)([a-z])\\s+(\(word))\\s+(I|you|we|they|he|she|it|the|this|that|there)\\b"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            return (regex: regex, template: "$1, $2 $3")
        }
    }()

    private static let compiledTransitionalRegexes: [(regex: NSRegularExpression, template: String)] = {
        let words: Set<String> = [
            "however", "therefore", "furthermore", "moreover", "consequently",
            "additionally", "meanwhile", "nevertheless", "nonetheless", "otherwise",
            "indeed", "certainly", "obviously", "clearly", "unfortunately", "fortunately",
            "honestly", "frankly", "personally", "actually", "basically",
            "first", "second", "third", "finally", "lastly",
            "yes", "no", "well", "okay", "ok", "sure", "right"
        ]
        return words.compactMap { word in
            let pattern = "(?i)(^|[.!?]\\s+)(\(NSRegularExpression.escapedPattern(for: word)))\\s+(?!,)"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: []) else { return nil }
            return (regex: regex, template: "$1$2, ")
        }
    }()

    private static let compiledWhichCommaRegex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: "(?i)([a-z])\\s+(which)\\s+", options: [])
    }()

    private func addSmartCommas(_ text: String) -> String {
        var result = text

        for (regex, template) in Self.compiledIntroductoryPhraseRegexes {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
        }

        for (regex, template) in Self.compiledCoordinatingRegexes {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
        }

        for (regex, template) in Self.compiledTransitionalRegexes {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: template)
        }

        if let whichRegex = Self.compiledWhichCommaRegex {
            let range = NSRange(result.startIndex..., in: result)
            result = whichRegex.stringByReplacingMatches(in: result, options: [], range: range, withTemplate: "$1, $2 ")
        }

        return result
    }

    // MARK: - Capitalization

    /// Common proper nouns and brands
    private let properNouns: Set<String> = [
        "monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday",
        "january", "february", "march", "april", "may", "june",
        "july", "august", "september", "october", "november", "december",
        "google", "apple", "microsoft", "amazon", "facebook", "meta", "twitter",
        "iphone", "ipad", "macbook", "imac", "airpods",
        "android", "windows", "linux", "macos", "ios",
        "javascript", "typescript", "python", "swift", "kotlin", "java", "rust", "golang",
        "react", "angular", "vue", "node", "express", "django", "flask",
        "english", "spanish", "french", "german", "chinese", "japanese",
        "american", "british", "european", "asian", "african",
        "christmas", "easter", "thanksgiving", "halloween", "valentine"
    ]

    private func fixCapitalization(_ text: String) -> String {
        var result = ""
        var capitalizeNext = true

        let words = text.split(separator: " ", omittingEmptySubsequences: false)

        for (index, word) in words.enumerated() {
            var modifiedWord = String(word)

            // Capitalize after sentence-ending punctuation
            if capitalizeNext && !modifiedWord.isEmpty {
                if let first = modifiedWord.first, first.isLetter {
                    modifiedWord = modifiedWord.prefix(1).uppercased() + modifiedWord.dropFirst()
                }
                capitalizeNext = false
            }

            // Always capitalize "I"
            if modifiedWord.lowercased() == "i" || modifiedWord.lowercased() == "i'" || modifiedWord.lowercased().hasPrefix("i'") {
                modifiedWord = "I" + modifiedWord.dropFirst()
            }

            // Capitalize proper nouns
            let lowerWord = modifiedWord.lowercased().trimmingCharacters(in: .punctuationCharacters)
            if properNouns.contains(lowerWord) {
                let punctBefore = modifiedWord.prefix(while: { $0.isPunctuation })
                let punctAfter = modifiedWord.reversed().prefix(while: { $0.isPunctuation }).reversed()
                let core = modifiedWord.trimmingCharacters(in: .punctuationCharacters)
                modifiedWord = String(punctBefore) + core.capitalized + String(punctAfter)
            }

            // Check for sentence end
            if modifiedWord.hasSuffix(".") || modifiedWord.hasSuffix("!") || modifiedWord.hasSuffix("?") {
                capitalizeNext = true
            }

            if index > 0 {
                result += " "
            }
            result += modifiedWord
        }

        return result
    }

    // MARK: - Final Cleanup

    private func finalCleanup(_ text: String) -> String {
        var result = text

        // Fix spacing around punctuation
        result = result.replacingOccurrences(of: " .", with: ".")
        result = result.replacingOccurrences(of: " ,", with: ",")
        result = result.replacingOccurrences(of: " !", with: "!")
        result = result.replacingOccurrences(of: " ?", with: "?")
        result = result.replacingOccurrences(of: "  ", with: " ")

        // Fix double punctuation
        result = result.replacingOccurrences(of: "..", with: ".")
        result = result.replacingOccurrences(of: "!!", with: "!")
        result = result.replacingOccurrences(of: "??", with: "?")
        result = result.replacingOccurrences(of: ".!", with: "!")
        result = result.replacingOccurrences(of: ".?", with: "?")
        result = result.replacingOccurrences(of: "!.", with: "!")
        result = result.replacingOccurrences(of: "?.", with: "?")

        // Ensure final punctuation
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && !trimmed.hasSuffix(".") && !trimmed.hasSuffix("!") && !trimmed.hasSuffix("?") {
            result = trimmed + "."
        }

        return result.trimmingCharacters(in: .whitespaces)
    }
}

// MARK: - NLP-Based Enhancement (Optional, uses Apple's NaturalLanguage framework)

extension SmartTextEnhancer {
    /// Use Apple's NL framework for additional analysis
    func enhanceWithNLP(_ text: String) async -> String {
        var result = await enhance(text)

        // Use NL tokenizer for better sentence detection
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = result

        var sentences: [String] = []
        tokenizer.enumerateTokens(in: result.startIndex..<result.endIndex) { range, _ in
            sentences.append(String(result[range]))
            return true
        }

        // If NL detected different sentence boundaries, use them
        if sentences.count > 1 {
            result = sentences.map { $0.trimmingCharacters(in: .whitespaces) }.joined(separator: " ")
        }

        // Use NL tagger for named entity recognition
        let entityTagger = NLTagger(tagSchemes: [.nameType])
        entityTagger.string = result

        var capitalizations: [(Range<String.Index>, String)] = []

        entityTagger.enumerateTags(in: result.startIndex..<result.endIndex, unit: .word, scheme: .nameType) { tag, range in
            if tag != nil {
                // This is a named entity - ensure capitalized
                let word = String(result[range])
                if word.first?.isLowercase == true {
                    capitalizations.append((range, word.capitalized))
                }
            }
            return true
        }

        // Apply capitalizations in reverse order to preserve indices
        for (range, replacement) in capitalizations.reversed() {
            result = result.replacingCharacters(in: range, with: replacement)
        }

        return result
    }
}
