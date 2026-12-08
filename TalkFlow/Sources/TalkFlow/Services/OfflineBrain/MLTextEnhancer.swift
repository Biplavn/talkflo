import Foundation

/// ML-powered text enhancement for the final polish stage of the OfflineBrain pipeline.
///
/// Tiered approach based on system capabilities:
///   - Tier 1: Apple FoundationModels (3B, macOS 26+, native) — best quality
///   - Tier 2: MLX + small LLM (future, any macOS with 16GB+) — good quality
///   - Tier 3: Rule-based enhancement (current default) — fast, reliable
///
/// The rule-based tier uses the existing SmartTextEnhancer and CorrectionPipeline
/// to provide grammar correction, punctuation, and formatting without any model download.
/// ML tiers will be added incrementally as models become available.
public actor MLTextEnhancer {

    public enum Tier: String, Sendable {
        case appleFoundation = "AppleFoundation"  // macOS 26+
        case mlxSmallLLM = "MLX"                  // 16GB+ RAM
        case ruleBased = "RuleBased"              // Always available
    }

    public private(set) var currentTier: Tier = .ruleBased
    public private(set) var isInitialized = false

    // Existing components used for rule-based enhancement
    private let textEnhancer = SmartTextEnhancer.shared
    private let correctionPipeline = CorrectionPipeline.shared
    private let contextEngine = ContextEngine.shared
    private let speakerProfile = SpeakerProfile.shared

    public init() {}

    /// Initialize the best available ML tier
    public func initialize() async {
        // Check system capabilities and select tier
        currentTier = await selectBestTier()
        isInitialized = true

        NSLog("MLTextEnhancer: Initialized with tier=\(currentTier.rawValue)")
    }

    /// Enhance text using the current tier
    public func enhance(
        text: String,
        appContext: AppContext?,
        customDictionary: [String],
        enhancementLevel: String
    ) async -> String? {
        guard isInitialized else { return nil }

        switch currentTier {
        case .appleFoundation:
            return await enhanceWithFoundationModels(text: text, appContext: appContext, enhancementLevel: enhancementLevel)
        case .mlxSmallLLM:
            return await enhanceWithMLX(text: text, appContext: appContext, enhancementLevel: enhancementLevel)
        case .ruleBased:
            return await enhanceWithRules(text: text, appContext: appContext, customDictionary: customDictionary, enhancementLevel: enhancementLevel)
        }
    }

    // MARK: - Tier Selection

    private func selectBestTier() async -> Tier {
        // Check for Apple FoundationModels (macOS 26+)
        if #available(macOS 26, *) {
            // FoundationModels framework available
            // TODO: Check if model is downloaded and ready
            // For now, fall through to rule-based until we integrate FoundationModels
            NSLog("MLTextEnhancer: macOS 26+ detected, FoundationModels available (not yet integrated)")
        }

        // Check for MLX capability (16GB+ RAM)
        let totalRAM = ProcessInfo.processInfo.physicalMemory
        if totalRAM >= 16 * 1024 * 1024 * 1024 {
            // TODO: Check if MLX model is downloaded
            // For now, fall through to rule-based until we integrate MLX
            NSLog("MLTextEnhancer: \(totalRAM / (1024*1024*1024))GB RAM detected, MLX capable (not yet integrated)")
        }

        return .ruleBased
    }

    // MARK: - Tier 1: Apple FoundationModels

    private func enhanceWithFoundationModels(
        text: String,
        appContext: AppContext?,
        enhancementLevel: String
    ) async -> String? {
        // TODO: Integrate Apple FoundationModels when available
        // Will use the on-device 3B model with the same system prompt as LLMService
        // For now, fall back to rule-based
        return await enhanceWithRules(text: text, appContext: appContext, customDictionary: [], enhancementLevel: enhancementLevel)
    }

    // MARK: - Tier 2: MLX Small LLM

    private func enhanceWithMLX(
        text: String,
        appContext: AppContext?,
        enhancementLevel: String
    ) async -> String? {
        // TODO: Integrate MLX with Qwen 2.5 1.5B Q4 (~1GB)
        // Will use mlx-swift for Apple Silicon optimized inference
        // For now, fall back to rule-based
        return await enhanceWithRules(text: text, appContext: appContext, customDictionary: [], enhancementLevel: enhancementLevel)
    }

    // MARK: - Tier 3: Rule-Based Enhancement

    private func enhanceWithRules(
        text: String,
        appContext: AppContext?,
        customDictionary: [String],
        enhancementLevel: String
    ) async -> String? {
        guard enhancementLevel != "minimal" else {
            // Minimal enhancement: just basic cleanup via SmartTextEnhancer
            // Skip filler removal & grammar — already done by OfflineBrain Stages 2 & 4
            return await textEnhancer.enhance(text, skipPreProcessed: true)
        }

        // Get context for CorrectionPipeline
        let profile = await speakerProfile.getProfile()
        let context = await contextEngine.getContext(
            currentText: text,
            appContext: appContext,
            sessionHistory: []
        )

        // Determine CorrectionPipeline enhancement level
        let pipelineLevel: VoiceRecognitionEngine.Configuration.EnhancementLevel
        switch enhancementLevel {
        case "minimal":
            pipelineLevel = .minimal
        case "aggressive":
            pipelineLevel = .aggressive
        default:
            pipelineLevel = .balanced
        }

        // Run through CorrectionPipeline for comprehensive multi-stage correction
        let result = await correctionPipeline.process(
            text: text,
            context: context,
            speakerProfile: profile,
            isFinal: true,
            enhancementLevel: pipelineLevel
        )

        // If CorrectionPipeline made meaningful changes, use its output
        if result.correctedText != text && !result.correctedText.isEmpty {
            return result.correctedText
        }

        // Otherwise, apply SmartTextEnhancer for punctuation/capitalization polish
        // Skip filler removal & grammar — already done by OfflineBrain Stages 2 & 4
        let enhanced = await textEnhancer.enhance(text, skipPreProcessed: true)
        return enhanced != text ? enhanced : nil
    }
}
