@preconcurrency import AVFoundation
import Accelerate

@MainActor
class AudioEngine: ObservableObject {
    private var audioEngine: AVAudioEngine?
    private let targetFormat: AVAudioFormat

    @Published var isRecording = false
    @Published var audioLevel: Float = 0.0
    @Published var errorMessage: String?
    @Published var isSpeechDetected = false
    @Published var speechProbability: Float = 0.0  // 0-1 probability of speech

    // Callback receives raw float samples (16kHz mono)
    var audioCallback: (@Sendable ([Float]) -> Void)?

    // Enhanced Voice Activity Detection settings
    private let speechThreshold: Float = 0.012   // RMS threshold for speech detection (lowered for quiet speakers)
    private let silenceThreshold: Float = 0.003   // RMS threshold for silence (lowered)
    private var consecutiveSilenceFrames = 0
    private let silenceFramesForPause = 20  // ~200ms of silence before considering paused

    // Spectral VAD state
    // recentRMSValues removed (was dead code — never populated)
    private var ambientNoiseLevel: Float = 0.0    // Estimated ambient noise floor
    private var noiseFloorSamples: Int = 0
    private let noiseFloorCalibrationFrames = 50  // ~500ms of calibration at start

    // Audio level smoothing for better UI
    private var smoothedLevel: Float = 0.0
    private let smoothingFactor: Float = 0.3

    // Noise gate settings
    private let noiseGateThresholdMultiplier: Float = 2.5  // Gate opens at 2.5x ambient noise
    private let noiseGateAttackFrames = 2    // Frames to open gate
    private let noiseGateReleaseFrames = 8   // Frames to close gate
    private var noiseGateOpen = false
    private var gateFrameCounter = 0

