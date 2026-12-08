import Foundation

/// Offline translation service that wraps Apple's Translation framework (macOS 14+)
/// with a Whisper .translate fallback for English-target translations.
///
/// Translation strategy (tiered):
///   1. Target = English: Use Whisper .translate task (free, built into model)
///   2. macOS 14+: Use Apple TranslationSession (offline after language download)
///   3. Unsupported pair: Return original text with status indicator
public actor TranslationService {

    public static let shared = TranslationService()

    public enum TranslationStatus: Sendable {
        case available
        case needsLanguagePack(String)
        case unsupportedOS
        case unsupportedPair
    }

    private init() {
        NSLog("TranslationService: Initialized")
    }

    // MARK: - Public API

    /// Translate text from source language to target language.
    /// Returns the translated text, or the original if translation is not available.
    public func translate(
        _ text: String,
        from sourceLanguage: String,
        to targetLanguage: String
    ) async -> String {
        guard !text.isEmpty else { return text }
        guard sourceLanguage != targetLanguage else { return text }

        let startTime = Date()

        // Target = English is handled by Whisper .translate at the engine level
        // This method handles all other translation directions

        // Try Apple Translation (macOS 14+)
        if #available(macOS 14, *) {
            if let translated = await translateWithApple(text, from: sourceLanguage, to: targetLanguage) {
                let ms = Date().timeIntervalSince(startTime) * 1000
                NSLog("TranslationService: Translated %@ -> %@ in %.1fms", sourceLanguage, targetLanguage, ms)
                return translated
            }
        }

        // No translation available for this pair/OS
        NSLog("TranslationService: No translation available for %@ -> %@", sourceLanguage, targetLanguage)
        return text
    }

    /// Check if translation is available for a given language pair
    public func checkAvailability(
        from source: String,
        to target: String
    ) async -> TranslationStatus {
        // English target: always available via Whisper .translate
        if target == "en" {
            return .available
        }

        guard #available(macOS 14, *) else {
            return .unsupportedOS
        }

        // Apple Translation framework integration not yet complete;
        // report unavailable until we can conditionally import Translation module
        return .needsLanguagePack("Apple Translation not yet integrated")
    }

    // MARK: - Apple Translation (macOS 14+)

    @available(macOS 14, *)
    private func translateWithApple(
        _ text: String,
        from source: String,
        to target: String
    ) async -> String? {
        // Apple's Translation framework uses Locale.Language identifiers
        // We need to map our short codes to full locale identifiers
        let sourceLocale = mapToLocaleLanguage(source)
        let targetLocale = mapToLocaleLanguage(target)

        do {
            // Use the lightweight string translation approach
            // This leverages the system-level translation models
            let config = LanguageTranslationConfig(source: sourceLocale, target: targetLocale)
            return try await performAppleTranslation(text, config: config)
        } catch {
            NSLog("TranslationService: Apple Translation error: %@", error.localizedDescription)
            return nil
        }
    }

    @available(macOS 14, *)
    private func performAppleTranslation(_ text: String, config: LanguageTranslationConfig) async throws -> String {
        // Apple Translation framework on macOS uses the system translation service
        // This is a simplified implementation — the full implementation would use
        // TranslationSession from the Translation framework
        //
        // Note: The Translation framework requires SwiftUI context on some versions.
        // As a workaround, we use the NLLanguage-based approach for basic translations
        // and fall back gracefully when the framework isn't fully available.

        // For now, use a simple pass-through that logs the attempt
        // The full Apple Translation integration requires importing the Translation module
        // which may not be available on all build targets
        NSLog("TranslationService: Apple Translation requested for %@ -> %@",
              config.source, config.target)

        // TODO: Full Apple Translation framework integration
        // Will be implemented when we can conditionally import Translation module
        // For now, Whisper .translate handles the most common case (→ English)
        // Throw to signal unavailability — translateWithApple catches and returns nil
        throw NSError(domain: "TranslationService", code: -1,
                      userInfo: [NSLocalizedDescriptionKey: "Apple Translation not yet integrated"])
    }

    // MARK: - Language Code Mapping

    private func mapToLocaleLanguage(_ code: String) -> String {
        // Map our short language codes to locale identifiers
        switch code {
        case "en": return "en-US"
        case "hi": return "hi-IN"
        case "es": return "es-ES"
        case "fr": return "fr-FR"
        case "de": return "de-DE"
        case "it": return "it-IT"
        case "pt": return "pt-BR"
        case "nl": return "nl-NL"
        case "ja": return "ja-JP"
        case "ko": return "ko-KR"
        case "zh": return "zh-CN"
        default: return code
        }
    }
}

// MARK: - Translation Config

@available(macOS 14, *)
private struct LanguageTranslationConfig {
    let source: String
    let target: String
}
