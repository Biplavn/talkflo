import Foundation

/// Continuous learning system for voice recognition improvement
/// Learns from user corrections and usage patterns
public actor LearningSystem {
    public static let shared = LearningSystem()

    // MARK: - Learning Data Structures

    public struct LearningEntry: Codable, Sendable {
        public let original: String
        public let corrected: String
        public let context: String?
        public let timestamp: Date
        public var occurrences: Int
        public var confidence: Float

        public init(original: String, corrected: String, context: String? = nil) {
            self.original = original
            self.corrected = corrected
            self.context = context
            self.timestamp = Date()
            self.occurrences = 1
            self.confidence = 0.5
        }
    }

    public struct PhraseLearning: Codable, Sendable {
        public let phrase: String
        public var frequency: Int
        public var contexts: [String]
        public let firstSeen: Date
        public var lastSeen: Date

        public init(phrase: String, context: String? = nil) {
            self.phrase = phrase
            self.frequency = 1
            self.contexts = context.map { [$0] } ?? []
            self.firstSeen = Date()
            self.lastSeen = Date()
        }
    }

    public struct NGramModel: Codable, Sendable {
        public var unigrams: [String: Int]
        public var bigrams: [String: [String: Int]]
        public var trigrams: [String: [String: [String: Int]]]

        public init() {
            self.unigrams = [:]
            self.bigrams = [:]
            self.trigrams = [:]
        }

        public mutating func addSequence(_ words: [String]) {
            for word in words {
                unigrams[word, default: 0] += 1
            }

            for i in 0..<max(0, words.count - 1) {
                let w1 = words[i]
                let w2 = words[i + 1]
                bigrams[w1, default: [:]][w2, default: 0] += 1
            }

            for i in 0..<max(0, words.count - 2) {
                let w1 = words[i]
                let w2 = words[i + 1]
                let w3 = words[i + 2]
                trigrams[w1, default: [:]][w2, default: [:]][w3, default: 0] += 1
            }
        }

        public func predict(after words: [String], topK: Int = 5) -> [(String, Float)] {
            var predictions: [String: Float] = [:]

            // Trigram predictions (highest weight)
            if words.count >= 2 {
                let w1 = words[words.count - 2]
                let w2 = words[words.count - 1]
                if let candidates = trigrams[w1]?[w2] {
                    let total = Float(candidates.values.reduce(0, +))
                    for (word, count) in candidates {
                        predictions[word, default: 0] += Float(count) / total * 0.6
                    }
                }
            }

            // Bigram predictions (medium weight)
            if let lastWord = words.last, let candidates = bigrams[lastWord] {
                let total = Float(candidates.values.reduce(0, +))
                for (word, count) in candidates {
                    predictions[word, default: 0] += Float(count) / total * 0.3
                }
            }

            // Unigram predictions (lowest weight)
            let totalUnigrams = Float(unigrams.values.reduce(0, +))
            if totalUnigrams > 0 {
                for (word, count) in unigrams {
                    predictions[word, default: 0] += Float(count) / totalUnigrams * 0.1
                }
            }

            // Sort and return top K
            return predictions
                .sorted { $0.value > $1.value }
                .prefix(topK)
                .map { ($0.key, $0.value) }
        }
    }

    // MARK: - State

    private var corrections: [String: LearningEntry] = [:]
    private var phrases: [String: PhraseLearning] = [:]
    private var ngramModel = NGramModel()
    private var sessionData: [UUID: [VoiceRecognitionEngine.TranscriptionSegment]] = [:]

    // Persistence
    private let storageURL: URL
    private let correctionsFile = "corrections.json"
    private let phrasesFile = "phrases.json"
    private let ngramFile = "ngram_model.json"

    // Learning thresholds
    private let minOccurrencesForAutoCorrect = 3
    private let confidenceThreshold: Float = 0.7

    // MARK: - Initialization

    private init() {
        let appDir = PublicEditionPaths.applicationSupport.appendingPathComponent("learning", isDirectory: true)
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.storageURL = appDir

        // Load existing data
        Task {
            await loadData()
        }
    }

    // MARK: - Public API

    /// Learn from a transcription segment
    public func learnFromSegment(
        _ segment: VoiceRecognitionEngine.TranscriptionSegment,
        context: ContextEngine.EnhancementContext
    ) async {
        let words = segment.finalText.components(separatedBy: .whitespaces)
            .filter { !$0.isEmpty }

        // Update n-gram model
        ngramModel.addSequence(words)

        // Track phrases (2-4 word combinations)
        await trackPhrases(from: segment.finalText, context: context)

        // If there were corrections, learn from them
        if segment.rawText != segment.enhancedText {
            await learnFromCorrection(
                original: segment.rawText,
                corrected: segment.enhancedText
            )
        }
    }

    /// Learn from user correction
    public func learnFromCorrection(original: String, corrected: String) async {
        let key = original.lowercased()

        if var existing = corrections[key] {
            existing.occurrences += 1
            // Increase confidence with each occurrence
            existing.confidence = min(1.0, existing.confidence + 0.1)
            corrections[key] = existing
        } else {
            corrections[key] = LearningEntry(original: original, corrected: corrected)
        }

        // Also learn individual word corrections
        let originalWords = original.lowercased().components(separatedBy: .whitespaces)
        let correctedWords = corrected.lowercased().components(separatedBy: .whitespaces)

        if originalWords.count == correctedWords.count {
            for (orig, corr) in zip(originalWords, correctedWords) where orig != corr {
                if var existing = corrections[orig] {
                    existing.occurrences += 1
                    existing.confidence = min(1.0, existing.confidence + 0.05)
                    corrections[orig] = existing
                } else {
                    corrections[orig] = LearningEntry(original: orig, corrected: corr)
                }
            }
        }

        // Periodically save
        if corrections.count % 10 == 0 {
            await saveData()
        }
    }

    /// Learn from alternative selection
    public func learnFromAlternativeSelection(original: String, selected: String) async {
        // Treat alternative selection as a strong correction signal
        let key = original.lowercased()

        if var existing = corrections[key] {
            existing.occurrences += 2  // Weight alternative selections more
            existing.confidence = min(1.0, existing.confidence + 0.2)
            corrections[key] = existing
        } else {
            var entry = LearningEntry(original: original, corrected: selected)
            entry.confidence = 0.7  // Start with higher confidence
            corrections[key] = entry
        }
    }

    /// Save session data for batch learning
    public func saveSessionData(
        sessionId: UUID,
        segments: [VoiceRecognitionEngine.TranscriptionSegment]
    ) async {
        sessionData[sessionId] = segments

        // Process session for learning
        await processSessionLearning(segments)

        // Save updated data
        await saveData()
    }

    /// Get learned correction for a word/phrase
    public func getCorrection(for text: String) -> String? {
        let key = text.lowercased()

        if let entry = corrections[key],
           entry.occurrences >= minOccurrencesForAutoCorrect,
           entry.confidence >= confidenceThreshold,
           Self.shouldApplyAutoCorrection(original: entry.original, corrected: entry.corrected) {
            return entry.corrected
        }

        return nil
    }

    private nonisolated static func shouldApplyAutoCorrection(original: String, corrected: String) -> Bool {
        let originalWords = original.split { !$0.isLetter && !$0.isNumber }
        let correctedWords = corrected.split { !$0.isLetter && !$0.isNumber }
        guard originalWords.count == 1, correctedWords.count == 1 else { return false }

        let source = String(originalWords[0])
        let replacement = String(correctedWords[0])
        guard source.count >= 5, replacement.count >= 5 else { return false }
        guard !commonEnglishWords.contains(source.lowercased()),
              !commonEnglishWords.contains(replacement.lowercased()) else { return false }
        return true
    }

    private nonisolated static let commonEnglishWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "but", "by", "can", "do", "for",
        "from", "go", "had", "has", "have", "he", "her", "his", "how", "i", "if",
        "in", "is", "it", "its", "me", "my", "no", "not", "of", "on", "or", "our",
        "she", "so", "that", "the", "their", "them", "then", "there", "this", "to",
        "was", "we", "what", "when", "where", "which", "who", "why", "will", "with",
        "thank", "thanks", "think", "want", "whatever", "you", "your"
    ]

    /// Get word predictions based on context
    public func getPredictions(after words: [String], topK: Int = 5) -> [(String, Float)] {
        return ngramModel.predict(after: words, topK: topK)
    }

    /// Get frequently used phrases
    public func getFrequentPhrases(minFrequency: Int = 3, limit: Int = 100) -> [String] {
        return phrases
            .filter { $0.value.frequency >= minFrequency }
            .sorted { $0.value.frequency > $1.value.frequency }
            .prefix(limit)
            .map { $0.key }
    }

    /// Get all learned corrections
    public func getAllCorrections() -> [String: LearningEntry] {
        return corrections
    }

    /// Clear all learning data
    public func clearAllData() async {
        corrections.removeAll()
        phrases.removeAll()
        ngramModel = NGramModel()
        sessionData.removeAll()
        await saveData()
    }

    /// Export learning data for backup
    public func exportData() -> Data? {
        struct ExportData: Codable {
            let corrections: [String: LearningEntry]
            let phrases: [String: PhraseLearning]
            let ngramModel: NGramModel
            let exportDate: Date
        }

        let export = ExportData(
            corrections: corrections,
            phrases: phrases,
            ngramModel: ngramModel,
            exportDate: Date()
        )

        return try? JSONEncoder().encode(export)
    }

    /// Import learning data from backup
    public func importData(_ data: Data) async -> Bool {
        struct ExportData: Codable {
            let corrections: [String: LearningEntry]
            let phrases: [String: PhraseLearning]
            let ngramModel: NGramModel
            let exportDate: Date
        }

        guard let imported = try? JSONDecoder().decode(ExportData.self, from: data) else {
            return false
        }

        // Merge imported data
        for (key, entry) in imported.corrections {
            if let existing = corrections[key] {
                var merged = existing
                merged.occurrences += entry.occurrences
                merged.confidence = max(existing.confidence, entry.confidence)
                corrections[key] = merged
            } else {
                corrections[key] = entry
            }
        }

        for (key, phrase) in imported.phrases {
            if let existing = phrases[key] {
                var merged = existing
                merged.frequency += phrase.frequency
                merged.contexts.append(contentsOf: phrase.contexts)
                merged.lastSeen = max(existing.lastSeen, phrase.lastSeen)
                phrases[key] = merged
            } else {
                phrases[key] = phrase
            }
        }

        // Merge n-gram model
        for (word, count) in imported.ngramModel.unigrams {
            ngramModel.unigrams[word, default: 0] += count
        }
        for (w1, following) in imported.ngramModel.bigrams {
            for (w2, count) in following {
                ngramModel.bigrams[w1, default: [:]][w2, default: 0] += count
            }
        }
        for (w1, following1) in imported.ngramModel.trigrams {
            for (w2, following2) in following1 {
                for (w3, count) in following2 {
                    ngramModel.trigrams[w1, default: [:]][w2, default: [:]][w3, default: 0] += count
                }
            }
        }

        await saveData()
        return true
    }

    // MARK: - Private Methods

    private func trackPhrases(from text: String, context: ContextEngine.EnhancementContext) async {
        let words = text.components(separatedBy: .whitespaces)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }

        let contextString = context.domainContext.primaryDomain.rawValue

        // Track 2-word phrases
        for i in 0..<max(0, words.count - 1) {
            let phrase = "\(words[i]) \(words[i + 1])".lowercased()
            updatePhrase(phrase, context: contextString)
        }

        // Track 3-word phrases
        for i in 0..<max(0, words.count - 2) {
            let phrase = "\(words[i]) \(words[i + 1]) \(words[i + 2])".lowercased()
            updatePhrase(phrase, context: contextString)
        }

        // Track 4-word phrases (less common)
        for i in 0..<max(0, words.count - 3) {
            let phrase = "\(words[i]) \(words[i + 1]) \(words[i + 2]) \(words[i + 3])".lowercased()
            updatePhrase(phrase, context: contextString)
        }
    }

    private func updatePhrase(_ phrase: String, context: String) {
        if var existing = phrases[phrase] {
            existing.frequency += 1
            existing.lastSeen = Date()
            if !existing.contexts.contains(context) {
                existing.contexts.append(context)
            }
            phrases[phrase] = existing
        } else {
            phrases[phrase] = PhraseLearning(phrase: phrase, context: context)
        }
    }

    private func processSessionLearning(_ segments: [VoiceRecognitionEngine.TranscriptionSegment]) async {
        // Analyze session for patterns
        let allText = segments.map { $0.finalText }.joined(separator: " ")
        let words = allText.components(separatedBy: .whitespaces).filter { !$0.isEmpty }

        // Update n-gram model with full session
        ngramModel.addSequence(words)

        // Look for correction patterns within session
        for i in 0..<segments.count {
            let segment = segments[i]

            // Check if this segment corrected a previous one
            if segment.rawText != segment.enhancedText {
                // Already learned from individual corrections
                continue
            }

            // Check for "actually X" patterns that indicate correction
            let lowerText = segment.finalText.lowercased()
            if lowerText.hasPrefix("actually") || lowerText.hasPrefix("i mean") {
                // This might be correcting the previous segment
                if i > 0 {
                    let previousFinal = segments[i - 1].finalText
                    let correctionText = segment.finalText
                        .replacingOccurrences(of: "actually ", with: "", options: .caseInsensitive)
                        .replacingOccurrences(of: "i mean ", with: "", options: .caseInsensitive)

                    // Learn this as a correction pattern
                    await learnFromCorrection(original: previousFinal, corrected: correctionText)
                }
            }
        }
    }

    private func loadData() async {
        // Load corrections
        let correctionsURL = storageURL.appendingPathComponent(correctionsFile)
        if let data = try? Data(contentsOf: correctionsURL),
           let loaded = try? JSONDecoder().decode([String: LearningEntry].self, from: data) {
            corrections = loaded
        }

        // Load phrases
        let phrasesURL = storageURL.appendingPathComponent(phrasesFile)
        if let data = try? Data(contentsOf: phrasesURL),
           let loaded = try? JSONDecoder().decode([String: PhraseLearning].self, from: data) {
            phrases = loaded
        }

        // Load n-gram model
        let ngramURL = storageURL.appendingPathComponent(ngramFile)
        if let data = try? Data(contentsOf: ngramURL),
           let loaded = try? JSONDecoder().decode(NGramModel.self, from: data) {
            ngramModel = loaded
        }
    }

    private func saveData() async {
        // Save corrections
        let correctionsURL = storageURL.appendingPathComponent(correctionsFile)
        if let data = try? JSONEncoder().encode(corrections) {
            try? data.write(to: correctionsURL)
        }

        // Save phrases
        let phrasesURL = storageURL.appendingPathComponent(phrasesFile)
        if let data = try? JSONEncoder().encode(phrases) {
            try? data.write(to: phrasesURL)
        }

        // Save n-gram model
        let ngramURL = storageURL.appendingPathComponent(ngramFile)
        if let data = try? JSONEncoder().encode(ngramModel) {
            try? data.write(to: ngramURL)
        }
    }
}
