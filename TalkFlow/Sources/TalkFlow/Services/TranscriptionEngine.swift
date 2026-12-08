import Foundation
import AVFoundation
import WhisperKit

// Disabled: legacy diagnostics may contain speech, prompt text or raw samples.
private func txLog(_ message: @autoclosure () -> String) {}

// Thread-safe audio buffer using actor with size limits
private actor AudioBufferActor {
    private var buffer: [Float] = []

    // Max buffer size: 30 seconds at 16kHz = 480,000 samples (~1.9MB)
    private let maxSamples = 480_000

    // Pre-allocate capacity for efficiency
    private let initialCapacity = 160_000  // ~10 seconds

    // Silence tail tracking for VAD-gated buffering
    private var silenceTailSamples: Int = 0

    init() {
        buffer.reserveCapacity(initialCapacity)
    }

    /// Track total samples removed so callers can adjust confirmedSampleCount
    private(set) var totalSamplesRemoved: Int = 0

    func append(_ samples: [Float]) {
        buffer.append(contentsOf: samples)

        // Circular buffer behavior: trim oldest samples if exceeding max
        if buffer.count > maxSamples {
            let overflow = buffer.count - maxSamples
            buffer.removeFirst(overflow)
            totalSamplesRemoved += overflow
        }
    }

    func snapshot() -> (samples: [Float], discarded: Int) { (buffer, totalSamplesRemoved) }

    func getAll() -> [Float] {
        return buffer
    }

    /// Get samples without copying (for read-only operations)
    func getSampleCount() -> Int {
        return buffer.count
    }

    /// Get the last N samples (more efficient for recent audio)
    func getLastSamples(_ count: Int) -> [Float] {
        let actualCount = min(count, buffer.count)
        return Array(buffer.suffix(actualCount))
    }

    /// Check if buffer has enough samples for transcription
    func hasEnoughSamples(minimum: Int = 8000) -> Bool {
        return buffer.count >= minimum
    }

    /// Get RMS audio level for silence detection
    func getRMSLevel(lastSamples: Int = 1600) -> Float {
        let count = min(lastSamples, buffer.count)
        guard count > 0 else { return 0 }

        let samples = buffer.suffix(count)
        var sum: Float = 0
        for sample in samples {
            sum += sample * sample
        }
        return sqrt(sum / Float(count))
    }

    func clear() {
        buffer.removeAll(keepingCapacity: true)
        silenceTailSamples = 0
        totalSamplesRemoved = 0
    }

    // VAD-gated buffering support
    func resetSilenceTail() {
        silenceTailSamples = 0
    }

    func getSilenceTailSamples() -> Int {
        return silenceTailSamples
    }

    func addSilenceTail(_ count: Int) {
        silenceTailSamples += count
    }

    var count: Int {
        buffer.count
    }
}

@MainActor
class TranscriptionEngine: ObservableObject {
    @Published var currentText = ""
    @Published var isModelLoading = false
    @Published var loadingProgress: Double = 0.0
    @Published var loadingMessage = ""
    @Published var isProcessing = false
    @Published var audioLevel: Float = 0.0
    @Published var modelState: ModelState = .notLoaded

    enum ModelState: Equatable {
        case notLoaded
        case downloading
        case loading
        case ready
        case error(String)
    }

    private var whisperKit: WhisperKit?
    private var audioEngine: AVAudioEngine?
    private var isRecording = false
    private var audioBufferActor = AudioBufferActor()
    private var audioInput: AsyncStream<[Float]>.Continuation?
    private var audioDrain: Task<Void, Never>?

    // WhisperKit EnergyVAD for pre-transcription silence filtering
    // Energy threshold lowered from 0.015 to 0.002 — laptop mics and quiet voices
    // produce RMS levels of 0.001-0.01, so the old threshold was rejecting real speech
    private let energyVAD = EnergyVAD(sampleRate: 16000, frameLength: 0.1, frameOverlap: 0.0, energyThreshold: 0.002)

    // Two-stage auto language detection
    private var detectedSessionLanguage: String?

    // Command mode buffer state preservation
    private var savedDictationBuffer: [Float]?
    private var savedDictationConfirmedCount: Int = 0
    private var savedDictationConfirmedText: String = ""

    // Transcription settings
    private var language: String = "en"
    private var task: DecodingTask = .transcribe
    private var isHinglishMode: Bool = false

    // Multi-mode transcription (Native/Translation/CodeSwitch)
    private var currentMode: TranscriptionMode = .native
    private var isCodeSwitchMode: Bool = false
    private var codeSwitchLanguages: (primary: String, secondary: String) = ("en", "hi")
    private var translationTargetLanguage: String = "en"

    // Hinglish romanization prompt - helps Whisper output Roman script for Hindi
    // This prompt guides Whisper to preserve chat-style mixed English/Hindi.
    private let hinglishPrompt = """
    Transcribe exactly what the speaker says in Roman script. Preserve mixed English + Hindi chat wording. Do not translate Hindi into English. Keep English words as English. Write Hindi words as casual Roman Hinglish.
    Examples: "Sure man karta hu call" -> "Sure man. Karta hu call." "Kal meeting hai" -> "Kal meeting hai." "Main abhi aa raha hu" -> "Main abhi aa raha hu."
    """

    // Confirmed text from previous transcription passes (sliding window)
    private var confirmedText: String = ""
    private var confirmedSampleCount: Int = 0
    private var decodedAudio: DictationAudioExtent?

    // Session tracking for learning system
    private var currentSessionId: UUID?

    // Real-time transcription with adaptive intervals
    private var transcriptionTask: Task<Void, Never>?
    private var lastTranscriptionTime: Date = Date()

    // Note: finalization task is tracked by TalkFlowApp (which calls finalizeTranscription)
    private var isTranscribing = false  // Guard against concurrent WhisperKit calls
    private var isReloadingModel = false  // Prevents transcription during model reload
    private var usingANECompute = true
    private var consecutiveEmptyTranscriptionResults = 0
    private var needsComputeFallbackReload = false

    // Diagnostic counters for the audio tap. Surfaced in debug logs / overlays.
    @Published var droppedConversionFrames: Int = 0
    @Published var fallbackResampleCount: Int = 0

    /// Memo of the last intermediate OfflineBrain pass: raw input → cleaned output.
    /// Used by the final pass to avoid stacking enhancement rules on top of an
    /// already-cleaned string (e.g., punctuation getting added twice).
    /// Cleared whenever WhisperKit produces fresh raw text.
    var lastIntermediateRawInput: String?
    var lastIntermediateCleanOutput: String?

    /// Returns the input the final OfflineBrain pass should clean. If
    /// `currentText` is byte-identical to the cached intermediate output,
    /// returns the original raw input instead — feeding the cleaned text back
    /// through the rules can stack effects (e.g. "Hello." → "Hello. .").
    func selectFinalEnhancementInput(currentText: String) -> String {
        if let raw = lastIntermediateRawInput,
           let cached = lastIntermediateCleanOutput,
           currentText == cached {
            return raw
        }
        return currentText
    }

    // Hallucination detection
    private let commonHallucinations: Set<String> = [
        "thanks for watching",
        "thank you for watching",
        "please subscribe",
        "like and subscribe",
        "see you next time",
        "the end",
        "subtitles by",
        "translated by",
        "amara org",
        "sil",
        "foreign",
    ]

    // Adaptive interval settings (balanced for speed vs compute)
    private let minTranscriptionInterval: TimeInterval = 0.3   // Minimum 300ms between transcriptions
    private let maxTranscriptionInterval: TimeInterval = 0.8   // Maximum 800ms
    private let silenceThreshold: Float = 0.001                // RMS level below this = silence (lowered for quiet mics)
    private var consecutiveSilenceFrames = 0
    private let silenceFramesForFlush = 3                      // Flush after 3 silent frames (~300ms)

    // Inline command detection patterns
    private let inlineCommandPatterns = [
        "actually i meant",
        "actually I meant",
        "no wait",
        "scratch that",
        "delete that",
        "no i meant",
        "no I meant",
        "wait no",
        "sorry i meant",
        "sorry I meant"
    ]

    // Published property for inline command callback
    var onInlineCommandDetected: ((String, String) -> Void)?

    init() {
        NSLog("TranscriptionEngine: Initialized with WhisperKit")
    }

    // MARK: - Audio Resampling Fallback

