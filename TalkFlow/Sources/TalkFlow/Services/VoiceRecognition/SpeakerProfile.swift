import Foundation

/// Speaker adaptation and personalization system
/// Learns user's voice characteristics, vocabulary, and speaking patterns
public actor SpeakerProfile {
    public static let shared = SpeakerProfile()

    // MARK: - Profile Data

    public struct Profile: Codable, Sendable {
        public var userId: String
        public var createdAt: Date
        public var updatedAt: Date

        // Voice characteristics
        public var averagePitch: Float?
        public var pitchRange: ClosedRange<Float>?
        public var averageSpeakingRate: Float?  // words per minute
        public var volumeProfile: VolumeProfile?

        // Vocabulary
        public var customVocabulary: Set<String>
        public var frequentPhrases: [String: Int]  // phrase -> count
        public var correctionHistory: [CorrectionEntry]

        // Speaking patterns
        public var commonFillers: [String: Int]
        public var punctuationStyle: PunctuationStyle
        public var formality: FormalityLevel

        // Domain expertise
        public var domains: [Domain: Float]  // domain -> familiarity score

        public struct VolumeProfile: Codable, Sendable {
            public var average: Float
            public var low: Float
            public var high: Float
        }

        public enum PunctuationStyle: String, Codable, Sendable {
            case minimal
            case standard
            case heavy
        }

        public enum FormalityLevel: String, Codable, Sendable {
            case casual
            case neutral
            case formal
        }

        public enum Domain: String, Codable, Sendable, CaseIterable {
            case general
            case technology
            case medical
            case legal
            case scientific
            case business
            case creative
        }

        public struct CorrectionEntry: Codable, Sendable {
            public let original: String
            public let corrected: String
            public let timestamp: Date
            public let context: String?
        }

        public init(userId: String = UUID().uuidString) {
            self.userId = userId
            self.createdAt = Date()
            self.updatedAt = Date()
            self.customVocabulary = []
            self.frequentPhrases = [:]
            self.correctionHistory = []
            self.commonFillers = [:]
            self.punctuationStyle = .standard
            self.formality = .neutral
            self.domains = [.general: 1.0]
        }
    }

    // MARK: - State

    private var profile: Profile
    private var currentSessionId: UUID?
    private var sessionVocabulary: Set<String> = []
    private var sessionPhrases: [String] = []

    // Persistence
    private let profileURL: URL

    // MARK: - Initialization

    private init() {
        let appDir = PublicEditionPaths.applicationSupport
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.profileURL = appDir.appendingPathComponent("speaker_profile.json")

        // Load existing profile or create new
        if let data = try? Data(contentsOf: profileURL),
           let loaded = try? JSONDecoder().decode(Profile.self, from: data) {
            self.profile = loaded
        } else {
            self.profile = Profile()
        }
    }

    // MARK: - Public API

    /// Get the current speaker profile
    public func getProfile() -> Profile {
        return profile
    }

    /// Start a new session
    public func startSession(_ sessionId: UUID) {
        currentSessionId = sessionId
        sessionVocabulary.removeAll()
        sessionPhrases.removeAll()
    }

    /// End the current session
    public func endSession(_ sessionId: UUID) {
        guard currentSessionId == sessionId else { return }

        // Merge session data into profile (cap at 5000 words to prevent unbounded growth)
        for word in sessionVocabulary {
            if profile.customVocabulary.count < 5000 {
                profile.customVocabulary.insert(word)
            }
        }

        // Update frequent phrases
        for phrase in sessionPhrases {
            let normalized = phrase.lowercased()
            profile.frequentPhrases[normalized, default: 0] += 1
        }

        // Prune infrequent phrases (keep top 500)
        if profile.frequentPhrases.count > 500 {
            let sorted = profile.frequentPhrases.sorted { $0.value > $1.value }
            var pruned: [String: Int] = [:]
            for (key, value) in sorted.prefix(500) {
                pruned[key] = value
            }
            profile.frequentPhrases = pruned
        }

        profile.updatedAt = Date()
        saveProfile()

        currentSessionId = nil
    }

    /// Add words to custom vocabulary
    public func addToVocabulary(_ text: String) {
        let words = extractWords(from: text)

        for word in words {
            guard Self.isSafeVocabularyTerm(word),
                  isLikelyProperNoun(word) || isTechnicalTerm(word) else {
                continue
            }

            // Add only durable custom terms to session vocabulary. Common
            // dictation words should never become correction candidates.
            sessionVocabulary.insert(word)
            if profile.customVocabulary.count < 5000 {
                profile.customVocabulary.insert(word)
            }
        }

        // Extract phrases (2-4 word combinations), cap at 2000 to prevent unbounded growth
        let phrases = extractPhrases(from: text)
        let remaining = max(0, 2000 - sessionPhrases.count)
        if remaining > 0 {
            sessionPhrases.append(contentsOf: phrases.prefix(remaining))
        }
    }

    /// Record a correction for learning
    public func recordCorrection(original: String, corrected: String, context: String? = nil) {
        let entry = Profile.CorrectionEntry(
            original: original,
            corrected: corrected,
            timestamp: Date(),
            context: context
        )
        profile.correctionHistory.append(entry)

        // Keep only recent corrections (last 1000)
        if profile.correctionHistory.count > 1000 {
            profile.correctionHistory = Array(profile.correctionHistory.suffix(1000))
        }

        // Extract vocabulary from corrected text
        addToVocabulary(corrected)
    }

    /// Update voice characteristics
    public func updateVoiceCharacteristics(pitch: Float?, volume: Float?, speakingRate: Float?) {
        if let pitch = pitch {
            if let existing = profile.averagePitch {
                // Exponential moving average
                profile.averagePitch = 0.9 * existing + 0.1 * pitch
            } else {
                profile.averagePitch = pitch
            }
        }

        if let rate = speakingRate {
            if let existing = profile.averageSpeakingRate {
                profile.averageSpeakingRate = 0.9 * existing + 0.1 * rate
            } else {
                profile.averageSpeakingRate = rate
            }
        }
    }

    /// Update domain expertise
    public func updateDomain(_ domain: Profile.Domain, increment: Float = 0.1) {
        let current = profile.domains[domain] ?? 0
        profile.domains[domain] = min(1.0, current + increment)
    }

    /// Check if a word is in custom vocabulary
    public func isInVocabulary(_ word: String) -> Bool {
        return profile.customVocabulary.contains(word) ||
               profile.customVocabulary.contains(word.lowercased()) ||
               profile.customVocabulary.contains(word.capitalized)
    }

    /// Get suggested corrections based on history
    public func getSuggestedCorrection(for text: String) -> String? {
        let normalized = text.lowercased()

        // Check correction history
        for entry in profile.correctionHistory.reversed() {
            if entry.original.lowercased() == normalized {
                return entry.corrected
            }
        }

        return nil
    }

    /// Get vocabulary boost words for transcription
    public func getVocabularyBoost() -> [String] {
        // Return custom vocabulary + frequent phrases
        var boost = Array(profile.customVocabulary.filter { Self.isSafeVocabularyTerm($0) })

        // Add top frequent phrases
        let topPhrases = profile.frequentPhrases
            .sorted { $0.value > $1.value }
            .prefix(100)
            .map { $0.key }

        boost.append(contentsOf: topPhrases.filter { Self.isSafePhrase($0) })

        return boost
    }

    /// Get the dominant domain
    public func getDominantDomain() -> Profile.Domain {
        return profile.domains.max(by: { $0.value < $1.value })?.key ?? .general
    }

    // MARK: - Private Methods

    private func extractWords(from text: String) -> [String] {
        let words = text.components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty && $0.count > 2 }
        return words
    }

    private func extractPhrases(from text: String) -> [String] {
        let words = text.components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty }

        var phrases: [String] = []

        // Extract 2-word phrases
        for i in 0..<max(0, words.count - 1) {
            let phrase = "\(words[i]) \(words[i + 1])"
            phrases.append(phrase)
        }

        // Extract 3-word phrases
        for i in 0..<max(0, words.count - 2) {
            let phrase = "\(words[i]) \(words[i + 1]) \(words[i + 2])"
            phrases.append(phrase)
        }

        return phrases
    }

    private func isLikelyProperNoun(_ word: String) -> Bool {
        guard let first = word.first else { return false }

        // Starts with capital and not common word
        if first.isUppercase {
            let common = ["The", "This", "That", "These", "Those", "Here", "There",
                         "What", "When", "Where", "Which", "Who", "How", "Why",
                         "And", "But", "Or", "So", "Because", "If", "Then"]
            return !common.contains(word)
        }

        return false
    }

    private func isTechnicalTerm(_ word: String) -> Bool {
        // Contains mixed case, numbers, or special patterns
        let hasDigits = word.contains(where: { $0.isNumber })
        let hasCamelCase = word.contains(where: { $0.isUppercase }) &&
                          word.contains(where: { $0.isLowercase }) &&
                          word.first?.isLowercase == true
        let hasUnderscore = word.contains("_")
        let hasHyphen = word.contains("-") && word.count > 5

        return hasDigits || hasCamelCase || hasUnderscore || hasHyphen
    }

    nonisolated static func isSafeVocabularyTerm(_ term: String) -> Bool {
        let cleaned = term.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        guard cleaned.count >= 5 else { return false }
        guard cleaned.rangeOfCharacter(from: CharacterSet.letters.inverted) == nil else { return false }
        return !commonEnglishWords.contains(cleaned.lowercased())
    }

    nonisolated static func isSafePhrase(_ phrase: String) -> Bool {
        let words = phrase
            .split { !$0.isLetter && !$0.isNumber }
            .map { String($0).lowercased() }
        guard words.count >= 2, words.count <= 5 else { return false }
        return !words.allSatisfy { commonEnglishWords.contains($0) }
    }

    private nonisolated static let commonEnglishWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "but", "by", "can", "do", "for",
        "from", "go", "had", "has", "have", "he", "her", "his", "how", "i", "if",
        "in", "is", "it", "its", "me", "my", "no", "not", "of", "on", "or", "our",
        "she", "so", "that", "the", "their", "them", "then", "there", "this", "to",
        "was", "we", "what", "when", "where", "which", "who", "why", "will", "with",
        "thank", "thanks", "think", "want", "whatever", "you", "your"
    ]

    /// Save profile synchronously within the actor (no fire-and-forget Task needed —
    /// SpeakerProfile is already an actor, so this runs serialized)
    private func saveProfile() {
        do {
            let data = try JSONEncoder().encode(profile)
            try data.write(to: profileURL, options: .atomic)
        } catch {
            print("Failed to save speaker profile: \(error)")
        }
    }
}
