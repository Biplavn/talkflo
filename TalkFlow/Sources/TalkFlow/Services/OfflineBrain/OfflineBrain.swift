import Foundation
import NaturalLanguage

/// The OfflineBrain is the central orchestrator that replaces cloud LLM dependency
/// with a fully offline, multi-stage text processing pipeline.
///
/// Pipeline stages (total <250ms):
///   1. Course Correction  (sync, <5ms)  — "scratch that", "actually X"
///   2. Filler Removal      (sync, <5ms)  — "um", "uh", "like", "you know"
///   3. Language Pack        (sync, <10ms) — Phonetic, spelling, homophone corrections
///   4. Grammar & ITN        (sync, <10ms) — Grammar fixes, number/date normalization
///   5. Context Formatting   (sync, <10ms) — App-aware formatting (email/terminal/code)
///   6. ML Enhancement       (async, <200ms) — Optional ML polish (GECToR/MLX/FoundationModels)
///   7. Learned Corrections  (sync, <5ms)  — Speaker vocabulary, n-gram, correction history
public actor OfflineBrain {

    public static let shared = OfflineBrain()

    // MARK: - Existing components (reuse)
    private let courseCorrector = LLMEnhancer.shared
    private let textEnhancer = SmartTextEnhancer.shared
    private let grammarEngine = GrammarEngine.shared
    private let fillerRemover = FillerRemover.shared
    private let correctionPipeline = CorrectionPipeline.shared
    private let contextEngine = ContextEngine.shared
    private let contextFormatter = ContextFormatter.shared
    private let confidenceScorer = ConfidenceScorer.shared
    private let learningSystem = LearningSystem.shared
    private let speakerProfile = SpeakerProfile.shared

    // MARK: - New components
    private let languagePackManager = LanguagePackManager.shared
    private var mlEnhancer: MLTextEnhancer?

    // MARK: - Configuration
    public var enableMLEnhancement: Bool = true
    public var enableLanguagePack: Bool = true
    public var enableLearning: Bool = true

    /// Sync ML enhancement flag from user settings.
    /// When disabled, Stage 6 (ML text enhancement) is skipped but all other stages still run.
    public func setMLEnhancement(_ enabled: Bool) {
        enableMLEnhancement = enabled
    }

    // MARK: - Diagnostics
    private var lastPipelineLatency: TimeInterval = 0
    public var diagnosticsEnabled: Bool = true

    // Tracks whether ML enhancer initialization is complete
    private var mlEnhancerReady = false
    private var mlEnhancerInitTask: Task<Void, Never>?

    private init() {}

    /// Ensure mlEnhancer is initialized before use
    private func ensureMLEnhancerReady() async {
        guard !mlEnhancerReady else { return }

        if mlEnhancerInitTask == nil {
            mlEnhancerInitTask = Task {
                await self.initializeMLEnhancer()
            }
        }

        if let task = mlEnhancerInitTask {
            await task.value  // Wait for init to complete
        }
    }

    private func initializeMLEnhancer() async {
        mlEnhancer = MLTextEnhancer()
        await mlEnhancer?.initialize()
        mlEnhancerReady = true
        let tier = await mlEnhancer?.currentTier.rawValue ?? "none"
        log("ML enhancer initialized: tier=\(tier)")
    }

    // MARK: - Main Processing Entry Point

    /// Process raw transcription text through the full offline pipeline.
    /// - Parameters:
    ///   - rawText: Raw text from WhisperKit transcription
    ///   - isFinal: Whether this is the final transcription (enables ML enhancement)
    ///   - appContext: Current app context for formatting decisions
    ///   - enhancementLevel: User's chosen enhancement level
    ///   - customDictionary: User's custom terms/vocabulary
    ///   - language: Active language code (e.g. "en", "hi", "fr")
    ///   - transcriptionMode: Current transcription mode (native/translation/codeSwitch)
    /// - Returns: Processed, cleaned text ready for insertion
    func process(
        _ rawText: String,
        isFinal: Bool,
        appContext: AppContext?,
        enhancementLevel: String = "balanced",
        customDictionary: [String] = [],
        language: String = "en",
        transcriptionMode: TranscriptionMode = .native
    ) async -> ProcessingResult {
        let pipelineStart = Date()
        var text = rawText
        var stages: [StageResult] = []

        // For "auto" mode, detect language from text before applying language-specific corrections.
        // NLLanguageRecognizer gives us the dominant language of the text.
        let effectiveLanguage: String
        if language == "auto" {
            let recognizer = NLLanguageRecognizer()
            recognizer.processString(text)
            effectiveLanguage = recognizer.dominantLanguage?.rawValue ?? "en"
        } else {
            effectiveLanguage = language
        }
        let isEnglish = effectiveLanguage.hasPrefix("en")

        // === Stage 1: Course Correction (English-specific patterns) ===
        let stage1Start = Date()
        if isEnglish {
            let courseCorrected = courseCorrector.instantCourseCorrection(text)
            if courseCorrected != text {
                stages.append(StageResult(stage: .courseCorrection, input: text, output: courseCorrected))
                text = courseCorrected
            }
        }
        let stage1ms = Date().timeIntervalSince(stage1Start) * 1000

        // === Stage 2: Filler Removal (language-aware) ===
        let stage2Start = Date()
        let fillerRemoved = await fillerRemover.removeFillers(text)
        if fillerRemoved != text {
            stages.append(StageResult(stage: .fillerRemoval, input: text, output: fillerRemoved))
            text = fillerRemoved
        }
        let stage2ms = Date().timeIntervalSince(stage2Start) * 1000

        // === Stage 3: Language Pack Corrections ===
        var stage3ms: Double = 0
        if enableLanguagePack {
            let stage3Start = Date()
            // Use language-specific pack instead of just the active pack
            var pack: (any LanguagePackProtocol)? = await languagePackManager.getPackForLanguage(language)
            if pack == nil {
                pack = await languagePackManager.activePack
            }
            if let pack = pack {
                let packCorrected = await pack.applyCorrections(text)
                if packCorrected != text {
                    stages.append(StageResult(stage: .languagePack, input: text, output: packCorrected))
                    text = packCorrected
                }
            }
            stage3ms = Date().timeIntervalSince(stage3Start) * 1000
        }

        // Stages 3.5 (Translation) and 3.6 (Code-Switch) are handled at the
        // TranscriptionEngine level before reaching OfflineBrain — pass-through here.

        // === Stage 4: Grammar & Normalization ===
        let stage4Start = Date()
        if isEnglish {
            // English grammar rules only apply to English text
            let grammarFixed = await grammarEngine.correctGrammar(text)
            if grammarFixed != text {
                stages.append(StageResult(stage: .grammar, input: text, output: grammarFixed))
                text = grammarFixed
            }
        }
        // Apply ITN from language-specific pack
        if enableLanguagePack {
            var itnPack: (any LanguagePackProtocol)? = await languagePackManager.getPackForLanguage(language)
            if itnPack == nil {
                itnPack = await languagePackManager.activePack
            }
            if let pack = itnPack {
                let itnApplied = await pack.applyITN(text)
                if itnApplied != text {
                    stages.append(StageResult(stage: .normalization, input: text, output: itnApplied))
                    text = itnApplied
                }
            }
        }
        let stage4ms = Date().timeIntervalSince(stage4Start) * 1000

        // === Stage 5: Context-Aware Formatting ===
        let stage5Start = Date()
        if let ctx = appContext, isEnglish {
            // Context formatting (terminal/email/code) only for English text
            let formatted = await contextFormatter.format(text: text, for: ctx)
            if formatted != text {
                stages.append(StageResult(stage: .contextFormatting, input: text, output: formatted))
                text = formatted
            }
        }
        let stage5ms = Date().timeIntervalSince(stage5Start) * 1000

        // === Stage 6: ML Enhancement (final pass, English only for now) ===
        var stage6ms: Double = 0
        await ensureMLEnhancerReady()
        if isFinal && enableMLEnhancement && isEnglish, let enhancer = mlEnhancer {
            let stage6Start = Date()
            let enhanced = await enhancer.enhance(
                text: text,
                appContext: appContext,
                customDictionary: customDictionary,
                enhancementLevel: enhancementLevel
            )
            if let enhanced = enhanced, enhanced != text {
                stages.append(StageResult(stage: .mlEnhancement, input: text, output: enhanced))
                text = enhanced
            }
            stage6ms = Date().timeIntervalSince(stage6Start) * 1000
        }

        // === Stage 7: Learned Corrections (all languages) ===
        var stage7ms: Double = 0
        if enableLearning {
            let stage7Start = Date()
            if let correction = await learningSystem.getCorrection(for: text) {
                stages.append(StageResult(stage: .learnedCorrections, input: text, output: correction))
                text = correction
            }
            let vocabBoost = await speakerProfile.getVocabularyBoost()
            if !vocabBoost.isEmpty {
                let vocabApplied = applyVocabularyCorrections(text, vocabulary: vocabBoost)
                if vocabApplied != text {
                    stages.append(StageResult(stage: .learnedCorrections, input: text, output: vocabApplied))
                    text = vocabApplied
                }
            }
            stage7ms = Date().timeIntervalSince(stage7Start) * 1000
        }

        // === Pipeline Complete ===
        let totalMs = Date().timeIntervalSince(pipelineStart) * 1000
        lastPipelineLatency = totalMs

        if diagnosticsEnabled {
            log("Pipeline \(isFinal ? "FINAL" : "INTERIM") [mode=\(transcriptionMode.rawValue), lang=\(language)]: " +
                "\(String(format: "%.1f", totalMs))ms total " +
                "[S1:\(String(format: "%.1f", stage1ms)) " +
                "S2:\(String(format: "%.1f", stage2ms)) " +
                "S3:\(String(format: "%.1f", stage3ms)) " +
                "S4:\(String(format: "%.1f", stage4ms)) " +
                "S5:\(String(format: "%.1f", stage5ms)) " +
                "S6:\(String(format: "%.1f", stage6ms)) " +
                "S7:\(String(format: "%.1f", stage7ms))]")
            log("Pipeline: '\(rawText.prefix(60))' → '\(text.prefix(60))'")
        }

        return ProcessingResult(
            originalText: rawText,
            processedText: text,
            stages: stages,
            totalLatencyMs: totalMs,
            isFinal: isFinal
        )
    }

    // MARK: - Learning Integration

    /// Record a user correction to improve future predictions
    public func recordCorrection(original: String, corrected: String, context: String? = nil) async {
        await learningSystem.learnFromCorrection(original: original, corrected: corrected)
        await speakerProfile.recordCorrection(original: original, corrected: corrected, context: context)
        await speakerProfile.addToVocabulary(corrected)
    }

    // MARK: - Session Management

    public func startSession(_ sessionId: UUID) async {
        await speakerProfile.startSession(sessionId)
        await contextEngine.startSession(sessionId)
    }

    public func endSession(_ sessionId: UUID) async {
        await speakerProfile.endSession(sessionId)
        await contextEngine.endSession(sessionId)
    }

    // MARK: - Private Helpers

    /// Apply vocabulary-based corrections (replace misheard words with known vocabulary)
    private func applyVocabularyCorrections(_ text: String, vocabulary: [String]) -> String {
        guard !vocabulary.isEmpty else { return text }

        var words = text.components(separatedBy: " ")

        for (index, word) in words.enumerated() {
            let cleanedWord = word.trimmingCharacters(in: .punctuationCharacters)
            let lowered = cleanedWord.lowercased()
            guard Self.isSafeVocabularyReplacement(original: cleanedWord) else { continue }

            // Check if any vocabulary word is a close match (edit distance ≤ 2)
            for vocabWord in vocabulary {
                let cleanedVocab = vocabWord.trimmingCharacters(in: .punctuationCharacters)
                let distance = editDistance(lowered, cleanedVocab.lowercased())
                let maxDistance = cleanedWord.count >= 7 ? 2 : 1
                if cleanedVocab.lowercased() != lowered &&
                   Self.isSafeVocabularyReplacement(candidate: cleanedVocab) &&
                   distance <= maxDistance {
                    // Replace in-place so subsequent corrections aren't overwritten
                    words[index] = preserveCase(original: word, replacement: cleanedVocab)
                    break
                }
            }
        }

        return words.joined(separator: " ")
    }

    nonisolated static func isSafeVocabularyReplacement(original: String) -> Bool {
        let cleaned = original.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        guard cleaned.count >= 5 else { return false }
        return !commonEnglishWords.contains(cleaned.lowercased())
    }

    nonisolated static func isSafeVocabularyReplacement(candidate: String) -> Bool {
        let cleaned = candidate.trimmingCharacters(in: .punctuationCharacters.union(.whitespacesAndNewlines))
        guard cleaned.count >= 5 else { return false }
        guard cleaned.rangeOfCharacter(from: CharacterSet.letters.inverted) == nil else { return false }
        return !commonEnglishWords.contains(cleaned.lowercased())
    }

    private nonisolated static let commonEnglishWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "but", "by", "can", "do", "for",
        "from", "go", "had", "has", "have", "he", "her", "his", "how", "i", "if",
        "in", "is", "it", "its", "me", "my", "no", "not", "of", "on", "or", "our",
        "she", "so", "that", "the", "their", "them", "then", "there", "this", "to",
        "was", "we", "what", "when", "where", "which", "who", "why", "will", "with",
        "thank", "thanks", "think", "want", "whatever", "you", "your"
    ]

    /// Levenshtein edit distance with O(n) space and early termination at threshold
    private func editDistance(_ a: String, _ b: String, maxDistance: Int = 2) -> Int {
        let a = Array(a)
        let b = Array(b)
        let m = a.count
        let n = b.count

        if m == 0 { return n }
        if n == 0 { return m }
        if abs(m - n) > maxDistance { return maxDistance + 1 }  // early exit

        // Two-row DP: O(n) space instead of O(m*n)
        var prev = Array(0...n)
        var curr = Array(repeating: 0, count: n + 1)

        for i in 1...m {
            curr[0] = i
            var minInRow = curr[0]
            for j in 1...n {
                if a[i - 1] == b[j - 1] {
                    curr[j] = prev[j - 1]
                } else {
                    curr[j] = 1 + min(prev[j], curr[j - 1], prev[j - 1])
                }
                minInRow = min(minInRow, curr[j])
            }
            // Early termination: if minimum in current row exceeds threshold, stop
            if minInRow > maxDistance { return maxDistance + 1 }
            swap(&prev, &curr)
        }
        return prev[n]
    }

    /// Preserve the casing pattern of the original word when replacing
    private func preserveCase(original: String, replacement: String) -> String {
        if original == original.uppercased() {
            return replacement.uppercased()
        } else if original.first?.isUppercase == true {
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        }
        return replacement
    }

    private func log(_ message: @autoclosure () -> String) {}

    // MARK: - Types

    public struct ProcessingResult: Sendable {
        public let originalText: String
        public let processedText: String
        public let stages: [StageResult]
        public let totalLatencyMs: Double
        public let isFinal: Bool
    }

    public struct StageResult: Sendable {
        public let stage: PipelineStage
        public let input: String
        public let output: String
    }

    public enum PipelineStage: String, Sendable {
        case courseCorrection = "CourseCorrection"
        case fillerRemoval = "FillerRemoval"
        case languagePack = "LanguagePack"
        case translation = "Translation"
        case codeSwitch = "CodeSwitch"
        case grammar = "Grammar"
        case normalization = "Normalization"
        case contextFormatting = "ContextFormatting"
        case mlEnhancement = "MLEnhancement"
        case learnedCorrections = "LearnedCorrections"
    }
}