    /// Linear-interpolation resample to 16 kHz mono Float32. Used only when
    /// `AVAudioConverter.convert` fails — it is lower quality than Apple's
    /// converter but lets us preserve the audio rather than dropping it.
    nonisolated static func manualResampleToMono16k(buffer: AVAudioPCMBuffer, sourceRate: Double) -> [Float]? {
        guard sourceRate > 0,
              let channelData = buffer.floatChannelData,
              buffer.format.channelCount > 0 else {
            return nil
        }
        let frameCount = Int(buffer.frameLength)
        guard frameCount > 0 else { return [] }

        let channels = Int(buffer.format.channelCount)
        // Mix down to mono first.
        var mono = [Float](repeating: 0, count: frameCount)
        for ch in 0..<channels {
            let ptr = channelData[ch]
            for i in 0..<frameCount {
                mono[i] += ptr[i]
            }
        }
        if channels > 1 {
            let inv = 1.0 / Float(channels)
            for i in 0..<frameCount { mono[i] *= inv }
        }

        if sourceRate == 16000 { return mono }

        let ratio = sourceRate / 16000.0
        let outCount = Int(Double(frameCount) / ratio)
        guard outCount > 0 else { return [] }
        var out = [Float](repeating: 0, count: outCount)
        for i in 0..<outCount {
            let srcPos = Double(i) * ratio
            let i0 = Int(srcPos)
            let i1 = min(i0 + 1, frameCount - 1)
            let frac = Float(srcPos - Double(i0))
            out[i] = mono[i0] * (1.0 - frac) + mono[i1] * frac
        }
        return out
    }

    // MARK: - Hardware-Aware Model Selection

    /// Recommend the best Whisper model based on the current hardware capability
    nonisolated static func recommendedModel(forLanguage language: String) -> String {
        #if arch(arm64)
        let isAppleSilicon = true
        #else
        let isAppleSilicon = false
        #endif
        return recommendedModel(
            forLanguage: language,
            physicalMemory: ProcessInfo.processInfo.physicalMemory,
            isAppleSilicon: isAppleSilicon
        )
    }

    nonisolated static func recommendedModel(
        forLanguage language: String,
        physicalMemory totalRAM: UInt64,
        isAppleSilicon: Bool
    ) -> String {
        // RAM thresholds for model sizes:
        // tiny:   ~150MB VRAM  — any machine
        // base:   ~300MB VRAM  — any machine
        // small:  ~600MB VRAM  — 8GB+ RAM
        // medium: ~1.5GB VRAM  — 16GB+ RAM
        // large:  ~3GB VRAM    — 32GB+ RAM

        let isEnglishOnly = (language == "en")
        let suffix = isEnglishOnly ? ".en" : ""

        if isAppleSilicon {
            if totalRAM >= 16 * 1024 * 1024 * 1024 { // 16GB+
                return "medium\(suffix)"
            } else if totalRAM >= 8 * 1024 * 1024 * 1024 { // 8GB+
                return "small\(suffix)"
            } else {
                return "base\(suffix)"
            }
        } else {
            // Intel Mac or low-spec — use base for safety
            return "base\(suffix)"
        }
    }

    // MARK: - Model Management

    func loadModel(preferANE: Bool = true, allowDownload: Bool = true) async {
        var modelName = AppState.shared.settings.whisperModel
        let languageCode = AppState.shared.settings.language

        // Set language before loading model
        setLanguage(languageCode)

        // CRITICAL: Configure mode from settings on startup
        // Without this, currentMode stays as hardcoded .native default,
        // and LanguagePackManager.setActivePackForLanguage() is never called on launch.
        let settings = await MainActor.run { AppState.shared.settings }
        configureMode(from: settings)

        // CRITICAL: Force multilingual model if language is not English
        // English-only models (.en) cannot transcribe Hindi/Hinglish
        if languageCode != "en" && modelName.hasSuffix(".en") {
            let multilingualModel = modelName.replacingOccurrences(of: ".en", with: "")
            NSLog("TranscriptionEngine: ⚠️ Language is '%@' but model is English-only. Switching from '%@' to '%@'",
                  languageCode, modelName, multilingualModel)
            modelName = multilingualModel

            // Also update settings so user sees the change
            await MainActor.run {
                AppState.shared.settings.whisperModel = multilingualModel
                AppState.shared.saveSettings()
            }
        }

        await loadModel(named: modelName, preferANE: preferANE, allowDownload: allowDownload)
    }

    func loadModel(named modelName: String, preferANE: Bool = true, allowDownload: Bool = true) async {
        guard !isModelLoading else { return }
        NSLog("TranscriptionEngine: ========== Loading WhisperKit model ==========")
        NSLog("TranscriptionEngine: Requested model: %@", modelName)

        // Double-check: if language is not English, ensure we're not using .en model
        var effectiveModelName = modelName
        if language != "en" && !language.isEmpty && modelName.hasSuffix(".en") {
            effectiveModelName = modelName.replacingOccurrences(of: ".en", with: "")
            NSLog("TranscriptionEngine: ⚠️ Overriding English-only model for language '%@'", language)
        }

        isModelLoading = true
        loadingProgress = 0.0
        loadingMessage = "Initializing..."
        modelState = .downloading

        do {
            // Map settings model name to WhisperKit model variant
            let modelVariant = mapModelName(effectiveModelName)
            NSLog("TranscriptionEngine: Using model variant: %@", modelVariant)

            loadingMessage = "Downloading model (first time only)..."
            NSLog("TranscriptionEngine: Starting WhisperKit initialization...")

            // Initialize WhisperKit with optimized config for Apple Silicon
            NSLog("TranscriptionEngine: Creating WhisperKit instance with ANE optimization...")

            let cachedModelFolder = Self.cachedModelFolder(for: modelVariant)
            if cachedModelFolder == nil && !allowDownload {
                isModelLoading = false
                modelState = .notLoaded
                loadingMessage = "Download the speech model from Settings."
                return
            }
            let config = Self.whisperKitConfig(
                modelVariant: modelVariant,
                vad: energyVAD,
                preferANE: preferANE,
                localModelFolder: cachedModelFolder
            )

            do {
                whisperKit = try await WhisperKit(config)
                usingANECompute = preferANE
            } catch {
                guard preferANE else {
                    NSLog("TranscriptionEngine: CPU/GPU fallback load failed (%@)", error.localizedDescription)
                    modelState = .error(error.localizedDescription)
                    loadingMessage = "Error: \(error.localizedDescription)"
                    isModelLoading = false
                    return
                }
                NSLog("TranscriptionEngine: ANE model load failed (%@). Retrying with CPU/GPU compute.", error.localizedDescription)
                let fallbackConfig = Self.whisperKitConfig(
                    modelVariant: modelVariant,
                    vad: energyVAD,
                    preferANE: false,
                    localModelFolder: cachedModelFolder
                )
                whisperKit = try await WhisperKit(fallbackConfig)
                usingANECompute = false
            }

            if let folder = whisperKit?.modelFolder {
                UserDefaults.standard.set(folder.path, forKey: "LocalModelFolder." + modelVariant)
            }
            NSLog("TranscriptionEngine: WhisperKit instance created")

            loadingProgress = 1.0
            loadingMessage = "Ready"
            modelState = .ready
            isModelLoading = false
            lastLoadedModelName = effectiveModelName
            needsModelReload = false
            consecutiveEmptyTranscriptionResults = 0

            NSLog("TranscriptionEngine: ✓✓✓ WhisperKit model '%@' loaded successfully ✓✓✓", effectiveModelName)

        } catch {
            NSLog("TranscriptionEngine: !!!! ERROR loading model: %@ !!!!", error.localizedDescription)
            NSLog("TranscriptionEngine: Error type: %@", String(describing: type(of: error)))
            modelState = .error(error.localizedDescription)
            loadingMessage = "Error: \(error.localizedDescription)"
            isModelLoading = false
        }
    }

    private nonisolated static func whisperKitConfig(
        modelVariant: String,
        vad: EnergyVAD,
        preferANE: Bool,
        localModelFolder: String? = nil
    ) -> WhisperKitConfig {
        WhisperKitConfig(
                model: modelVariant,
                downloadBase: PublicEditionPaths.modelDownloads,
                modelFolder: localModelFolder,
                tokenizerFolder: PublicEditionPaths.modelDownloads,
                computeOptions: ModelComputeOptions(
                    melCompute: .cpuAndGPU,
                    audioEncoderCompute: preferANE ? .cpuAndNeuralEngine : .cpuAndGPU,
                    textDecoderCompute: preferANE ? .cpuAndNeuralEngine : .cpuAndGPU,
                    prefillCompute: .cpuOnly
                ),
                voiceActivityDetector: vad,
                verbose: false,
                logLevel: .error,
                prewarm: true,
                load: true,
                download: localModelFolder == nil
            )
    }

