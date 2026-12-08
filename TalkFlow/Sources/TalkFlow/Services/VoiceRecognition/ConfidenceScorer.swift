import Foundation

/// Confidence scoring system for transcription quality assessment
/// Provides word-level and segment-level confidence scoring
public actor ConfidenceScorer {
    public static let shared = ConfidenceScorer()

    // MARK: - Scoring Configuration

    public struct ScoringConfig: Sendable {
        public var baseConfidence: Float = 0.8
        public var vocabularyBoost: Float = 0.1
        public var contextBoost: Float = 0.1
        public var repetitionPenalty: Float = 0.1
        public var uncertainWordPenalty: Float = 0.15
        public var shortWordPenalty: Float = 0.05

        public init() {}
    }

    private var config = ScoringConfig()

    // MARK: - Uncertain Word Patterns

    /// Words that are commonly misheard or uncertain
    private static let uncertainPatterns: Set<String> = [
        // Short words easily confused
        "a", "an", "the", "to", "too", "two", "for", "four",
        "there", "their", "they're", "your", "you're",
        "its", "it's", "than", "then", "are", "our",

        // Homophones
        "right", "write", "rite", "wright",
        "here", "hear", "hare",
        "where", "wear", "ware",
        "which", "witch",
        "weather", "whether",
        "through", "threw", "thru",
        "new", "knew", "gnu",
        "no", "know",
        "by", "buy", "bye",
        "see", "sea",
        "be", "bee",
        "so", "sew", "sow",

        // Contractions without apostrophes
        "dont", "wont", "cant", "isnt", "wasnt", "werent",
        "arent", "hasnt", "havent", "hadnt", "shouldnt",
        "couldnt", "wouldnt", "didnt", "doesnt",

        // Commonly misheard
        "gonna", "wanna", "gotta", "kinda", "sorta",
        "coulda", "shoulda", "woulda", "musta",
    ]

    /// Words that indicate high confidence when in vocabulary
    private static let highConfidenceIndicators: Set<String> = [
        // Technical terms are usually accurate if recognized
        "algorithm", "database", "interface", "framework",
        "implementation", "configuration", "authentication",
        "authorization", "repository", "dependency",

        // Proper nouns typically mean accurate recognition
        // (These would be learned from user's vocabulary)
    ]

    // MARK: - Public API

    /// Configure the scorer
    public func configure(_ config: ScoringConfig) {
        self.config = config
    }

    /// Score a transcription segment
    public func score(
        segment: VoiceRecognitionEngine.TranscriptionSegment,
        context: ContextEngine.EnhancementContext
    ) async -> Float {
        var confidence = config.baseConfidence

        let words = segment.finalText.components(separatedBy: .whitespaces)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }

        // Analyze each word
        var uncertainCount = 0
        var shortWordCount = 0
        var vocabularyMatchCount = 0

        for word in words {
            let lowerWord = word.lowercased()

            // Check for uncertain patterns
            if Self.uncertainPatterns.contains(lowerWord) {
                uncertainCount += 1
            }

            // Check for short words (harder to recognize accurately)
            if word.count <= 2 {
                shortWordCount += 1
            }

            // Check if word is in suggested vocabulary
            if context.domainContext.suggestedVocabulary.contains(where: {
                $0.lowercased() == lowerWord
            }) {
                vocabularyMatchCount += 1
            }
        }

        // Apply penalties and boosts
        if !words.isEmpty {
            let uncertainRatio = Float(uncertainCount) / Float(words.count)
            confidence -= uncertainRatio * config.uncertainWordPenalty

            let shortRatio = Float(shortWordCount) / Float(words.count)
            confidence -= shortRatio * config.shortWordPenalty

            let vocabRatio = Float(vocabularyMatchCount) / Float(words.count)
            confidence += vocabRatio * config.vocabularyBoost
        }

        // Context boost
        if context.conversationContext.totalWords > 50 {
            // More context generally means better accuracy
            confidence += config.contextBoost * 0.5
        }

        // Domain confidence boost
        if context.domainContext.confidence > 0.7 {
            confidence += config.contextBoost * context.domainContext.confidence * 0.5
        }

        // Check for repetition (might indicate recognition issues)
        let repetitionScore = calculateRepetitionScore(words)
        confidence -= repetitionScore * config.repetitionPenalty

        // Check segment characteristics
        confidence = adjustForSegmentCharacteristics(
            confidence: confidence,
            segment: segment,
            wordCount: words.count
        )

        // Clamp to valid range
        return max(0.0, min(1.0, confidence))
    }

    /// Score individual words
    public func scoreWords(
        _ words: [String],
        context: ContextEngine.EnhancementContext
    ) -> [WordScore] {
        var scores: [WordScore] = []

        for (index, word) in words.enumerated() {
            let lowerWord = word.lowercased()
            var confidence: Float = config.baseConfidence

            // Check uncertain patterns
            if Self.uncertainPatterns.contains(lowerWord) {
                confidence -= config.uncertainWordPenalty
            }

            // Check word length
            if word.count <= 2 {
                confidence -= config.shortWordPenalty
            }

            // Check vocabulary match
            if context.domainContext.suggestedVocabulary.contains(where: {
                $0.lowercased() == lowerWord
            }) {
                confidence += config.vocabularyBoost
            }

            // Check for high-confidence indicators
            if Self.highConfidenceIndicators.contains(lowerWord) {
                confidence += config.vocabularyBoost
            }

            // Context from surrounding words
            if index > 0 && index < words.count - 1 {
                // Words in the middle of a phrase are generally more accurate
                confidence += 0.05
            }

            scores.append(WordScore(
                word: word,
                confidence: max(0.0, min(1.0, confidence)),
                isUncertain: Self.uncertainPatterns.contains(lowerWord)
            ))
        }

        return scores
    }

    /// Get alternative suggestions for low-confidence words
    public func getSuggestions(
        for word: String,
        context: ContextEngine.EnhancementContext
    ) async -> [WordSuggestion] {
        var suggestions: [WordSuggestion] = []
        let lowerWord = word.lowercased()

        // Check homophones
        let homophones = getHomophones(for: lowerWord)
        for homophone in homophones {
            suggestions.append(WordSuggestion(
                word: homophone,
                confidence: 0.7,
                reason: .homophone
            ))
        }

        // Check similar words in vocabulary
        for vocabWord in context.domainContext.suggestedVocabulary {
            let distance = levenshteinDistance(lowerWord, vocabWord.lowercased())
            if distance <= 2 && distance > 0 {
                suggestions.append(WordSuggestion(
                    word: vocabWord,
                    confidence: 1.0 - Float(distance) * 0.2,
                    reason: .similar
                ))
            }
        }

        // Sort by confidence
        suggestions.sort { $0.confidence > $1.confidence }

        return Array(suggestions.prefix(5))
    }

    // MARK: - Score Types

    public struct WordScore: Sendable {
        public let word: String
        public let confidence: Float
        public let isUncertain: Bool
    }

    public struct WordSuggestion: Sendable {
        public let word: String
        public let confidence: Float
        public let reason: SuggestionReason

        public enum SuggestionReason: Sendable {
            case homophone
            case similar
            case contextual
            case learned
        }
    }

    // MARK: - Private Methods

    private func calculateRepetitionScore(_ words: [String]) -> Float {
        guard words.count > 1 else { return 0 }

        var repetitions = 0
        for i in 1..<words.count {
            if words[i].lowercased() == words[i - 1].lowercased() {
                repetitions += 1
            }
        }

        return Float(repetitions) / Float(words.count - 1)
    }

    private func adjustForSegmentCharacteristics(
        confidence: Float,
        segment: VoiceRecognitionEngine.TranscriptionSegment,
        wordCount: Int
    ) -> Float {
        var adjusted = confidence

        // Very short segments may be less reliable
        if wordCount <= 2 {
            adjusted -= 0.05
        }

        // Very long segments without punctuation may indicate issues
        if wordCount > 20 && !segment.finalText.contains(where: { ".!?".contains($0) }) {
            adjusted -= 0.1
        }

        // Final segments are generally more reliable than partial
        if segment.isFinal {
            adjusted += 0.05
        }

        return adjusted
    }

    private func getHomophones(for word: String) -> [String] {
        let homophoneGroups: [[String]] = [
            ["to", "too", "two"],
            ["there", "their", "they're"],
            ["your", "you're"],
            ["its", "it's"],
            ["right", "write", "rite"],
            ["here", "hear"],
            ["where", "wear", "ware"],
            ["which", "witch"],
            ["weather", "whether"],
            ["through", "threw"],
            ["new", "knew"],
            ["no", "know"],
            ["by", "buy", "bye"],
            ["see", "sea"],
            ["be", "bee"],
            ["so", "sew", "sow"],
            ["than", "then"],
            ["are", "our"],
            ["for", "four", "fore"],
            ["one", "won"],
            ["sense", "cents", "scents"],
            ["would", "wood"],
            ["wait", "weight"],
            ["week", "weak"],
            ["piece", "peace"],
            ["break", "brake"],
            ["great", "grate"],
            ["ate", "eight"],
            ["bare", "bear"],
            ["read", "red"],
            ["led", "lead"],
            ["seem", "seam"],
            ["some", "sum"],
            ["son", "sun"],
            ["way", "weigh"],
        ]

        for group in homophoneGroups {
            if group.contains(word) {
                return group.filter { $0 != word }
            }
        }

        return []
    }

    private func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let s1 = Array(s1)
        let s2 = Array(s2)
        let m = s1.count
        let n = s2.count

        if m == 0 { return n }
        if n == 0 { return m }

        var matrix = [[Int]](repeating: [Int](repeating: 0, count: n + 1), count: m + 1)

        for i in 0...m { matrix[i][0] = i }
        for j in 0...n { matrix[0][j] = j }

        for i in 1...m {
            for j in 1...n {
                if s1[i - 1] == s2[j - 1] {
                    matrix[i][j] = matrix[i - 1][j - 1]
                } else {
                    matrix[i][j] = min(
                        matrix[i - 1][j] + 1,     // deletion
                        matrix[i][j - 1] + 1,     // insertion
                        matrix[i - 1][j - 1] + 1  // substitution
                    )
                }
            }
        }

        return matrix[m][n]
    }
}
