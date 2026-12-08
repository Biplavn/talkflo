import Foundation

/// User-defined command macro system for custom voice commands
@MainActor
public class CommandMacroSystem {
    public static let shared = CommandMacroSystem()

    // MARK: - Types

    public struct Macro: Codable, Identifiable {
        public let id: UUID
        public var name: String
        public var triggerPhrases: [String]
        public var steps: [MacroStep]
        public var description: String
        public var isEnabled: Bool
        public var useCount: Int
        public var createdAt: Date
        public var updatedAt: Date

        public init(name: String, triggerPhrases: [String], steps: [MacroStep], description: String = "") {
            self.id = UUID()
            self.name = name
            self.triggerPhrases = triggerPhrases
            self.steps = steps
            self.description = description
            self.isEnabled = true
            self.useCount = 0
            self.createdAt = Date()
            self.updatedAt = Date()
        }
    }

    public struct MacroStep: Codable {
        public let intent: AdvancedCommandEngine.CommandIntent
        public let parameters: [String: String]
        public let delayAfter: TimeInterval  // ms delay after this step

        public init(intent: AdvancedCommandEngine.CommandIntent, parameters: [String: String] = [:], delayAfter: TimeInterval = 0) {
            self.intent = intent
            self.parameters = parameters
            self.delayAfter = delayAfter
        }
    }

    public struct MacroResult {
        public let name: String
        public let steps: [MacroStep]
    }

    // MARK: - State

    @Published public private(set) var macros: [Macro] = []

    private let storageURL: URL

    // MARK: - Built-in Macros

    private static let builtInMacros: [Macro] = [
        // "Fix and improve" - common compound operation
        Macro(
            name: "Fix and Improve",
            triggerPhrases: ["fix and improve", "clean up", "polish", "make it perfect"],
            steps: [
                MacroStep(intent: .fixSpelling),
                MacroStep(intent: .fixGrammar, delayAfter: 100),
            ],
            description: "Fix spelling and grammar in one command"
        ),

        // "Professional email" - format for business email
        Macro(
            name: "Professional Email",
            triggerPhrases: ["professional email", "business email", "formal email"],
            steps: [
                MacroStep(intent: .makeFormal),
                MacroStep(intent: .fixGrammar, delayAfter: 100),
            ],
            description: "Convert text to professional email style"
        ),

        // "Quick summary" - summarize and simplify
        Macro(
            name: "Quick Summary",
            triggerPhrases: ["quick summary", "brief summary", "tldr please"],
            steps: [
                MacroStep(intent: .summarize),
                MacroStep(intent: .simplify, delayAfter: 100),
            ],
            description: "Create a brief, easy-to-read summary"
        ),

        // "Start fresh" - clear and undo
        Macro(
            name: "Start Fresh",
            triggerPhrases: ["start fresh", "clean slate", "begin again"],
            steps: [
                MacroStep(intent: .deleteAll),
            ],
            description: "Clear all text and start over"
        ),

        // "Code comment" - format as code comment
        Macro(
            name: "Code Comment",
            triggerPhrases: ["code comment", "add comment", "comment this"],
            steps: [
                MacroStep(intent: .codeBlock),
            ],
            description: "Format selection as code"
        ),
    ]

    // MARK: - Initialization

    private init() {
        let appDir = PublicEditionPaths.applicationSupport
        try? FileManager.default.createDirectory(at: appDir, withIntermediateDirectories: true)
        self.storageURL = appDir.appendingPathComponent("macros.json")

        loadMacros()

        // Add built-in macros if not present
        for builtIn in Self.builtInMacros {
            if !macros.contains(where: { $0.name == builtIn.name }) {
                macros.append(builtIn)
            }
        }
    }

    // MARK: - Public API

    /// Check if text matches a macro trigger
    public func checkMacro(_ text: String) async -> MacroResult? {
        let normalizedText = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        for macro in macros where macro.isEnabled {
            for trigger in macro.triggerPhrases {
                if normalizedText == trigger.lowercased() ||
                   FuzzyMatcher.similarity(normalizedText, trigger.lowercased()) > 0.85 {

                    // Update use count
                    if let index = macros.firstIndex(where: { $0.id == macro.id }) {
                        macros[index].useCount += 1
                        macros[index].updatedAt = Date()
                        saveMacros()
                    }

                    return MacroResult(name: macro.name, steps: macro.steps)
                }
            }
        }

        return nil
    }

    /// Create a new macro
    public func createMacro(
        name: String,
        triggerPhrases: [String],
        steps: [MacroStep],
        description: String = ""
    ) -> Macro {
        let macro = Macro(
            name: name,
            triggerPhrases: triggerPhrases,
            steps: steps,
            description: description
        )
        macros.append(macro)
        saveMacros()
        return macro
    }

    /// Update an existing macro
    public func updateMacro(_ macro: Macro) {
        if let index = macros.firstIndex(where: { $0.id == macro.id }) {
            var updated = macro
            updated.updatedAt = Date()
            macros[index] = updated
            saveMacros()
        }
    }

    /// Delete a macro
    public func deleteMacro(_ id: UUID) {
        macros.removeAll { $0.id == id }
        saveMacros()
    }

    /// Toggle macro enabled state
    public func toggleMacro(_ id: UUID) {
        if let index = macros.firstIndex(where: { $0.id == id }) {
            macros[index].isEnabled.toggle()
            macros[index].updatedAt = Date()
            saveMacros()
        }
    }

    /// Get macros sorted by usage
    public func getMostUsedMacros(limit: Int = 5) -> [Macro] {
        return macros
            .filter { $0.isEnabled }
            .sorted { $0.useCount > $1.useCount }
            .prefix(limit)
            .map { $0 }
    }

    /// Import macros from data
    public func importMacros(_ data: Data) -> Int {
        guard let imported = try? JSONDecoder().decode([Macro].self, from: data) else {
            return 0
        }

        var count = 0
        for macro in imported {
            if !macros.contains(where: { $0.name == macro.name }) {
                macros.append(macro)
                count += 1
            }
        }

        saveMacros()
        return count
    }

    /// Export macros to data
    public func exportMacros() -> Data? {
        return try? JSONEncoder().encode(macros)
    }

    // MARK: - Persistence

    private func loadMacros() {
        guard let data = try? Data(contentsOf: storageURL),
              let loaded = try? JSONDecoder().decode([Macro].self, from: data) else {
            return
        }
        macros = loaded
    }

    private func saveMacros() {
        guard let data = try? JSONEncoder().encode(macros) else { return }
        try? data.write(to: storageURL)
    }
}

// MARK: - Codable Extension for CommandIntent

extension AdvancedCommandEngine.CommandIntent: Codable {}