    /// Reuse a successfully loaded model directly; do not query the model hub on later launches.
    private nonisolated static func cachedModelFolder(for variant: String) -> String? {
        guard let path = UserDefaults.standard.string(forKey: "LocalModelFolder." + variant) else { return nil }
        let folder = URL(fileURLWithPath: path)
        let required = ["AudioEncoder.mlmodelc", "TextDecoder.mlmodelc", "MelSpectrogram.mlmodelc"]
        guard required.allSatisfy({ FileManager.default.fileExists(atPath: folder.appendingPathComponent($0).path) }) else { return nil }
        return path
    }

    private func mapModelName(_ settingsName: String) -> String {
        // Map from settings names to WhisperKit model names
        switch settingsName {
        case "tiny.en":
            return "openai_whisper-tiny.en"
        case "tiny":
            return "openai_whisper-tiny"
        case "base.en":
            return "openai_whisper-base.en"
        case "base":
            return "openai_whisper-base"
        case "small.en":
            return "openai_whisper-small.en"
        case "small":
            return "openai_whisper-small"
        case "medium.en":
            return "openai_whisper-medium.en"
        case "medium":
            return "openai_whisper-medium"
        case "large-v3":
            return "openai_whisper-large-v3"
        case "large-v3-turbo":
            return "openai_whisper-large-v3_turbo"
        case "large-v3-turbo-quantized":
            return "openai_whisper-large-v3_turbo_954MB"
        default:
            return "openai_whisper-base" // Default to multilingual base for auto-detect
        }
    }

    // MARK: - Recording Control

    @discardableResult
    func startRecording() -> Bool {
        txLog("========== startRecording() called ==========")
        NSLog("TranscriptionEngine: ========== startRecording() called ==========")
        NSLog("TranscriptionEngine: modelState = %@", String(describing: modelState))
        NSLog("TranscriptionEngine: whisperKit = %@", whisperKit != nil ? "exists" : "NIL")
        NSLog("TranscriptionEngine: language = '%@', isHinglishMode = %d", language, isHinglishMode ? 1 : 0)

        // Reset session language detection for new dictation session
        detectedSessionLanguage = nil
        NSLog("TranscriptionEngine: settings.language = '%@', settings.model = '%@'",
              AppState.shared.settings.language, AppState.shared.settings.whisperModel)

        // Check for model/language mismatch BEFORE starting
        let currentModel = AppState.shared.settings.whisperModel
        let currentLang = AppState.shared.settings.language
        if currentLang != "en" && currentModel.hasSuffix(".en") {
            NSLog("TranscriptionEngine: ⚠️⚠️⚠️ CRITICAL: Cannot use English-only model '%@' for language '%@'!",
                  currentModel, currentLang)
            AppState.shared.showError("Please switch to a multilingual model (without .en) for non-English languages. Go to Settings > Whisper Model.")
            return false
        }

        guard modelState == .ready else {
            NSLog("TranscriptionEngine: ERROR - Model not ready (state: %@)", String(describing: modelState))
            switch modelState {
            case .downloading:
                AppState.shared.showError("TalkFlo is still downloading the speech model. Please wait for it to finish, then try again.")
            case .loading:
                AppState.shared.showError("TalkFlo is loading the speech model. Please try again in a moment.")
            case .error(let message):
                AppState.shared.showError("Speech model failed to load: \(message)")
            case .notLoaded:
                AppState.shared.showError("Speech model is not loaded yet. Download the speech model in Settings.")
            case .ready:
                break
            }
            return false
        }

        guard whisperKit != nil else {
            NSLog("TranscriptionEngine: ERROR - WhisperKit is nil")
            AppState.shared.showError("Speech model is not available yet. Please wait or restart TalkFlo.")
            return false
        }

        txLog("Guards passed, proceeding to start recording...")
        NSLog("TranscriptionEngine: Guards passed, proceeding to start recording...")

        // Note: cancellation of pending finalization is handled by TalkFlowApp.startDictation()
        // which cancels its own finalizationTask before calling startRecording()

        // Stop any existing recording
        stopRecording()

        // Clear buffers and confirmed text for fresh session
        confirmedText = ""
        confirmedSampleCount = 0
        decodedAudio = nil
        lastIntermediateRawInput = nil
        lastIntermediateCleanOutput = nil

        // Start a new learning session
        let sessionId = UUID()
        currentSessionId = sessionId
        Task {
            await SpeakerProfile.shared.startSession(sessionId)
            await ContextEngine.shared.startSession(sessionId)
        }

        // Late callbacks from an old capture must never reach a new session.
        audioBufferActor = AudioBufferActor()

        // Create audio engine
        let engine = AVAudioEngine()
        self.audioEngine = engine

        let inputNode = engine.inputNode
        let recordingFormat = inputNode.outputFormat(forBus: 0)

        NSLog("TranscriptionEngine: Input format - Sample rate: %.0f Hz, Channels: %d",
              recordingFormat.sampleRate, recordingFormat.channelCount)

        guard recordingFormat.sampleRate > 0 else {
            NSLog("TranscriptionEngine: ERROR - Invalid audio format. Microphone permission may not be granted.")
            AppState.shared.showError("Microphone not available. Check permissions.")
            self.audioEngine = nil
            return false
        }

        // Create format converter to 16kHz mono (what Whisper expects)
        guard let targetFormat = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 16000, channels: 1, interleaved: false),
              let converter = AVAudioConverter(from: recordingFormat, to: targetFormat) else {
            NSLog("TranscriptionEngine: ERROR - Failed to create audio converter")
            AppState.shared.showError("Could not start microphone capture. Please try again.")
            self.audioEngine = nil
            return false
        }

        // Remove any existing tap
        inputNode.removeTap(onBus: 0)

        // Install tap to capture audio
        NSLog("TranscriptionEngine: Installing audio tap...")

        // One serial consumer preserves callback order. Closing the stream on
        // release lets finalization wait for all already captured audio.
        let bufferActor = self.audioBufferActor
        let (stream, input) = AsyncStream<[Float]>.makeStream()
        audioInput = input
        audioDrain = Task.detached(priority: .userInitiated) {
            for await samples in stream {
                await bufferActor.append(samples)
            }
        }

        inputNode.installTap(onBus: 0, bufferSize: 1024, format: recordingFormat) { [weak self] buffer, _ in
            guard let self = self else { return }

            // Calculate audio level for UI
            if let channelData = buffer.floatChannelData?[0] {
                let frameLength = Int(buffer.frameLength)
                if frameLength > 0 {
                    var sum: Float = 0
                    for i in 0..<frameLength {
                        let sample = channelData[i]
                        sum += sample * sample
                    }
                    let rms = sqrt(sum / Float(frameLength))
                    let displayLevel = min(1.0, max(0, rms * 25))

                    DispatchQueue.main.async {
                        self.audioLevel = displayLevel
                    }
                }
            }

            // Convert to 16kHz mono
            let inputFrameCount = buffer.frameLength
            let conversionRatio = 16000.0 / recordingFormat.sampleRate
            let targetFrameCount = AVAudioFrameCount((Double(inputFrameCount) * conversionRatio).rounded(.up)) + 100

            guard let outputBuffer = AVAudioPCMBuffer(pcmFormat: targetFormat, frameCapacity: targetFrameCount) else { return }

            // Use a class wrapper to avoid Swift 6 concurrency issues with captured vars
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

            var error: NSError?
            converter.convert(to: outputBuffer, error: &error, withInputFrom: inputBlock)

            if error == nil, let channelData = outputBuffer.floatChannelData,
               outputBuffer.format.channelCount > 0 {
                let ptr = channelData[0]
                let count = Int(outputBuffer.frameLength)
                if count > 0 {
                    let samples = Array(UnsafeBufferPointer(start: ptr, count: count))

                    // === PHASE 5A: Audio Buffering ===
                    // Buffer all audio — WhisperKit's internal VAD (noSpeechThreshold)
                    // and the EnergyVAD clipTimestamps handle speech/silence filtering.
                    // A hardcoded RMS gate here was dropping real speech when mic levels
                    // are low (e.g., laptop mic, quiet voice, or mic gain set low).
                    input.yield(samples)
                }
            } else {
                // AVAudioConverter failed. Falling through silently here would
                // surface as "missed words" to the user. Try a cheap manual
                // resample so we don't lose the audio entirely, and surface a
                // counter so the issue is visible in diagnostics.
                if let err = error {
                    NSLog("TranscriptionEngine: AVAudioConverter failed (%@) — falling back to manual resample", err.localizedDescription)
                }
                if let fallback = Self.manualResampleToMono16k(buffer: buffer, sourceRate: recordingFormat.sampleRate),
                   !fallback.isEmpty {
                    input.yield(fallback)
                    Task { @MainActor [weak self] in self?.fallbackResampleCount += 1 }
                } else {
                    Task { @MainActor [weak self] in
                        guard let self = self else { return }
                        self.droppedConversionFrames += Int(buffer.frameLength)
                    }
                }
            }
        }