    init() {
        // WhisperKit expects 16kHz mono
        self.targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false)!
    }

    nonisolated func requestPermission() async -> Bool {
        return await withCheckedContinuation { continuation in
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                print("Microphone Permission Granted: \(granted)")
                continuation.resume(returning: granted)
            }
        }
    }

    func start() throws {
        print("AudioEngine: Starting with enhanced audio processing...")
        errorMessage = nil
        consecutiveSilenceFrames = 0
        smoothedLevel = 0.0
        ambientNoiseLevel = 0.0
        noiseFloorSamples = 0
        noiseGateOpen = false
        gateFrameCounter = 0

        let engine = AVAudioEngine()
        self.audioEngine = engine

        let inputNode = engine.inputNode
        let inputFormat = inputNode.outputFormat(forBus: 0)
        print("AudioEngine: Input Format: \(inputFormat)")

        guard inputFormat.sampleRate > 0 else {
            throw AudioEngineError.invalidInputFormat
        }

        // Prepare converter
        guard let converter = AVAudioConverter(from: inputFormat, to: targetFormat) else {
            throw AudioEngineError.converterCreationFailed
        }

        // Capture for closure
        let targetFmt = self.targetFormat
        // Capture weakSelf for callback access — allows callback to be changed after start()
        // (previously captured by value, so changes after start() were ignored)
        let speechThresh = self.speechThreshold
        let silenceThresh = self.silenceThreshold
        let silenceLimit = self.silenceFramesForPause
        let noiseGateMultiplier = self.noiseGateThresholdMultiplier
        let calibrationFrames = self.noiseFloorCalibrationFrames
        let gateAttack = self.noiseGateAttackFrames
        let gateRelease = self.noiseGateReleaseFrames

        inputNode.removeTap(onBus: 0)

        // Create a weak reference for audio level updates
        weak let weakSelf = self

        // High-pass filter state persists across tap callbacks to avoid discontinuities
        var hpfPrevInput: Float = 0
        var hpfPrevOutput: Float = 0

        // Use smaller buffer for faster response (512 samples ≈ 10.7ms at 48kHz)
        inputNode.installTap(onBus: 0, bufferSize: 512, format: inputFormat) { buffer, _ in
            guard let channelData = buffer.floatChannelData?[0] else { return }
            let frameLength = Int(buffer.frameLength)
            guard frameLength > 0 else { return }

            // ==========================================
            // STEP 1: Fast RMS calculation using Accelerate
            // ==========================================
            var meanSquare: Float = 0
            vDSP_measqv(channelData, 1, &meanSquare, vDSP_Length(frameLength))
            let rms = sqrt(meanSquare)

            // ==========================================
            // STEP 2: Adaptive noise floor estimation
            // ==========================================
            // During first ~500ms, calibrate the ambient noise level
            let currentNoiseFloorSamples = weakSelf?.noiseFloorSamples ?? 0
            let currentAmbientNoise = weakSelf?.ambientNoiseLevel ?? 0
            var adaptiveThreshold = speechThresh

            if currentNoiseFloorSamples < calibrationFrames {
                // Calibration phase: accumulate noise floor estimate
                let newAmbient = (currentAmbientNoise * Float(currentNoiseFloorSamples) + rms) / Float(currentNoiseFloorSamples + 1)
                DispatchQueue.main.async {
                    weakSelf?.ambientNoiseLevel = newAmbient
                    weakSelf?.noiseFloorSamples = currentNoiseFloorSamples + 1
                }
                adaptiveThreshold = max(speechThresh, newAmbient * noiseGateMultiplier)
            } else {
                // Runtime: adapt threshold based on ambient noise
                adaptiveThreshold = max(speechThresh, currentAmbientNoise * noiseGateMultiplier)

                // Slowly update ambient noise during silence
                let isCurrentlySilent = rms < currentAmbientNoise * 1.5
                if isCurrentlySilent {
                    let decay: Float = 0.995  // Slow decay toward current level
                    DispatchQueue.main.async {
                        weakSelf?.ambientNoiseLevel = currentAmbientNoise * decay + rms * (1.0 - decay)
                    }
                }
            }

            // ==========================================
            // STEP 3: Spectral-enhanced VAD
            // ==========================================
            // Calculate zero-crossing rate (speech has moderate ZCR, noise is random)
            var zeroCrossings = 0
            for i in 1..<frameLength {
                if (channelData[i] >= 0) != (channelData[i-1] >= 0) {
                    zeroCrossings += 1
                }
            }
            let zcr = Float(zeroCrossings) / Float(frameLength)

            // Speech typically has ZCR between 0.02-0.3, pure noise is higher
            let zcrIsSpeechLike = zcr > 0.02 && zcr < 0.35

            // Combine energy + spectral features for speech probability
            let energyScore = min(1.0, max(0, (rms - currentAmbientNoise) / max(adaptiveThreshold, 0.001)))
            let speechProb = zcrIsSpeechLike ? min(1.0, energyScore * 1.2) : energyScore * 0.5

            let isSpeech = rms > adaptiveThreshold && zcrIsSpeechLike
            let isSilence = rms < silenceThresh && !zcrIsSpeechLike

            // ==========================================
            // STEP 4: Noise gate with attack/release
            // ==========================================
            let wasGateOpen = weakSelf?.noiseGateOpen ?? false
            var gateIsOpen = wasGateOpen
            let currentGateCounter = weakSelf?.gateFrameCounter ?? 0

            if isSpeech && !wasGateOpen {
                // Attack: open gate after sustained speech
                let newCounter = currentGateCounter + 1
                if newCounter >= gateAttack {
                    gateIsOpen = true
                }
                DispatchQueue.main.async { weakSelf?.gateFrameCounter = newCounter }
            } else if !isSpeech && wasGateOpen {
                // Release: close gate after sustained silence
                let newCounter = currentGateCounter + 1
                if newCounter >= gateRelease {
                    gateIsOpen = false
                    DispatchQueue.main.async { weakSelf?.gateFrameCounter = 0 }
                } else {
                    DispatchQueue.main.async { weakSelf?.gateFrameCounter = newCounter }
                }
            } else if isSpeech {
                // Gate already open and speech continues: reset counter
                DispatchQueue.main.async { weakSelf?.gateFrameCounter = 0 }
            } else {
                // !isSpeech && !wasGateOpen: silence with gate closed — reset stale counter
                DispatchQueue.main.async { weakSelf?.gateFrameCounter = 0 }
            }

            // Normalize to 0-1 for display
            let displayLevel = min(1.0, max(0, rms * 20))

            DispatchQueue.main.async {
                let prevSmoothed = weakSelf?.smoothedLevel ?? 0
                let smoothing: Float = 0.3
                weakSelf?.smoothedLevel = smoothing * rms + (1.0 - smoothing) * prevSmoothed
                weakSelf?.audioLevel = displayLevel
                weakSelf?.speechProbability = speechProb
                weakSelf?.noiseGateOpen = gateIsOpen

                if isSpeech {
                    weakSelf?.consecutiveSilenceFrames = 0
                    weakSelf?.isSpeechDetected = true
                } else if isSilence {
                    weakSelf?.consecutiveSilenceFrames += 1
                    if (weakSelf?.consecutiveSilenceFrames ?? 0) > silenceLimit {
                        weakSelf?.isSpeechDetected = false
                    }
                }
            }

            // ==========================================
            // STEP 5: Convert to 16kHz and apply noise gate
            // ==========================================
            let inputFrameCount = buffer.frameLength
            let conversionRatio = targetFmt.sampleRate / inputFormat.sampleRate
            let targetFrameCount = AVAudioFrameCount((Double(inputFrameCount) * conversionRatio).rounded(.up)) + 100

            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFmt, frameCapacity: targetFrameCount) else { return }

            final class ConversionState: @unchecked Sendable {
                var haveData = true
            }
            let state = ConversionState()

            let inputBlock: AVAudioConverterInputBlock = { _, outStatus in
                if state.haveData {
                    state.haveData = false
                    outStatus.pointee = .haveData
                    return buffer
                }
                outStatus.pointee = .noDataNow
                return nil
            }

            var error: NSError? = nil
            converter.convert(to: outputBuffer, error: &error, withInputFrom: inputBlock)

            if error == nil {
                autoreleasepool {
                    if let outChannelData = outputBuffer.floatChannelData {
                        let ptr = outChannelData[0]
                        let count = Int(outputBuffer.frameLength)
                        if count > 0 {
                            var samples = Array(UnsafeBufferPointer(start: ptr, count: count))

                            // Apply noise gate: attenuate audio when gate is closed
                            // This prevents Whisper from hallucinating on background noise
                            if !gateIsOpen {
                                // Soft gate: reduce volume by 20dB instead of hard mute
                                // This preserves some audio context for Whisper
                                let attenuation: Float = 0.1  // -20dB
                                vDSP_vsmul(samples, 1, [attenuation], &samples, 1, vDSP_Length(count))
                            }

                            // Apply simple high-pass filter to remove low-frequency rumble
                            // Single-pole high-pass at ~80Hz (removes HVAC, traffic, etc.)
                            // y[n] = alpha * (y[n-1] + x[n] - x[n-1])
                            let alpha: Float = 0.995  // ~80Hz cutoff at 16kHz
                            for i in 0..<samples.count {
                                let x = samples[i]
                                let y = alpha * (hpfPrevOutput + x - hpfPrevInput)
                                hpfPrevInput = x
                                hpfPrevOutput = y
                                samples[i] = y
                            }

                            weakSelf?.audioCallback?(samples)
                        }
                    }
                }
            }
        }

        engine.prepare()
        try engine.start()
        isRecording = true
        print("AudioEngine: Started recording with optimized settings")
    }

    func stop() {
        if let engine = audioEngine {
            engine.inputNode.removeTap(onBus: 0)
            engine.stop()
        }
        audioEngine = nil
        isRecording = false
        audioLevel = 0.0
        isSpeechDetected = false
        smoothedLevel = 0.0
        consecutiveSilenceFrames = 0
        print("AudioEngine: Stopped recording")
    }
}

enum AudioEngineError: LocalizedError {
    case invalidInputFormat
    case converterCreationFailed

    var errorDescription: String? {
        switch self {
        case .invalidInputFormat: return "Invalid input format (Sample Rate 0)"
        case .converterCreationFailed: return "Failed to create Audio Converter"
        }
    }
}
