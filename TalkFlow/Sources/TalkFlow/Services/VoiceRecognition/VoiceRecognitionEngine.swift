import Foundation
import AVFoundation

/// Best-in-class Voice Recognition Engine
/// Orchestrates all voice recognition subsystems for superior accuracy
public actor VoiceRecognitionEngine {
    public static let shared = VoiceRecognitionEngine()

    // MARK: - Subsystems

    private let acousticProcessor = AcousticProcessor()
    private let speakerProfile = SpeakerProfile.shared
    private let contextEngine = ContextEngine.shared
    private let correctionPipeline = CorrectionPipeline.shared
    private let voiceCommandProcessor = VoiceCommandProcessor.shared
    private let learningSystem = LearningSystem.shared
    private let confidenceScorer = ConfidenceScorer.shared

    // MARK: - State

    private var isProcessing = false
    private var currentSessionId: UUID?
    private var sessionHistory: [TranscriptionSegment] = []
    private var pendingSegments: [TranscriptionSegment] = []

    // MARK: - Configuration

    public struct Configuration: Sendable {
        public var enableVAD: Bool = true
        public var enableNoiseReduction: Bool = true
        public var enableProsodyAnalysis: Bool = true
        public var enableSpeakerAdaptation: Bool = true
        public var enableContextAwareness: Bool = true
        public var enableVoiceCommands: Bool = true
        public var enableContinuousLearning: Bool = true
        public var minConfidenceThreshold: Float = 0.6
        public var enhancementLevel: EnhancementLevel = .balanced

        public enum EnhancementLevel: String, Sendable {
            case minimal     // Fast, basic corrections only
            case balanced    // Good balance of speed and accuracy
            case aggressive  // Maximum accuracy, may have slight delay
            case adaptive    // Automatically adjusts based on context
        }

        public init() {}
    }

    private var config = Configuration()

    // MARK: - Transcription Segment

    public struct TranscriptionSegment: Sendable, Identifiable {
        public var id: UUID
        public let timestamp: Date
        public var rawText: String
        public var enhancedText: String
        public var finalText: String
        public var confidence: Float
        public var isFinal: Bool
        public var isCommand: Bool
        public var commandResult: VoiceCommandResult?
        public var alternatives: [Alternative]
        public var wordTimings: [WordTiming]
        public var prosodyMarkers: [ProsodyMarker]

        public struct Alternative: Sendable {
            public let text: String
            public let confidence: Float
        }

        public struct WordTiming: Sendable {
            public let word: String
            public let startTime: TimeInterval
            public let endTime: TimeInterval
            public let confidence: Float
        }

        public struct ProsodyMarker: Sendable {
            public enum MarkerType: Sendable {
                case pause(duration: TimeInterval)
                case emphasis
                case questionIntonation
                case exclamationIntonation
                case sentenceEnd
                case paragraphBreak
            }
            public let type: MarkerType
            public let position: Int  // Character position
        }

        public init(rawText: String, isFinal: Bool = false) {
            self.id = UUID()
            self.timestamp = Date()
            self.rawText = rawText
            self.enhancedText = rawText
            self.finalText = rawText
            self.confidence = 1.0
            self.isFinal = isFinal
            self.isCommand = false
            self.commandResult = nil
            self.alternatives = []
            self.wordTimings = []
            self.prosodyMarkers = []
        }
    }

    public struct VoiceCommandResult: Sendable {
        public let command: VoiceCommand
        public let executed: Bool
        public let resultText: String?
        public let affectedRange: Range<Int>?
    }

    // MARK: - Public API

    /// Configure the voice recognition engine
    public func configure(_ config: Configuration) {
        self.config = config
    }

    // Track current streaming segment ID so non-final updates reuse the same ID
    private var currentStreamingSegmentId: UUID?

    /// Start a new transcription session
    public func startSession() -> UUID {
        let sessionId = UUID()
        currentSessionId = sessionId
        sessionHistory.removeAll()
        pendingSegments.removeAll()
        currentStreamingSegmentId = nil
        isProcessing = true

        Task {
            await speakerProfile.startSession(sessionId)
            await contextEngine.startSession(sessionId)
        }

        return sessionId
    }

    /// End the current transcription session
    public func endSession() async {
        guard let sessionId = currentSessionId else { return }

        isProcessing = false

        // Finalize any pending segments
        for segment in pendingSegments {
            var finalSegment = segment
            finalSegment.isFinal = true
            sessionHistory.append(finalSegment)
        }
        pendingSegments.removeAll()

        // Save learning data
        await learningSystem.saveSessionData(sessionId: sessionId, segments: sessionHistory)
        await speakerProfile.endSession(sessionId)
        await contextEngine.endSession(sessionId)

        currentSessionId = nil
    }

    /// Process raw transcription from Whisper
    /// This is the main entry point for transcription processing
    public func process(
        rawText: String,
        isFinal: Bool,
        audioFeatures: AudioFeatures? = nil,
        appContext: AppContext? = nil
    ) async -> TranscriptionSegment {
        var segment = TranscriptionSegment(rawText: rawText, isFinal: isFinal)

        // Reuse the same segment ID for streaming (non-final) updates so pendingSegments deduplicates
        if !isFinal {
            if let existingId = currentStreamingSegmentId {
                segment.id = existingId
            } else {
                currentStreamingSegmentId = segment.id
            }
        } else {
            // Final segment: reset streaming ID for next utterance
            currentStreamingSegmentId = nil
        }

        // Step 1: Acoustic analysis (if audio features provided)
        if let features = audioFeatures, config.enableProsodyAnalysis {
            segment.prosodyMarkers = await acousticProcessor.analyzeProsody(features)
        }

        // Step 2: Check for voice commands first
        if config.enableVoiceCommands {
            let commandCheck = await voiceCommandProcessor.checkForCommand(
                text: rawText,
                sessionHistory: sessionHistory
            )

            if let command = commandCheck {
                segment.isCommand = true
                segment.commandResult = await executeCommand(command, segment: segment)

                // If command was executed, return the result
                if let result = segment.commandResult, result.executed {
                    segment.finalText = result.resultText ?? ""
                    return segment
                }
            }
        }

        // Step 3: Get context for enhancement
        let context = await contextEngine.getContext(
            currentText: rawText,
            appContext: appContext,
            sessionHistory: sessionHistory
        )

        // Step 4: Run through correction pipeline
        let correctionResult = await correctionPipeline.process(
            text: rawText,
            context: context,
            speakerProfile: await speakerProfile.getProfile(),
            isFinal: isFinal,
            enhancementLevel: config.enhancementLevel
        )

        segment.enhancedText = correctionResult.correctedText
        segment.confidence = correctionResult.confidence
        segment.alternatives = correctionResult.alternatives.map {
            TranscriptionSegment.Alternative(text: $0.text, confidence: $0.confidence)
        }

        // Step 5: Apply prosody-based punctuation
        if config.enableProsodyAnalysis && !segment.prosodyMarkers.isEmpty {
            segment.enhancedText = applyProsodyPunctuation(
                text: segment.enhancedText,
                markers: segment.prosodyMarkers
            )
        }

        // Step 6: Context-aware formatting
        if config.enableContextAwareness, let appContext = appContext {
            segment.finalText = await contextEngine.formatForContext(
                text: segment.enhancedText,
                appContext: appContext
            )
        } else {
            segment.finalText = segment.enhancedText
        }

        // Step 7: Confidence scoring
        segment.confidence = await confidenceScorer.score(
            segment: segment,
            context: context
        )

        // Step 8: Update session history (cap at 500 to prevent unbounded growth)
        if isFinal {
            sessionHistory.append(segment)
            if sessionHistory.count > 500 {
                sessionHistory.removeFirst(sessionHistory.count - 500)
            }

            // Trigger learning if enabled
            if config.enableContinuousLearning {
                Task {
                    await learningSystem.learnFromSegment(segment, context: context)
                }
            }
        } else {
            // Update pending segments for streaming
            if let index = pendingSegments.firstIndex(where: { $0.id == segment.id }) {
                pendingSegments[index] = segment
            } else {
                pendingSegments.append(segment)
            }
        }

        return segment
    }

    /// Process user correction (for learning)
    public func processUserCorrection(
        originalText: String,
        correctedText: String
    ) async {
        guard config.enableContinuousLearning else { return }

        await learningSystem.learnFromCorrection(
            original: originalText,
            corrected: correctedText
        )

        // Also update speaker profile with vocabulary
        await speakerProfile.addToVocabulary(correctedText)
    }

    /// Get transcription alternatives for uncertain segments
    public func getAlternatives(for segmentId: UUID) async -> [TranscriptionSegment.Alternative] {
        if let segment = sessionHistory.first(where: { $0.id == segmentId }) {
            return segment.alternatives
        }
        return []
    }

    /// Apply a specific alternative
    public func applyAlternative(
        for segmentId: UUID,
        alternativeIndex: Int
    ) async -> String? {
        guard let segmentIndex = sessionHistory.firstIndex(where: { $0.id == segmentId }),
              alternativeIndex < sessionHistory[segmentIndex].alternatives.count else {
            return nil
        }

        let alternative = sessionHistory[segmentIndex].alternatives[alternativeIndex]
        sessionHistory[segmentIndex].finalText = alternative.text

        // Learn from this selection
        if config.enableContinuousLearning {
            await learningSystem.learnFromAlternativeSelection(
                original: sessionHistory[segmentIndex].rawText,
                selected: alternative.text
            )
        }

        return alternative.text
    }

    // MARK: - Private Methods

    private func executeCommand(
        _ command: VoiceCommand,
        segment: TranscriptionSegment
    ) async -> VoiceCommandResult {
        return await voiceCommandProcessor.execute(
            command: command,
            sessionHistory: sessionHistory,
            currentSegment: segment
        )
    }

    private func applyProsodyPunctuation(
        text: String,
        markers: [TranscriptionSegment.ProsodyMarker]
    ) -> String {
        var result = text

        // Apply markers from end to preserve positions
        for marker in markers.sorted(by: { $0.position > $1.position }) {
            guard marker.position < result.count else { continue }

            let index = result.index(result.startIndex, offsetBy: marker.position)

            switch marker.type {
            case .pause(let duration):
                if duration > 1.0 {
                    // Long pause = period
                    result.insert(".", at: index)
                } else if duration > 0.5 {
                    // Medium pause = comma
                    result.insert(",", at: index)
                }
            case .questionIntonation:
                if !result.hasSuffix("?") {
                    result.append("?")
                }
            case .exclamationIntonation:
                if !result.hasSuffix("!") {
                    result.append("!")
                }
            case .sentenceEnd:
                if !result.hasSuffix(".") && !result.hasSuffix("?") && !result.hasSuffix("!") {
                    result.append(".")
                }
            case .paragraphBreak:
                result.insert(contentsOf: "\n\n", at: index)
            case .emphasis:
                // Could apply bold or capitalization if needed
                break
            }
        }

        return result
    }
}

// MARK: - Audio Features

public struct AudioFeatures: Sendable {
    public let samples: [Float]
    public let sampleRate: Int
    public let duration: TimeInterval
    public let rmsLevel: Float
    public let peakLevel: Float
    public let spectralCentroid: Float?
    public let zeroCrossingRate: Float?
    public let pitchEstimate: Float?
    public let voiceActivityProbability: Float

    public init(
        samples: [Float],
        sampleRate: Int,
        duration: TimeInterval,
        rmsLevel: Float,
        peakLevel: Float,
        spectralCentroid: Float? = nil,
        zeroCrossingRate: Float? = nil,
        pitchEstimate: Float? = nil,
        voiceActivityProbability: Float = 1.0
    ) {
        self.samples = samples
        self.sampleRate = sampleRate
        self.duration = duration
        self.rmsLevel = rmsLevel
        self.peakLevel = peakLevel
        self.spectralCentroid = spectralCentroid
        self.zeroCrossingRate = zeroCrossingRate
        self.pitchEstimate = pitchEstimate
        self.voiceActivityProbability = voiceActivityProbability
    }
}