        // Start audio engine
        do {
            NSLog("TranscriptionEngine: Preparing audio engine...")
            engine.prepare()
            NSLog("TranscriptionEngine: Starting audio engine...")
            try engine.start()
            isRecording = true
            isProcessing = true
            currentText = ""
            lastTranscriptionTime = Date()

            txLog("✓✓✓ Recording STARTED successfully! ✓✓✓")
            NSLog("TranscriptionEngine: ✓✓✓ Recording STARTED successfully! ✓✓✓")

            // Start real-time transcription task
            startRealtimeTranscription()
            return true

        } catch {
            NSLog("TranscriptionEngine: ERROR starting audio engine: %@", error.localizedDescription)
            stopRecording()
            AppState.shared.showError("Could not start microphone capture: \(error.localizedDescription)")
            return false
        }
    }

    private func endMicrophoneCapture() {
        if let engine = audioEngine {
            engine.stop()
            engine.inputNode.removeTap(onBus: 0)
        }
        audioEngine = nil
        audioInput?.finish()
        audioInput = nil
        isRecording = false
        audioLevel = 0.0
    }

    func stopRecording() {
        txLog("stopRecording() called - isRecording=\(isRecording), audioEngine=\(audioEngine != nil ? "exists" : "nil")")
        NSLog("TranscriptionEngine: stopRecording() called")

        // Cancel real-time transcription and intermediate LLM tasks
        transcriptionTask?.cancel()
        transcriptionTask = nil

        // End learning session
        if let sessionId = currentSessionId {
            Task {
                await SpeakerProfile.shared.endSession(sessionId)
                await ContextEngine.shared.endSession(sessionId)
            }
            currentSessionId = nil
        }

        endMicrophoneCapture()
        audioDrain?.cancel()
        audioDrain = nil
        isProcessing = false
        // Release saved dictation buffer if command mode was aborted
        savedDictationBuffer = nil
    }

    // MARK: - Real-time Transcription

    private func startRealtimeTranscription() {
        NSLog("TranscriptionEngine: Starting realtime transcription loop with adaptive intervals")
        transcriptionTask = Task { [weak self] in
            var loopCount = 0
            while !Task.isCancelled {
                guard let self = self, self.isRecording else {
                    NSLog("TranscriptionEngine: Realtime loop exiting - not recording or self is nil")
                    break
                }

                loopCount += 1

                // Calculate adaptive interval based on buffer state
                let elapsed = Date().timeIntervalSince(self.lastTranscriptionTime)
                let bufferCount = await self.audioBufferActor.getSampleCount()
                let rmsLevel = await self.audioBufferActor.getRMSLevel()
                let adaptiveInterval = self.calculateAdaptiveInterval(bufferCount: bufferCount, rmsLevel: rmsLevel)

                // Detect silence for early flush
                let isSilent = rmsLevel < self.silenceThreshold
                if isSilent {
                    await MainActor.run {
                        self.consecutiveSilenceFrames += 1
                    }
                } else {
                    await MainActor.run {
                        self.consecutiveSilenceFrames = 0
                    }
                }

                // Transcribe if:
                // 1. Enough time has passed based on adaptive interval, OR
                // 2. Silence detected after speech (flush pending audio), OR
                // 3. Buffer is very full (>50K samples)
                let shouldTranscribe = elapsed >= adaptiveInterval ||
                    (self.consecutiveSilenceFrames >= self.silenceFramesForFlush && bufferCount > 8000) ||
                    bufferCount > 50_000

                guard self.isRecording, !Task.isCancelled else { break }
                if shouldTranscribe && bufferCount >= 8000 {
                    NSLog("TranscriptionEngine: Loop #%d - elapsed=%.2fs, buffer=%d, RMS=%.4f, interval=%.2f",
                          loopCount, elapsed, bufferCount, rmsLevel, adaptiveInterval)
                    let activeSessionId = self.currentSessionId ?? UUID()
                    await self.transcribeCurrentBuffer(isFinal: false, sessionId: activeSessionId)
                    await MainActor.run {
                        self.lastTranscriptionTime = Date()
                        self.consecutiveSilenceFrames = 0
                    }
                }

                // Adaptive sleep: shorter when buffer is building up
                let sleepMs = bufferCount > 16_000 ? 30_000_000 : 50_000_000  // 30-50ms
                try? await Task.sleep(nanoseconds: UInt64(sleepMs))
            }
            NSLog("TranscriptionEngine: Realtime transcription loop ended")
        }
    }

    /// Calculate adaptive transcription interval based on buffer state
    private func calculateAdaptiveInterval(bufferCount: Int, rmsLevel: Float) -> TimeInterval {
        // More samples = shorter interval (transcribe sooner)
        // Reduced frequency saves compute without noticeably affecting responsiveness
        switch bufferCount {
        case 0..<16_000:    // <1 second of audio
            return maxTranscriptionInterval
        case 16_000..<48_000:  // 1-3 seconds
            return 0.5
        default:  // >3 seconds - transcribe soon
            return minTranscriptionInterval
        }
    }

    // MARK: - Hallucination Detection

    /// Detect Whisper hallucinations: repeated phrases, known artifacts, compression anomalies
    private func detectHallucination(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()

        // Skip hallucination check for short text (legitimate short phrases like "hello hello")
        guard trimmed.count >= 20 else { return false }

        // Check against common Whisper hallucinations
        if commonHallucinations.contains(trimmed) {
            NSLog("TranscriptionEngine: Rejected known artifact")
            return true
        }

        // Check for repeated n-grams (3+ word phrase repeated 3+ times — relaxed from 2)
        let words = trimmed.split(separator: " ").map { String($0) }
        if words.count >= 9 {
            for gramSize in 3...min(5, words.count / 3) {
                var ngramCounts: [String: Int] = [:]
                for i in 0...(words.count - gramSize) {
                    let ngram = words[i..<(i + gramSize)].joined(separator: " ")
                    ngramCounts[ngram, default: 0] += 1
                    if let count = ngramCounts[ngram], count >= 3 {
                        NSLog("TranscriptionEngine: Rejected repeated phrase")
                        return true
                    }
                }
            }
        }

        // Check compression ratio: if text is very repetitive relative to unique content
        if words.count > 8 {
            let uniqueWords = Set(words)
            let compressionRatio = Float(words.count) / Float(uniqueWords.count)
            if compressionRatio > 3.5 {
                NSLog("TranscriptionEngine: Rejected unusually repetitive output")
                return true
            }
        }

        // Check for text that's identical to previous transcription (Whisper looping)
        return false
    }

    // MARK: - Dynamic Initial Prompt

    /// Build a context-aware initial prompt to improve Whisper accuracy
    private func transcribeCurrentBuffer(isFinal: Bool, sessionId: UUID, minSamples: Int = 8000) async {
        guard let whisperKit = whisperKit, !isReloadingModel else {
            NSLog("TranscriptionEngine: transcribeCurrentBuffer - whisperKit is nil or model is reloading!")
            return
        }

        guard self.currentSessionId == sessionId else {
            txLog("transcribeCurrentBuffer: session ID changed before processing (\(self.currentSessionId?.uuidString ?? "nil") != \(sessionId.uuidString)); discarding")
            return
        }
        guard !Task.isCancelled else {
            txLog("transcribeCurrentBuffer: Task cancelled before processing; discarding")
            return
        }

        let snapshot = await audioBufferActor.snapshot()
        let samples = snapshot.samples
        let sampleCount = samples.count
        let extent = DictationAudioExtent(sampleCount: sampleCount, discarded: snapshot.discarded)
        if isFinal && extent.canReuse(lastDecoded: decodedAudio, hasText: !currentText.isEmpty) {
            return
        }
        // Preview and final decode the same bounded buffer. The former
        // sliding-window path could overwrite the beginning with a tail-only result.
        let skipWhisperKit = sampleCount < minSamples
        if skipWhisperKit { return }

        do {
            // === WhisperKit Transcription (skipped when using existing intermediate result) ===
            if !skipWhisperKit {
                // CRITICAL: Prevent concurrent WhisperKit transcription calls
                guard !isTranscribing else {
                    txLog("⚠️ SKIPPING transcription - WhisperKit is already busy (isTranscribing=true)")
                    NSLog("TranscriptionEngine: ⚠️ Skipping transcription - WhisperKit is already busy")
                    return
                }
                isTranscribing = true
                txLog("isTranscribing → true (starting WhisperKit transcribe)")
                defer {
                    isTranscribing = false
                    txLog("isTranscribing → false (WhisperKit transcribe finished)")
                    if needsComputeFallbackReload {
                        needsComputeFallbackReload = false
                        Task { @MainActor [weak self] in
                            await self?.reloadModel(preferANE: false)
                        }
                    }
                }

                // === PHASE 1A: EnergyVAD Pre-Filtering ===
                // On final pass, skip VAD entirely — use full buffer to avoid filtering out speech
                var vadClipTimestamps = [Float]()
                var activeSampleCount = sampleCount

                if !isFinal {
                    let activeChunks = energyVAD.calculateActiveChunks(in: samples)

                    if activeChunks.isEmpty {
                        txLog("VAD: No speech detected in buffer (\(sampleCount) samples), skipping")
                        return
                    }

                    // Merge adjacent VAD clips with small gaps (<0.3s / 4800 samples)
                    let mergeGap = 4800  // 0.3s at 16kHz
                    var mergedChunks: [(startIndex: Int, endIndex: Int)] = []
                    for chunk in activeChunks {
                        if let last = mergedChunks.last,
                           chunk.startIndex - last.endIndex < mergeGap {
                            mergedChunks[mergedChunks.count - 1] = (last.startIndex, chunk.endIndex)
                        } else {
                            mergedChunks.append((chunk.startIndex, chunk.endIndex))
                        }
                    }

                    // Skip very short clips (<0.15s)
                    let minClipSamples = 2400
                    mergedChunks = mergedChunks.filter { $0.endIndex - $0.startIndex >= minClipSamples }

                    for chunk in mergedChunks {
                        vadClipTimestamps.append(Float(chunk.startIndex) / 16000.0)
                        vadClipTimestamps.append(Float(chunk.endIndex) / 16000.0)
                    }

                    if vadClipTimestamps.isEmpty {
                        txLog("VAD: All clips too short after merging, using full buffer")
                    }

                    activeSampleCount = mergedChunks.reduce(0) { $0 + ($1.endIndex - $1.startIndex) }
                } else {
                    txLog("VAD: Final pass — skipping VAD, using full buffer (\(sampleCount) samples)")
                }
                txLog("VAD: \(activeSampleCount)/\(sampleCount) active samples")

                // === PHASE 3A: Two-Stage Language Detection ===
                var effectiveLanguage: String? = language.isEmpty ? nil : language
                let isAutoDetect = (effectiveLanguage == nil || effectiveLanguage == "auto")
                if isAutoDetect {
                    if let detected = detectedSessionLanguage {
                        effectiveLanguage = detected
                    } else if sampleCount >= 80_000 {
                        let detectionOptions = DecodingOptions(
                            task: .transcribe, language: nil, sampleLength: 1,
                            usePrefillPrompt: false, detectLanguage: true, suppressBlank: true
                        )
                        if let detectionResults = try? await whisperKit.transcribe(audioArray: samples, decodeOptions: detectionOptions),
                           let detectedLang = detectionResults.first?.language, !detectedLang.isEmpty {
                            detectedSessionLanguage = detectedLang
                            effectiveLanguage = detectedLang
                            txLog("Auto-detect: Detected language = '\(detectedLang)'")
                        } else {
                            effectiveLanguage = "en"
                        }
                    } else {
                        effectiveLanguage = "en"
                    }
                }

                // === DecodingOptions ===
                let options = DecodingOptions(
                    verbose: false,
                    task: task,
                    language: effectiveLanguage,
                    temperature: 0.0,
                    temperatureIncrementOnFallback: 0.2,
                    temperatureFallbackCount: isFinal ? 3 : 0,  // No fallbacks for intermediate (speed > perfection)
                    sampleLength: 224,
                    topK: 5,
                    usePrefillPrompt: true,
                    usePrefillCache: true,
                    detectLanguage: false,
                    skipSpecialTokens: true,
                    withoutTimestamps: false,
                    wordTimestamps: false,
                    clipTimestamps: vadClipTimestamps,
                    // CRITICAL: windowClipTime must be 0.0 when using clipTimestamps!
                    windowClipTime: 0.0,
                    suppressBlank: true,
                    compressionRatioThreshold: 2.8,
                    logProbThreshold: -1.5,
                    firstTokenLogProbThreshold: -2.0,
                    noSpeechThreshold: 0.6
                )

                let results = try await whisperKit.transcribe(audioArray: samples, decodeOptions: options)
                
                guard self.currentSessionId == sessionId else {
                    txLog("transcribeCurrentBuffer: session ID changed during transcribe (\(self.currentSessionId?.uuidString ?? "nil") != \(sessionId.uuidString)); discarding")
                    return
                }
                guard !Task.isCancelled else {
                    txLog("transcribeCurrentBuffer: Task cancelled during transcribe; discarding")
                    return
                }

                NSLog("TranscriptionEngine: Got %d results", results.count)

                if let result = results.first {
                    txLog("RESULT: segments=\(result.segments.count), textLen=\(result.text.count), text='\(result.text.prefix(120))'")
                    for segment in result.segments {
                        txLog("SEGMENT: avgLogprob=\(String(format: "%.3f", segment.avgLogprob)), " +
                              "compressionRatio=\(String(format: "%.2f", segment.compressionRatio)), " +
                              "noSpeechProb=\(String(format: "%.3f", segment.noSpeechProb)), " +
                              "text='\(segment.text.prefix(80))'")
                    }

                    var text = result.text.trimmingCharacters(in: CharacterSet.whitespacesAndNewlines)
                    text = filterSpecialTokens(text)

                    if detectHallucination(text) {
                        NSLog("TranscriptionEngine: Rejected suspected hallucination")
                        return
                    }
                    if text.isEmpty {
                        txLog("Empty result after filtering, skipping update")
                        consecutiveEmptyTranscriptionResults += 1
                        if usingANECompute && consecutiveEmptyTranscriptionResults >= 2 {
                            txLog("Empty ANE results repeated — scheduling CPU/GPU compute fallback reload")
                            needsComputeFallbackReload = true
                        }
                        return
                    }
                    consecutiveEmptyTranscriptionResults = 0

                    // === Mode-specific post-processing ===
                    switch currentMode {
                    case .native:
                        if isHinglishMode {
                            text = romanizeDevanagari(text)
                            text = correctHinglishMishearings(text)
                        }
                    case .translation:
                        if task != .translate && translationTargetLanguage != language {
                            let translated = await TranslationService.shared.translate(
                                text, from: language, to: translationTargetLanguage)
                            if translated != text { text = translated }
                        }
                    case .codeSwitch:
                        let processed = await CodeSwitchProcessor.shared.process(
                            text, primaryLanguage: codeSwitchLanguages.primary,
                            secondaryLanguage: codeSwitchLanguages.secondary)
                        if processed != text { text = processed }
                    }

                    // Update UI immediately
                    await MainActor.run {
                        if !text.isEmpty {
                            self.currentText = text
                            self.decodedAudio = extent
                            // Whisper produced fresh raw text — invalidate the
                            // intermediate-clean memo so the final pass won't
                            // mistakenly reuse a cleaned output for stale audio.
                            self.lastIntermediateRawInput = nil
                            self.lastIntermediateCleanOutput = nil
                        }
                    }

                } else {
                    NSLog("TranscriptionEngine: No results returned")
                }
            } else {
                // skipWhisperKit path: final pass with no new audio
                txLog("Final pass: skipping WhisperKit, using existing intermediate text")
            }

            guard self.currentSessionId == sessionId else {
                txLog("transcribeCurrentBuffer: session ID changed before final enhancement (\(self.currentSessionId?.uuidString ?? "nil") != \(sessionId.uuidString)); discarding")
                return
            }
            guard !Task.isCancelled else {
                txLog("transcribeCurrentBuffer: Task cancelled before final enhancement; discarding")
                return
            }

        } catch {
            NSLog("TranscriptionEngine: Transcription ERROR: %@", error.localizedDescription)
        }
    }

    // MARK: - Hinglish Corrections

    /// Correct common English mishearings when Whisper fails to recognize Hindi
    /// This handles cases like "Bye. Connor, Connor. Welcome." -> "khana kha lete hai"
    private func correctHinglishMishearings(_ text: String) -> String {
        var result = text

        // Common phrase-level mishearings (Whisper maps Hindi sounds to random English words)
        let phraseMishearings: [(String, String)] = [
            // "khana kha lete hai" mishearings
            ("bye.connor, connor.welcome", "khana kha lete hai"),
            ("bye connor connor welcome", "khana kha lete hai"),
            ("bye. connor, connor. welcome", "khana kha lete hai"),
            ("bye connor, connor welcome", "khana kha lete hai"),
            ("by connor connor welcome", "khana kha lete hai"),
            ("bye.connor", "khana kha"),
            ("bye connor", "khana kha"),
            ("connor.welcome", "kha lete hai"),
            ("connor welcome", "kha lete hai"),
            ("connor, connor", "kha kha"),

            // Other common mishearings
            ("gonna gonna", "khana khana"),
            ("gonna cut", "khana kha"),
            ("gonna car", "khana kar"),
            ("cut the high", "kha lete hai"),
            ("cut late high", "kha lete hai"),
            ("take high", "theek hai"),
            ("tick high", "theek hai"),
            ("case a hoe", "kaise ho"),
            ("casey hoe", "kaise ho"),
            ("no mistake", "namaste"),
            ("nama stay", "namaste"),
            ("but archer", "bahut accha"),
            ("boot archer", "bahut accha"),
            ("a char", "accha"),
            ("archer", "accha"),
            ("sugar yeah", "shukriya"),
        ]

        // Apply phrase corrections (case insensitive)
        for (wrong, correct) in phraseMishearings {
            result = result.replacingOccurrences(of: wrong, with: correct, options: .caseInsensitive)
        }

        // Common single word mishearings
        let wordMishearings: [(String, String)] = [
            ("connor", "kha"),
            ("gonna", "khana"),
            ("ghana", "khana"),
            ("welcome", "lete hai"),
            ("bye", "kha"),
            ("high", "hai"),
            ("hoe", "ho"),
            ("hey", "hai"),
            ("car", "kar"),
            ("care", "kar"),
            ("cut", "kha"),
            ("casey", "kaise"),
            ("case", "kaise"),
            ("gear", "kya"),
            ("teak", "theek"),
            ("tick", "theek"),
            ("boot", "bahut"),
            ("bout", "bahut"),
            ("tomb", "tum"),
            ("tom", "tum"),
            ("hom", "hum"),
            ("woe", "woh"),
            ("abbey", "abhi"),
            ("jail", "jao"),
            ("jaw", "jao"),
        ]

        // Apply word corrections using word boundaries
        for (wrong, correct) in wordMishearings {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: wrong))\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: correct
                )
            }
        }

        // Clean up only isolated punctuation artifacts (e.g., stray periods from Whisper)
        // Don't strip ALL punctuation — that destroys sentence structure in English portions
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    // MARK: - Hinglish Romanization

    /// Convert Devanagari script to Roman script (transliteration) for Hinglish output
    private func romanizeDevanagari(_ text: String) -> String {
        // Devanagari to Roman mapping (ITRANS-based transliteration)
        let devanagariToRoman: [Character: String] = [
            // Vowels
            "अ": "a", "आ": "aa", "इ": "i", "ई": "ee", "उ": "u", "ऊ": "oo",
            "ऋ": "ri", "ए": "e", "ऐ": "ai", "ओ": "o", "औ": "au",

            // Vowel marks (matras)
            "ा": "aa", "ि": "i", "ी": "ee", "ु": "u", "ू": "oo",
            "ृ": "ri", "े": "e", "ै": "ai", "ो": "o", "ौ": "au",

            // Consonants
            "क": "k", "ख": "kh", "ग": "g", "घ": "gh", "ङ": "ng",
            "च": "ch", "छ": "chh", "ज": "j", "झ": "jh", "ञ": "ny",
            "ट": "t", "ठ": "th", "ड": "d", "ढ": "dh", "ण": "n",
            "त": "t", "थ": "th", "द": "d", "ध": "dh", "न": "n",
            "प": "p", "फ": "ph", "ब": "b", "भ": "bh", "म": "m",
            "य": "y", "र": "r", "ल": "l", "व": "v",
            "श": "sh", "ष": "sh", "स": "s", "ह": "h",

            // Special characters
            "ं": "n", "ः": "h", "ँ": "n",
            "्": "",  // Halant (virama) - removes inherent 'a'

            // Nukta consonants
            "क़": "q", "ख़": "kh", "ग़": "gh", "ज़": "z", "फ़": "f",

            // Numbers
            "०": "0", "१": "1", "२": "2", "३": "3", "४": "4",
            "५": "5", "६": "6", "७": "7", "८": "8", "९": "9",

            // Punctuation
            "।": ".", "॥": "."
        ]

        var result = ""

        for (index, char) in text.enumerated() {

            if let roman = devanagariToRoman[char] {
                result += roman

                // Check if next character is a vowel mark (matra)
                // If consonant is followed by halant, don't add inherent 'a'
                let nextIndex = text.index(text.startIndex, offsetBy: index + 1, limitedBy: text.endIndex)
                if let nextIdx = nextIndex, nextIdx < text.endIndex {
                    let nextChar = text[nextIdx]
                    // Vowel marks and halant - handled separately
                    let matras: [Character] = ["ा", "ि", "ी", "ु", "ू", "ृ", "े", "ै", "ो", "ौ", "्", "ं", "ः", "ँ"]
                    if !matras.contains(nextChar) && isDevanagariConsonant(char) {
                        // Add inherent 'a' after consonant if not followed by matra
                        result += "a"
                    }
                } else if isDevanagariConsonant(char) {
                    // End of text, add inherent 'a'
                    result += "a"
                }
            } else {
                // Keep non-Devanagari characters as-is (English words, punctuation, etc.)
                result += String(char)
            }
        }

        // Note: Global vowel replacements (aa->a, ee->i, oo->u) removed because they
        // corrupt English words in mixed Hindi-English text (e.g., "flee"->"fli", "good"->"gud").
        // The Devanagari transliteration above already produces reasonable Hinglish output.

        return result
    }

    /// Check if a character is a Devanagari consonant
    private func isDevanagariConsonant(_ char: Character) -> Bool {
        let consonants: [Character] = [
            "क", "ख", "ग", "घ", "ङ",
            "च", "छ", "ज", "झ", "ञ",
            "ट", "ठ", "ड", "ढ", "ण",
            "त", "थ", "द", "ध", "न",
            "प", "फ", "ब", "भ", "म",
            "य", "र", "ल", "व",
            "श", "ष", "स", "ह",
            "क़", "ख़", "ग़", "ज़", "फ़"
        ]
        return consonants.contains(char)
    }

    // MARK: - Special Token Filtering

    /// Filter out Whisper special tokens that appear during silence, noise, or non-speech audio
    private func filterSpecialTokens(_ text: String) -> String {
        // Whisper special tokens to remove - comprehensive list
        let specialTokens = [
            // Foreign language placeholders - CRITICAL for Hinglish
            "(speaking in foreign language)",
            "(speaking foreign language)",
            "(speaks in foreign language)",
            "(speaks foreign language)",
            "[speaking in foreign language]",
            "[foreign language]",
            "(foreign language)",
            "(in foreign language)",
            "(speaking in Hindi)",
            "(speaking Hindi)",
            "(speaks Hindi)",
            "(Hindi)",
            "(non-English speech)",
            "(non-English)",
            "(other language)",

            // Blank/silence tokens
            "[blank_audio]",
            "[BLANK_AUDIO]",
            "(blank_audio)",
            "(BLANK_AUDIO)",
            "[silence]",
            "[SILENCE]",
            "(silence)",

            // Music/noise tokens
            "[music]",
            "[MUSIC]",
            "(music)",
            "[noise]",
            "[NOISE]",
            "(noise)",
            "[background noise]",
            "[static]",

            // Audience tokens
            "[applause]",
            "[APPLAUSE]",
            "[laughter]",
            "[LAUGHTER]",
            "(applause)",
            "(laughter)",

            // Inaudible tokens
            "[inaudible]",
            "[INAUDIBLE]",
            "(inaudible)",
            "[unintelligible]",
            "(unintelligible)",

            // Other tokens
            "[breathing]",
            "[cough]",
            "[sigh]",
            "(breathing)",
            "(cough)",
            "(sigh)",
            "*",  // Sometimes Whisper outputs asterisks for unclear audio

            // Transcription artifacts
            "...",
            "…",
        ]

        var filtered = text

        // Remove special tokens
        for token in specialTokens {
            filtered = filtered.replacingOccurrences(of: token, with: "", options: .caseInsensitive)
        }

        // Use regex to catch variations of foreign language messages
        // Matches: (speaking in X language), (speaks X), [X language], etc.
        let foreignLangPatterns = [
            "\\(speak[^)]*(?:foreign|hindi|indian|other)[^)]*\\)",
            "\\[speak[^\\]]*(?:foreign|hindi|indian|other)[^\\]]*\\]",
            "\\((?:in )?(?:a )?(?:foreign|other|different) (?:language|tongue)[^)]*\\)",
            "\\[(?:in )?(?:a )?(?:foreign|other|different) (?:language|tongue)[^\\]]*\\]",
            "\\(non-?english[^)]*\\)",
            "\\[non-?english[^\\]]*\\]",
        ]

        for pattern in foreignLangPatterns {
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                filtered = regex.stringByReplacingMatches(
                    in: filtered,
                    range: NSRange(filtered.startIndex..., in: filtered),
                    withTemplate: ""
                )
            }
        }

        // Remove repeated punctuation and spaces that might result from filtering
        while filtered.contains("  ") {
            filtered = filtered.replacingOccurrences(of: "  ", with: " ")
        }
        filtered = filtered.trimmingCharacters(in: .whitespacesAndNewlines)

        // If the result is just punctuation or very short garbage, return empty
        let cleanedForCheck = filtered.replacingOccurrences(of: ".", with: "")
            .replacingOccurrences(of: ",", with: "")
            .replacingOccurrences(of: "!", with: "")
            .replacingOccurrences(of: "?", with: "")
            .trimmingCharacters(in: .whitespacesAndNewlines)

        if cleanedForCheck.isEmpty || cleanedForCheck.count < 2 {
            return ""
        }

        return filtered
    }

    // MARK: - Inline Command Detection

    /// Detects inline commands within transcribed text
    /// Returns the command pattern and any correction text that follows
    private func detectInlineCommand(in text: String) -> (command: String, correction: String?)? {
        let lowercasedText = text.lowercased()

        // Check for inline command patterns
        for pattern in inlineCommandPatterns {
            if let range = lowercasedText.range(of: pattern.lowercased()) {
                let command = pattern

                // Extract any correction text after the command
                let afterCommand = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                let correction = afterCommand.isEmpty ? nil : afterCommand

                return (command, correction)
            }
        }

        // Check for auto-correction patterns: "X no Y" or "X actually Y"
        let correctionPatterns = [
            #"(\w+)\s+(?:no|actually)\s+(\w+)$"#,  // "word no correction" at end
            #"(\w+)\s+(?:I mean|i mean)\s+(\w+)$"#  // "word I mean correction" at end
        ]

        for patternStr in correctionPatterns {
            if let regex = try? NSRegularExpression(pattern: patternStr, options: []),
               let match = regex.firstMatch(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let range1 = Range(match.range(at: 1), in: text),
                   let range2 = Range(match.range(at: 2), in: text) {
                    let original = String(text[range1])
                    let correction = String(text[range2])
                    return ("replace \(original) with \(correction)", correction)
                }
            }
        }

        return nil
    }

    /// Handle detected inline command
    private func handleInlineCommand(command: String, correction: String?) {
        NSLog("TranscriptionEngine: Handling inline command")

        // Notify via callback if set
        onInlineCommandDetected?(command, correction ?? "")

        // Handle specific inline commands
        let lowercasedCommand = command.lowercased()

        if lowercasedCommand.contains("scratch that") || lowercasedCommand.contains("delete that") {
            // Remove the command phrase and recent words from currentText
            // Use case-insensitive search on original string to get valid indices
            if let range = currentText.range(of: lowercasedCommand, options: .caseInsensitive) {
                let beforeCommand = currentText[..<range.lowerBound]
                let words = beforeCommand.split(separator: " ")
                if words.count > 3 {
                    // Keep all but last 3 words before "scratch that"
                    let keptWords = words.dropLast(3)
                    currentText = keptWords.joined(separator: " ")
                } else {
                    // Remove everything before the command
                    currentText = ""
                }
            }
        } else if lowercasedCommand.hasPrefix("replace "), let correction = correction {
            // Handle inline replacement "word actually correction"
            let parts = lowercasedCommand.dropFirst("replace ".count).components(separatedBy: " with ")
            if parts.count == 2 {
                let target = parts[0]
                currentText = currentText.replacingOccurrences(of: target, with: correction, options: .caseInsensitive)
            }
        } else if lowercasedCommand.contains("i meant") || lowercasedCommand.contains("no wait") {
            // Remove command phrase and keep correction
            for pattern in inlineCommandPatterns {
                // Use case-insensitive search on original string to get valid indices
                if let range = currentText.range(of: pattern, options: .caseInsensitive) {
                    let beforeCommand = String(currentText[..<range.lowerBound])
                    let afterCorrection = correction ?? ""

                    // Replace last word before command with correction
                    var words = beforeCommand.split(separator: " ").map(String.init)
                    if !words.isEmpty && !afterCorrection.isEmpty {
                        words[words.count - 1] = afterCorrection
                    }
                    currentText = words.joined(separator: " ")
                    break
                }
            }
        }

    }

    // MARK: - Finalization

    func finalizeTranscription() async {
        txLog("finalizeTranscription() called - isTranscribing=\(isTranscribing)")
        NSLog("TranscriptionEngine: finalizeTranscription() called")
        let sessionId = self.currentSessionId ?? UUID()
        var shouldStopRecordingOnExit = true
        defer {
            if shouldStopRecordingOnExit {
                stopRecording()
            }
        }

        // Stop listening immediately. Let an already-running local decode finish
        // against this session, without starting any new intermediate decode.
        endMicrophoneCapture()
        let liveTranscription = transcriptionTask
        transcriptionTask = nil
        defer { liveTranscription?.cancel() }
        await audioDrain?.value

        // Step 2: Wait for any in-flight WhisperKit call to complete.
        // Never force-clear the flag — WhisperKit isn't reentrant and starting a
        // second call before the first returns will crash the decoder.
        if isTranscribing {
            txLog("finalizeTranscription: waiting for in-flight transcription to finish...")
            let waitStart = Date()
            while isTranscribing && !Task.isCancelled && Date().timeIntervalSince(waitStart) < 5.0 {
                try? await Task.sleep(nanoseconds: 10_000_000) // 50ms poll
            }
            if isTranscribing {
                txLog("finalizeTranscription: timed out after 5s — falling back to intermediate text rather than re-entering WhisperKit")
                isProcessing = false
                return
            }
            txLog("finalizeTranscription: in-flight transcription finished OK (\(String(format: "%.1f", Date().timeIntervalSince(waitStart) * 1000))ms)")
        }

        // Check if we were cancelled (e.g. user started new dictation)
        guard !Task.isCancelled else {
            txLog("finalizeTranscription CANCELLED before transcription")
            NSLog("TranscriptionEngine: finalizeTranscription cancelled before transcription")
            stopRecording()
            isProcessing = false
            return
        }

        // Step 3: Save intermediate text as fallback (what user saw in dictation bar)
        let fallbackText = currentText
        isProcessing = true
        txLog("Starting final transcription pass (fallback='\(fallbackText.prefix(60))')...")

        // Step 4: Run final transcription pass (engine still alive, buffer intact)
        await transcribeCurrentBuffer(isFinal: true, sessionId: sessionId, minSamples: 3200)

        // If final pass produced nothing but we had intermediate text, use it
        if currentText.isEmpty && !fallbackText.isEmpty {
            currentText = fallbackText
            txLog("Final pass empty — restored intermediate text as fallback")
        }

        // Step 5: NOW stop recording (engine teardown)
        stopRecording()
        shouldStopRecordingOnExit = false

        // Check cancellation again after transcription
        guard !Task.isCancelled else {
            txLog("finalizeTranscription CANCELLED after transcription")
            NSLog("TranscriptionEngine: finalizeTranscription cancelled after transcription")
            isProcessing = false
            return
        }

        isProcessing = false
        txLog("finalizeTranscription complete - currentText='\(currentText.prefix(100))'")
        txLog("State: isRecording=\(isRecording), isProcessing=\(isProcessing), isTranscribing=\(isTranscribing)")

    }

    func clearText() {
        txLog("clearText() called - resetting all state for next dictation")
        NSLog("TranscriptionEngine: clearText() called")
        currentText = ""

        Task {
            await audioBufferActor.clear()
        }

        isProcessing = false
        txLog("State after clearText: isRecording=\(isRecording), isProcessing=\(isProcessing), isTranscribing=\(isTranscribing)")
    }

    /// Force an immediate transcription of the current audio buffer
    /// Used by command mode to ensure spoken commands are transcribed before extraction
    /// Uses isFinal=true for maximum accuracy on short command phrases
    func forceTranscribeNow() async {
        txLog("forceTranscribeNow() called - forcing immediate transcription")
        let sessionId = self.currentSessionId ?? UUID()

        // Wait for actual speech audio to accumulate in the buffer (max 1.5s)
        let startWait = Date()
        while Date().timeIntervalSince(startWait) < 1.5 {
            let count = await audioBufferActor.getSampleCount()
            let rms = await audioBufferActor.getRMSLevel()
            if count >= 8000 && rms > 0.01 {
                txLog("forceTranscribeNow: buffer ready (\(count) samples, RMS=\(String(format: "%.4f", rms)))")
                break
            }
            try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
        }

        // Wait for any in-flight transcription to finish
        if isTranscribing {
            txLog("forceTranscribeNow: waiting for in-flight transcription...")
            let waitStart = Date()
            while isTranscribing && Date().timeIntervalSince(waitStart) < 2.0 {
                try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
            }
            if isTranscribing {
                txLog("forceTranscribeNow: timed out waiting — keeping current command text rather than re-entering WhisperKit")
                return
            }
        }

        // Use isFinal=true for best accuracy on command phrases
        // Lower min samples to 3200 (0.2s) to capture short commands like "bold"
        await transcribeCurrentBuffer(isFinal: true, sessionId: sessionId, minSamples: 3200)
        txLog("forceTranscribeNow() complete - currentText='\(currentText.suffix(80))'")
    }

    /// Clears only the audio buffer, keeping the current text intact
    /// Used when exiting command mode to prevent command audio from being re-transcribed
    func clearAudioBuffer() {
        NSLog("TranscriptionEngine: clearAudioBuffer() called")
        Task {
            await audioBufferActor.clear()
        }
    }

    // MARK: - Command Mode Buffer Management

    /// Save the current buffer state before entering command mode
    /// This preserves dictation audio so it isn't contaminated by command speech
    func saveBufferState() async {
        savedDictationBuffer = await audioBufferActor.getAll()
        savedDictationConfirmedCount = confirmedSampleCount
        savedDictationConfirmedText = confirmedText
        await audioBufferActor.clear()
        txLog("Buffer state saved (\(savedDictationBuffer?.count ?? 0) samples), buffer cleared for command mode")
    }

    /// Restore the buffer state after exiting command mode
    /// Brings back the dictation audio that was preserved
    func restoreBufferState() async {
        await audioBufferActor.clear()
        if let saved = savedDictationBuffer {
            await audioBufferActor.append(saved)
            confirmedSampleCount = savedDictationConfirmedCount
            confirmedText = savedDictationConfirmedText
            txLog("Buffer state restored (\(saved.count) samples)")
        }
        savedDictationBuffer = nil
    }

    // MARK: - Language Configuration

    /// Track if we need to reload model due to language/model mismatch
    private var needsModelReload = false
    private var lastLoadedModelName: String = ""

    func setLanguage(_ languageCode: String) {
        let previousLanguage = self.language

        // Handle special language modes
        if languageCode == "hinglish" {
            // Hinglish: Use Hindi recognition but output in Roman script
            self.language = "hi"
            self.isHinglishMode = true
            NSLog("TranscriptionEngine: Hinglish mode enabled (using Hindi recognition with Roman output)")
        } else if languageCode == "auto" {
            // Auto-detect: Two-stage detection will handle this
            self.language = "auto"
            self.isHinglishMode = false
            self.detectedSessionLanguage = nil  // Reset for fresh detection
            NSLog("TranscriptionEngine: Auto-detect mode enabled (two-stage detection)")
        } else {
            self.language = languageCode
            self.isHinglishMode = false
            NSLog("TranscriptionEngine: Language set to %@", languageCode)
        }

        // Check if model needs to be reloaded
        let modelName = AppState.shared.settings.whisperModel
        if languageCode != "en" && modelName.hasSuffix(".en") {
            NSLog("TranscriptionEngine: ⚠️ Language '%@' requires multilingual model but '%@' is loaded!",
                  languageCode, modelName)
            needsModelReload = true
        }

        // If language changed significantly, mark for reload
        if previousLanguage != self.language && modelState == .ready {
            NSLog("TranscriptionEngine: Language changed from '%@' to '%@', may need model reload",
                  previousLanguage, self.language)
        }
    }

    /// Configure the transcription engine for a specific mode using current settings.
    /// This is the new entry point that handles Native, Translation, and CodeSwitch modes.
    func configureMode(from settings: TalkFlowSettings) {
        currentMode = settings.transcriptionMode

        switch settings.transcriptionMode {
        case .native:
            // Native mode: same as existing setLanguage behavior
            if settings.language == "hinglish" {
                self.language = "hi"
                self.isHinglishMode = true
                self.isCodeSwitchMode = false
            } else {
                self.language = (settings.language == "auto") ? "auto" : settings.language
                self.isHinglishMode = false
                self.isCodeSwitchMode = false
            }
            self.task = .transcribe
            self.translationTargetLanguage = self.language
            if settings.language == "auto" {
                self.detectedSessionLanguage = nil
            }

        case .translation:
            self.language = settings.translationSourceLanguage
            self.translationTargetLanguage = settings.translationTargetLanguage
            self.isHinglishMode = false
            self.isCodeSwitchMode = false
            // Whisper .translate goes → English for free (built into model)
            self.task = (settings.translationTargetLanguage == "en") ? .translate : .transcribe
            if settings.translationSourceLanguage == "auto" {
                self.detectedSessionLanguage = nil
            }

        case .codeSwitch:
            self.isCodeSwitchMode = true
            self.task = .transcribe

            switch settings.asItIsSpokenStyle {
            case .autoMixed:
                self.language = "auto"
                self.isHinglishMode = true
                self.codeSwitchLanguages = ("en", "hi")
                self.detectedSessionLanguage = nil
            case .english:
                self.language = "en"
                self.isHinglishMode = false
                self.codeSwitchLanguages = ("en", "en")
            case .hinglish:
                self.language = "hi"
                self.isHinglishMode = true
                self.codeSwitchLanguages = ("en", "hi")
            case .hindiRoman:
                self.language = "hi"
                self.isHinglishMode = true
                self.codeSwitchLanguages = ("hi", "hi")
            }

            self.translationTargetLanguage = self.language
        }

        // Update active language pack
        Task {
            await LanguagePackManager.shared.setActivePackForLanguage(self.language)
        }

        NSLog("TranscriptionEngine: configureMode: mode=%@, asItIsStyle=%@, lang=%@, task=%@, hinglish=%d, codeSwitch=%d",
              settings.transcriptionMode.rawValue,
              settings.asItIsSpokenStyle.rawValue,
              self.language,
              self.task == .translate ? "translate" : "transcribe",
              self.isHinglishMode ? 1 : 0, self.isCodeSwitchMode ? 1 : 0)

        // Check if model needs to be reloaded (non-English needs multilingual model)
        let modelName = settings.whisperModel
        if self.language != "en" && self.language != "auto" && modelName.hasSuffix(".en") {
            NSLog("TranscriptionEngine: ⚠️ Language '%@' requires multilingual model but '%@' is loaded!",
                  self.language, modelName)
            needsModelReload = true
        }
    }

    /// Call this after changing language settings to ensure model compatibility
    func ensureModelCompatibility() async {
        let modelName = AppState.shared.settings.whisperModel
        let languageCode = AppState.shared.settings.language

        // Check if current model is incompatible with language
        if languageCode != "en" && modelName.hasSuffix(".en") {
            NSLog("TranscriptionEngine: ensureModelCompatibility - Need to switch from English-only model")

            // Update settings to use multilingual model
            let multilingualModel = modelName.replacingOccurrences(of: ".en", with: "")
            await MainActor.run {
                AppState.shared.settings.whisperModel = multilingualModel
                AppState.shared.saveSettings()
            }

            // Reload the model
            await reloadModel()
        } else if modelName != lastLoadedModelName && modelState == .ready {
            NSLog("TranscriptionEngine: ensureModelCompatibility - Model changed, reloading")
            await reloadModel()
        }
    }

    /// Reload model with current settings - call this when language/model changes
    func reloadModel(preferANE: Bool = true) async {
        NSLog("TranscriptionEngine: Reloading model due to settings change...")
        isReloadingModel = true

        // Wait for any in-flight transcription to complete before nilling out whisperKit
        if isTranscribing {
            NSLog("TranscriptionEngine: Waiting for in-flight transcription to complete...")
            let waitStart = Date()
            while isTranscribing && Date().timeIntervalSince(waitStart) < 3.0 {
                try? await Task.sleep(nanoseconds: 50_000_000) // 50ms
            }
        }

        modelState = .notLoaded
        whisperKit = nil
        await loadModel(preferANE: preferANE)
        isReloadingModel = false
    }

    /// Check if current model supports the configured language
    var isModelCompatibleWithLanguage: Bool {
        let modelName = AppState.shared.settings.whisperModel
        let languageCode = AppState.shared.settings.language

        // English-only models can only do English
        if modelName.hasSuffix(".en") && languageCode != "en" {
            return false
        }
        return true
    }

    // MARK: - Legacy Compatibility

    func transcribe(samples: [Float]) async {
        // Add samples to buffer for processing
        await audioBufferActor.append(samples)
    }
}
