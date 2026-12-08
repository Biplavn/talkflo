import Foundation
import Accelerate

/// Acoustic signal processing for voice recognition
/// Handles VAD, noise reduction, and prosody analysis
public actor AcousticProcessor {

    // MARK: - Configuration

    public struct Configuration: Sendable {
        public var vadThreshold: Float = 0.02
        public var vadSmoothingWindow: Int = 5
        public var noiseFloor: Float = 0.001
        public var pitchMinFreq: Float = 80    // Hz
        public var pitchMaxFreq: Float = 400   // Hz
        public var pauseThreshold: TimeInterval = 0.3
        public var longPauseThreshold: TimeInterval = 1.0

        public init() {}
    }

    private var config = Configuration()

    // MARK: - State

    private var noiseProfile: [Float] = []
    private var vadHistory: [Bool] = []
    private var lastVoiceActivityTime: Date?
    private var currentPauseStart: Date?

    // MARK: - Public API

    public func configure(_ config: Configuration) {
        self.config = config
    }

    /// Analyze audio features for prosody markers
    public func analyzeProsody(_ features: AudioFeatures) -> [VoiceRecognitionEngine.TranscriptionSegment.ProsodyMarker] {
        var markers: [VoiceRecognitionEngine.TranscriptionSegment.ProsodyMarker] = []

        // Detect pauses based on voice activity
        let isVoiceActive = features.voiceActivityProbability > 0.5

        if !isVoiceActive {
            if currentPauseStart == nil {
                currentPauseStart = Date()
            } else if let pauseStart = currentPauseStart {
                let pauseDuration = Date().timeIntervalSince(pauseStart)

                if pauseDuration > config.longPauseThreshold {
                    markers.append(.init(
                        type: .paragraphBreak,
                        position: 0  // Will be adjusted by caller
                    ))
                } else if pauseDuration > config.pauseThreshold {
                    markers.append(.init(
                        type: .pause(duration: pauseDuration),
                        position: 0
                    ))
                }
            }
        } else {
            currentPauseStart = nil
            lastVoiceActivityTime = Date()
        }

        // Detect question intonation (rising pitch at end)
        if let pitch = features.pitchEstimate {
            // Simple heuristic: high pitch at end suggests question
            if pitch > 250 {
                markers.append(.init(type: .questionIntonation, position: 0))
            }
        }

        // Detect emphasis based on volume
        if features.rmsLevel > 0.3 {
            markers.append(.init(type: .emphasis, position: 0))
        }

        return markers
    }

    /// Voice Activity Detection
    public func detectVoiceActivity(_ samples: [Float]) -> Bool {
        guard !samples.isEmpty else { return false }

        // Calculate RMS energy
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))

        let isActive = rms > config.vadThreshold

        // Smooth with history
        vadHistory.append(isActive)
        if vadHistory.count > config.vadSmoothingWindow {
            vadHistory.removeFirst()
        }

        // Return true if majority of recent frames are active
        let activeCount = vadHistory.filter { $0 }.count
        return activeCount > vadHistory.count / 2
    }

    /// Noise reduction using spectral subtraction
    public func reduceNoise(_ samples: [Float], sampleRate: Int) -> [Float] {
        guard samples.count > 0 else { return samples }

        // If no noise profile, learn from low-energy segments
        if noiseProfile.isEmpty {
            var rms: Float = 0
            vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))

            if rms < config.noiseFloor * 10 {
                // This is likely noise, learn it
                updateNoiseProfile(samples)
                return samples
            }
        }

        // Simple noise gate for now
        // Could be enhanced with spectral subtraction
        var output = samples
        let threshold = config.noiseFloor * 5

        for i in 0..<output.count {
            if abs(output[i]) < threshold {
                output[i] = 0
            }
        }

        return output
    }

    /// Estimate pitch using autocorrelation
    public func estimatePitch(_ samples: [Float], sampleRate: Int) -> Float? {
        guard samples.count > 256 else { return nil }

        let minLag = Int(Float(sampleRate) / config.pitchMaxFreq)
        let maxLag = Int(Float(sampleRate) / config.pitchMinFreq)

        guard maxLag < samples.count else { return nil }

        // Autocorrelation
        var maxCorr: Float = 0
        var bestLag = minLag

        for lag in minLag..<min(maxLag, samples.count) {
            var correlation: Float = 0
            for i in 0..<(samples.count - lag) {
                correlation += samples[i] * samples[i + lag]
            }
            correlation /= Float(samples.count - lag)

            if correlation > maxCorr {
                maxCorr = correlation
                bestLag = lag
            }
        }

        // Convert lag to frequency
        let frequency = Float(sampleRate) / Float(bestLag)

        // Validate it's in expected range
        if frequency >= config.pitchMinFreq && frequency <= config.pitchMaxFreq {
            return frequency
        }

        return nil
    }

    /// Calculate spectral centroid (brightness)
    public func calculateSpectralCentroid(_ samples: [Float], sampleRate: Int) -> Float? {
        guard samples.count >= 256 else { return nil }

        // Simplified calculation using zero-crossing rate as proxy
        var zeroCrossings = 0
        for i in 1..<samples.count {
            if (samples[i] >= 0) != (samples[i-1] >= 0) {
                zeroCrossings += 1
            }
        }

        let zcr = Float(zeroCrossings) / Float(samples.count)
        let estimatedCentroid = zcr * Float(sampleRate) / 2.0

        return estimatedCentroid
    }

    /// Calculate zero crossing rate
    public func calculateZeroCrossingRate(_ samples: [Float]) -> Float {
        guard samples.count > 1 else { return 0 }

        var crossings = 0
        for i in 1..<samples.count {
            if (samples[i] >= 0) != (samples[i-1] >= 0) {
                crossings += 1
            }
        }

        return Float(crossings) / Float(samples.count - 1)
    }

    /// Create AudioFeatures from raw samples
    public func extractFeatures(from samples: [Float], sampleRate: Int) -> AudioFeatures {
        // RMS level
        var rms: Float = 0
        vDSP_rmsqv(samples, 1, &rms, vDSP_Length(samples.count))

        // Peak level
        var peak: Float = 0
        vDSP_maxv(samples, 1, &peak, vDSP_Length(samples.count))

        // Voice activity
        let vad = detectVoiceActivity(samples)

        return AudioFeatures(
            samples: samples,
            sampleRate: sampleRate,
            duration: TimeInterval(samples.count) / TimeInterval(sampleRate),
            rmsLevel: rms,
            peakLevel: peak,
            spectralCentroid: calculateSpectralCentroid(samples, sampleRate: sampleRate),
            zeroCrossingRate: calculateZeroCrossingRate(samples),
            pitchEstimate: estimatePitch(samples, sampleRate: sampleRate),
            voiceActivityProbability: vad ? 1.0 : 0.0
        )
    }

    // MARK: - Private Methods

    private func updateNoiseProfile(_ samples: [Float]) {
        if noiseProfile.isEmpty {
            noiseProfile = samples
        } else {
            // Exponential moving average
            let alpha: Float = 0.1
            for i in 0..<min(noiseProfile.count, samples.count) {
                noiseProfile[i] = alpha * samples[i] + (1 - alpha) * noiseProfile[i]
            }
        }
    }
}
