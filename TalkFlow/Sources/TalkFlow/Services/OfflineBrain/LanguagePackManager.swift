import Foundation

/// Manages language pack discovery, download, installation, and runtime loading.
/// Language packs provide language-specific correction rules, normalization patterns,
/// and vocabulary data for the OfflineBrain pipeline.
public actor LanguagePackManager {

    public static let shared = LanguagePackManager()

    // MARK: - State

    /// Currently active language pack
    public private(set) var activePack: (any LanguagePackProtocol)?

    /// All installed packs (language code → pack instance)
    private var installedPacks: [String: any LanguagePackProtocol] = [:]

    /// Available packs manifest (language code → manifest)
    private var availableManifests: [String: LanguagePackManifest] = [:]

    /// Download progress (language code → 0.0...1.0)
    private var downloadProgress: [String: Double] = [:]

    // MARK: - Paths

    private let packsDirectory: URL = {
        PublicEditionPaths.applicationSupport.appendingPathComponent("language_packs", isDirectory: true)
    }()

    // MARK: - Initialization

    private init() {
        // Register built-in packs
        let enUSPack = BuiltinEnUSPack()
        installedPacks["en-US"] = enUSPack
        activePack = enUSPack

        let hiINPack = BuiltinHiINPack()
        installedPacks["hi-IN"] = hiINPack

        // Register available packs inline (avoid nonisolated context warning)
        availableManifests = Self.buildAvailableManifests()

        // Ensure packs directory exists
        try? FileManager.default.createDirectory(at: packsDirectory, withIntermediateDirectories: true)

        NSLog("LanguagePackManager: Initialized with built-in en-US + hi-IN packs")
    }

    // MARK: - Pack Discovery

    private static func buildAvailableManifests() -> [String: LanguagePackManifest] {
        return [
            "en-US": LanguagePackManifest(
                languageCode: "en-US",
                displayName: "English (US)",
                version: "1.0.0",
                sizeBytes: 0,
                description: "American English with comprehensive phonetic corrections and ITN",
                isBundled: true
            ),
            "en-GB": LanguagePackManifest(
                languageCode: "en-GB",
                displayName: "English (UK)",
                version: "1.0.0",
                sizeBytes: 3_000_000,
                description: "British English spelling and accent corrections"
            ),
            "en-IN": LanguagePackManifest(
                languageCode: "en-IN",
                displayName: "English (India)",
                version: "1.0.0",
                sizeBytes: 4_000_000,
                description: "Indian English with Hinglish support and accent adaptations"
            ),
            "hi-IN": LanguagePackManifest(
                languageCode: "hi-IN",
                displayName: "Hindi",
                version: "1.0.0",
                sizeBytes: 6_000_000,
                description: "Hindi with Devanagari romanization support"
            ),
            "es-ES": LanguagePackManifest(
                languageCode: "es-ES",
                displayName: "Spanish (Spain)",
                version: "1.0.0",
                sizeBytes: 5_000_000,
                description: "Castilian Spanish corrections and normalization"
            ),
            "fr-FR": LanguagePackManifest(
                languageCode: "fr-FR",
                displayName: "French",
                version: "1.0.0",
                sizeBytes: 5_000_000,
                description: "French corrections with accent handling"
            ),
            "de-DE": LanguagePackManifest(
                languageCode: "de-DE",
                displayName: "German",
                version: "1.0.0",
                sizeBytes: 6_000_000,
                description: "German with compound word handling"
            ),
            "ja-JP": LanguagePackManifest(
                languageCode: "ja-JP",
                displayName: "Japanese",
                version: "1.0.0",
                sizeBytes: 8_000_000,
                description: "Japanese with script handling and romanization"
            ),
        ]
    }

    // MARK: - Public API

    /// Get all available language packs with their installation status
    public func listAvailablePacks() -> [PackInfo] {
        return availableManifests.values
            .sorted { $0.languageCode < $1.languageCode }
            .map { manifest in
                PackInfo(
                    manifest: manifest,
                    isInstalled: installedPacks[manifest.languageCode] != nil,
                    isActive: activePack?.languageCode == manifest.languageCode,
                    downloadProgress: downloadProgress[manifest.languageCode]
                )
            }
    }

    /// Switch the active language pack
    public func setActivePack(languageCode: String) throws {
        guard let pack = installedPacks[languageCode] else {
            throw PackError.notInstalled(languageCode)
        }
        activePack = pack
        NSLog("LanguagePackManager: Switched to \(languageCode)")
    }

    /// Install a language pack from disk (for downloaded packs)
    public func installPack(from directory: URL) throws {
        let manifestURL = directory.appendingPathComponent("manifest.json")
        guard FileManager.default.fileExists(atPath: manifestURL.path) else {
            throw PackError.invalidPack("No manifest.json found")
        }

        let data = try Data(contentsOf: manifestURL)
        let manifest = try JSONDecoder().decode(LanguagePackManifest.self, from: data)

        let pack = JSONLanguagePack(directory: directory, manifest: manifest)
        try pack.load()

        installedPacks[manifest.languageCode] = pack

        // Copy to packs directory if not already there
        let destDir = packsDirectory.appendingPathComponent("\(manifest.languageCode).tflang")
        if directory != destDir {
            try? FileManager.default.removeItem(at: destDir)
            try FileManager.default.copyItem(at: directory, to: destDir)
        }

        NSLog("LanguagePackManager: Installed \(manifest.languageCode) v\(manifest.version)")
    }

    /// Uninstall a language pack
    public func uninstallPack(languageCode: String) throws {
        let builtinPacks: Set<String> = ["en-US", "hi-IN"]
        guard !builtinPacks.contains(languageCode) else {
            throw PackError.cannotRemoveBuiltin
        }

        installedPacks.removeValue(forKey: languageCode)

        // If this was the active pack, fall back to en-US
        if activePack?.languageCode == languageCode {
            activePack = installedPacks["en-US"]
        }

        // Remove from disk
        let packDir = packsDirectory.appendingPathComponent("\(languageCode).tflang")
        try? FileManager.default.removeItem(at: packDir)

        NSLog("LanguagePackManager: Uninstalled \(languageCode)")
    }

    /// Load any previously installed packs from disk
    public func loadInstalledPacks() {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: packsDirectory,
            includingPropertiesForKeys: nil
        ) else { return }

        for dir in contents where dir.pathExtension == "tflang" {
            let manifestURL = dir.appendingPathComponent("manifest.json")
            guard let data = try? Data(contentsOf: manifestURL),
                  let manifest = try? JSONDecoder().decode(LanguagePackManifest.self, from: data) else {
                continue
            }

            let pack = JSONLanguagePack(directory: dir, manifest: manifest)
            do {
                try pack.load()
                installedPacks[manifest.languageCode] = pack
                NSLog("LanguagePackManager: Loaded installed pack \(manifest.languageCode)")
            } catch {
                NSLog("LanguagePackManager: Failed to load \(manifest.languageCode): \(error)")
            }
        }
    }

    /// Get download progress for a pack (nil if not downloading)
    public func getDownloadProgress(languageCode: String) -> Double? {
        return downloadProgress[languageCode]
    }

    /// Get a language pack by short language code (e.g. "en", "hi", "es")
    /// Maps short codes to full locale codes and returns the matching pack
    public func getPackForLanguage(_ code: String) -> (any LanguagePackProtocol)? {
        // Try exact match first (full locale code like "en-US")
        if let pack = installedPacks[code] {
            return pack
        }
        // Map short code to full locale
        let localeCode = Self.mapToLocaleCode(code)
        return installedPacks[localeCode]
    }

    /// Check if a language pack is installed for a given language code
    public func isPackAvailable(languageCode: String) -> Bool {
        return getPackForLanguage(languageCode) != nil
    }

    /// Set active pack by short language code (e.g. "en", "hi")
    public func setActivePackForLanguage(_ code: String) {
        if let pack = getPackForLanguage(code) {
            activePack = pack
            NSLog("LanguagePackManager: Active pack set to %@", pack.languageCode)
        } else {
            // Fall back to en-US if requested pack not available
            activePack = installedPacks["en-US"]
            NSLog("LanguagePackManager: No pack for '%@', falling back to en-US", code)
        }
    }

    /// Map short language code to full locale code
    private static func mapToLocaleCode(_ code: String) -> String {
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

    // MARK: - Types

    public struct PackInfo: Sendable {
        public let manifest: LanguagePackManifest
        public let isInstalled: Bool
        public let isActive: Bool
        public let downloadProgress: Double?
    }

    public enum PackError: Error, LocalizedError {
        case notInstalled(String)
        case invalidPack(String)
        case cannotRemoveBuiltin
        case downloadFailed(String)

        public var errorDescription: String? {
            switch self {
            case .notInstalled(let code): return "Language pack '\(code)' is not installed"
            case .invalidPack(let reason): return "Invalid language pack: \(reason)"
            case .cannotRemoveBuiltin: return "Cannot remove built-in language pack"
            case .downloadFailed(let reason): return "Download failed: \(reason)"
            }
        }
    }
}
