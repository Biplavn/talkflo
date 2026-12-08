import Foundation
import AppKit

/// Auto-learning dictionary that learns from user corrections
/// Tracks insertions and monitors for manual corrections to learn new words
actor AutoLearningDictionary {
    static let shared = AutoLearningDictionary()

    // MARK: - Types

    /// Represents a tracked insertion that may be corrected
    private struct TrackedInsertion: Sendable {
        let text: String
        let timestamp: Date
        let words: [String]
    }

    /// Represents a correction candidate that needs confirmation
    private struct CorrectionCandidate: Sendable {
        let wrongWord: String
        let correctWord: String
        var count: Int
        var lastSeen: Date
    }

    // MARK: - Properties

    /// Recent insertions tracked for potential corrections (max 10)
    private var recentInsertions: [TrackedInsertion] = []
    private let maxTrackedInsertions = 10

    /// Correction candidates waiting for confirmation threshold
    private var correctionCandidates: [String: CorrectionCandidate] = [:]

    /// Number of times a correction must be seen before auto-adding
    private let confirmationThreshold = 3

    /// Time window (seconds) in which a correction is considered relevant
    private let correctionWindow: TimeInterval = 30

    /// Path to persistent storage for learned corrections
    private let storageKey = "TalkFlowLearnedCorrections"

    // MARK: - Public API

    /// Track text that TalkFlo just inserted
    /// Call this before/after text insertion to monitor for corrections
    func trackInsertion(_ text: String) {
        let words = extractWords(from: text)
        guard !words.isEmpty else { return }

        let insertion = TrackedInsertion(
            text: text,
            timestamp: Date(),
            words: words
        )

        recentInsertions.append(insertion)

        // Keep only recent insertions
        if recentInsertions.count > maxTrackedInsertions {
            recentInsertions.removeFirst()
        }

    }

    /// Check if new clipboard content represents a user correction
    /// Call this when clipboard changes to detect corrections
    func checkForCorrection(_ newText: String) async {
        guard await isAutoLearningEnabled() else { return }

        let newWords = extractWords(from: newText)
        guard !newWords.isEmpty else { return }

        let now = Date()

        // Look through recent insertions for potential matches
        for insertion in recentInsertions {
            // Skip if too old
            guard now.timeIntervalSince(insertion.timestamp) <= correctionWindow else {
                continue
            }

            // Look for single-word corrections using diff
            if let correction = detectSingleWordCorrection(
                original: insertion.words,
                corrected: newWords
            ) {
                // Register the correction candidate
                await registerCorrectionCandidate(
                    wrong: correction.wrong,
                    correct: correction.correct
                )
            }
        }
    }

    /// Manually add a learned correction
    func addLearnedCorrection(wrong: String, correct: String) async {
        let wrongLower = wrong.lowercased()
        let correctLower = correct.lowercased()

        guard wrongLower != correctLower else { return }

        // Add to AppState's custom dictionary
        await MainActor.run {
            if !AppState.shared.settings.customDictionary.contains(correct) {
                AppState.shared.settings.customDictionary.append(correct)
                AppState.shared.saveSettings()
            }
        }

        // Also save the correction mapping for future reference
        saveLearnedCorrection(wrong: wrongLower, correct: correctLower)
    }

    /// Get all learned corrections
    func getLearnedCorrections() -> [String: String] {
        return UserDefaults.standard.dictionary(forKey: storageKey) as? [String: String] ?? [:]
    }

    /// Apply learned corrections to text
    func applyLearnedCorrections(_ text: String) -> String {
        let corrections = getLearnedCorrections()
        guard !corrections.isEmpty else { return text }

        var result = text

        for (wrong, correct) in corrections {
            result = result.replacingOccurrences(
                of: "\\b\(NSRegularExpression.escapedPattern(for: wrong))\\b",
                with: correct,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return result
    }

    // MARK: - Correction Detection

    /// Detect single-word corrections between original and corrected text
    private func detectSingleWordCorrection(
        original: [String],
        corrected: [String]
    ) -> (wrong: String, correct: String)? {
        // Simple case: same length, one word different
        guard original.count == corrected.count else { return nil }

        var differences: [(Int, String, String)] = []

        for i in 0..<original.count {
            if original[i].lowercased() != corrected[i].lowercased() {
                differences.append((i, original[i], corrected[i]))
            }
        }

        // Only handle single-word corrections
        guard differences.count == 1 else { return nil }

        let (_, wrong, correct) = differences[0]

        // Make sure the words are similar (not completely different)
        let similarity = calculateSimilarity(wrong, correct)
        guard similarity > 0.3 else { return nil }

        return (wrong: wrong, correct: correct)
    }

    /// Calculate similarity between two strings (0-1)
    private func calculateSimilarity(_ s1: String, _ s2: String) -> Double {
        let maxLen = max(s1.count, s2.count)
        guard maxLen > 0 else { return 1.0 }

        let distance = levenshteinDistance(s1.lowercased(), s2.lowercased())
        return 1.0 - (Double(distance) / Double(maxLen))
    }

    /// Levenshtein distance calculation
    private func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let s1Chars = Array(s1)
        let s2Chars = Array(s2)
        let m = s1Chars.count
        let n = s2Chars.count

        if m == 0 { return n }
        if n == 0 { return m }

        var previousRow = [Int](0...n)
        var currentRow = [Int](repeating: 0, count: n + 1)

        for i in 1...m {
            currentRow[0] = i
            for j in 1...n {
                let cost = s1Chars[i - 1] == s2Chars[j - 1] ? 0 : 1
                currentRow[j] = min(
                    currentRow[j - 1] + 1,
                    previousRow[j] + 1,
                    previousRow[j - 1] + cost
                )
            }
            swap(&previousRow, &currentRow)
        }
        return previousRow[n]
    }

    /// Register a correction candidate
    private func registerCorrectionCandidate(wrong: String, correct: String) async {
        let key = wrong.lowercased()

        if var candidate = correctionCandidates[key] {
            // Only count if the correction is consistent
            if candidate.correctWord.lowercased() == correct.lowercased() {
                candidate.count += 1
                candidate.lastSeen = Date()
                correctionCandidates[key] = candidate


                // Check if we've reached the threshold
                if candidate.count >= confirmationThreshold {
                    await addLearnedCorrection(wrong: wrong, correct: correct)
                    correctionCandidates.removeValue(forKey: key)
                }
            }
        } else {
            // First time seeing this correction
            correctionCandidates[key] = CorrectionCandidate(
                wrongWord: wrong,
                correctWord: correct,
                count: 1,
                lastSeen: Date()
            )
        }
    }

    // MARK: - Word Extraction

    /// Extract words from text
    private func extractWords(from text: String) -> [String] {
        return text.components(separatedBy: CharacterSet.alphanumerics.inverted)
            .filter { !$0.isEmpty }
    }

    // MARK: - Persistence

    /// Save a learned correction to persistent storage
    private func saveLearnedCorrection(wrong: String, correct: String) {
        var corrections = getLearnedCorrections()
        corrections[wrong] = correct
        UserDefaults.standard.set(corrections, forKey: storageKey)
    }

    // MARK: - Settings

    private func isAutoLearningEnabled() async -> Bool {
        return await MainActor.run { AppState.shared.settings.autoLearningEnabled }
    }
}
