import Foundation

/// Smart command suggestion system based on context
@MainActor
public class ContextualCommandSuggester {
    public static let shared = ContextualCommandSuggester()

    // MARK: - Suggestion Rules

    private struct SuggestionRule {
        let conditions: [Condition]
        let suggestions: [AdvancedCommandEngine.CommandIntent]
        let priority: Int

        enum Condition {
            case appCategory(AppContext.AppCategory)
            case hasSelection
            case noSelection
            case recentText(minLength: Int)
            case recentCommand(AdvancedCommandEngine.CommandIntent)
            case timeOfDay(ClosedRange<Int>)  // Hour range
        }
    }

    private let rules: [SuggestionRule] = [
        // Text editor context
        SuggestionRule(
            conditions: [.appCategory(.textEditor)],
            suggestions: [.fixGrammar, .delete, .newLine, .undo, .bold],
            priority: 10
        ),

        // Terminal context
        SuggestionRule(
            conditions: [.appCategory(.terminal)],
            suggestions: [.delete, .undo, .newLine, .deleteAll],
            priority: 10
        ),

        // Email context
        SuggestionRule(
            conditions: [.appCategory(.email)],
            suggestions: [.makeFormal, .fixGrammar, .summarize, .expand],
            priority: 10
        ),

        // Messaging context
        SuggestionRule(
            conditions: [.appCategory(.messaging)],
            suggestions: [.makeCasual, .fixSpelling, .delete, .undo],
            priority: 10
        ),

        // Has selection - show formatting/AI options
        SuggestionRule(
            conditions: [.hasSelection],
            suggestions: [.bold, .italic, .fixGrammar, .summarize, .rewrite],
            priority: 15
        ),

        // No selection - show navigation/delete
        SuggestionRule(
            conditions: [.noSelection],
            suggestions: [.delete, .undo, .newLine, .selectAll],
            priority: 5
        ),

        // Long text - suggest summarize
        SuggestionRule(
            conditions: [.recentText(minLength: 200)],
            suggestions: [.summarize, .fixGrammar, .makeFormal],
            priority: 12
        ),

        // After delete - suggest undo
        SuggestionRule(
            conditions: [.recentCommand(.delete)],
            suggestions: [.undo, .delete, .deleteAll],
            priority: 20
        ),

        // After undo - suggest redo
        SuggestionRule(
            conditions: [.recentCommand(.undo)],
            suggestions: [.redo, .delete],
            priority: 20
        ),

        // After formatting - suggest more formatting
        SuggestionRule(
            conditions: [.recentCommand(.bold)],
            suggestions: [.italic, .underline, .heading],
            priority: 18
        ),

        // After AI operation - suggest related
        SuggestionRule(
            conditions: [.recentCommand(.fixGrammar)],
            suggestions: [.fixSpelling, .makeFormal, .summarize, .undo],
            priority: 18
        ),
    ]

    // MARK: - Follow-up Suggestions

    private let followUpMap: [AdvancedCommandEngine.CommandIntent: [AdvancedCommandEngine.CommandIntent]] = [
        .delete: [.undo, .delete, .deleteAll],
        .deleteWords: [.undo, .deleteWords, .delete],
        .deleteSentence: [.undo, .deleteParagraph, .delete],
        .deleteAll: [.undo],
        .undo: [.redo, .delete],
        .redo: [.undo],

        .bold: [.italic, .underline, .undo],
        .italic: [.bold, .underline, .undo],
        .underline: [.bold, .italic, .undo],
        .heading: [.bulletList, .numberedList, .bold],

        .fixGrammar: [.fixSpelling, .makeFormal, .undo],
        .fixSpelling: [.fixGrammar, .undo],
        .makeFormal: [.makeCasual, .fixGrammar, .undo],
        .makeCasual: [.makeFormal, .fixGrammar, .undo],
        .summarize: [.expand, .simplify, .undo],
        .expand: [.summarize, .simplify, .undo],
        .simplify: [.expand, .makeCasual, .undo],
        .rewrite: [.undo, .makeFormal, .makeCasual],
        .translate: [.undo, .translate],

        .selectAll: [.copy, .cut, .bold, .delete],
        .copy: [.paste, .cut],
        .cut: [.paste, .undo],
        .paste: [.undo],

        .newLine: [.newParagraph, .delete],
        .newParagraph: [.newLine, .heading],
    ]

    // MARK: - Usage Tracking

    private var commandUsage: [AdvancedCommandEngine.CommandIntent: Int] = [:]
    private var recentCommands: [AdvancedCommandEngine.CommandIntent] = []
    private let maxRecentCommands = 20

    // MARK: - Public API

    /// Get suggestions based on current context
    public func getSuggestions(
        context: NaturalLanguageCommandParser.CommandContext,
        limit: Int = 5
    ) async -> [AdvancedCommandEngine.CommandSuggestion] {
        var suggestions: [(intent: AdvancedCommandEngine.CommandIntent, score: Float, reason: AdvancedCommandEngine.CommandSuggestion.SuggestionReason)] = []

        // Evaluate rules
        for rule in rules {
            if evaluateConditions(rule.conditions, context: context) {
                for intent in rule.suggestions {
                    let score = Float(rule.priority) / 20.0
                    suggestions.append((intent, score, .contextual))
                }
            }
        }

        // Add frequent commands
        let frequentCommands = getFrequentCommands(limit: 3)
        for (intent, count) in frequentCommands {
            let score = min(0.8, Float(count) / 100.0)
            suggestions.append((intent, score, .frequent))
        }

        // Add recent commands
        for (index, intent) in recentCommands.prefix(3).enumerated() {
            let score = 0.6 - Float(index) * 0.1
            suggestions.append((intent, score, .recent))
        }

        // Deduplicate and sort
        var seen = Set<AdvancedCommandEngine.CommandIntent>()
        let uniqueSuggestions = suggestions.filter { item in
            if seen.contains(item.intent) { return false }
            seen.insert(item.intent)
            return true
        }

        let sorted = uniqueSuggestions.sorted { $0.score > $1.score }

        return sorted.prefix(limit).map { item in
            AdvancedCommandEngine.CommandSuggestion(
                intent: item.intent,
                displayText: formatIntentDisplay(item.intent),
                confidence: item.score,
                reason: item.reason
            )
        }
    }

    /// Get follow-up suggestions after a command
    public func getFollowUpSuggestions(
        after intent: AdvancedCommandEngine.CommandIntent,
        limit: Int = 5
    ) async -> [AdvancedCommandEngine.CommandSuggestion] {
        guard let followUps = followUpMap[intent] else {
            return []
        }

        return followUps.prefix(limit).enumerated().map { index, followUpIntent in
            AdvancedCommandEngine.CommandSuggestion(
                intent: followUpIntent,
                displayText: formatIntentDisplay(followUpIntent),
                confidence: 0.9 - Float(index) * 0.1,
                reason: .followUp
            )
        }
    }

    /// Record command usage for learning
    public func recordCommandUsage(_ intent: AdvancedCommandEngine.CommandIntent) {
        commandUsage[intent, default: 0] += 1

        recentCommands.insert(intent, at: 0)
        if recentCommands.count > maxRecentCommands {
            recentCommands.removeLast()
        }

        saveUsageData()
    }

    // MARK: - Private Methods

    private func evaluateConditions(
        _ conditions: [SuggestionRule.Condition],
        context: NaturalLanguageCommandParser.CommandContext
    ) -> Bool {
        for condition in conditions {
            switch condition {
            case .appCategory(let category):
                if context.appContext.appCategory != category {
                    return false
                }

            case .hasSelection:
                if context.selectedText == nil || context.selectedText?.isEmpty == true {
                    return false
                }

            case .noSelection:
                if context.selectedText != nil && !context.selectedText!.isEmpty {
                    return false
                }

            case .recentText(let minLength):
                if (context.recentText?.count ?? 0) < minLength {
                    return false
                }

            case .recentCommand(let intent):
                if !context.recentCommands.contains(intent) {
                    return false
                }

            case .timeOfDay(let range):
                let hour = Calendar.current.component(.hour, from: Date())
                if !range.contains(hour) {
                    return false
                }
            }
        }
        return true
    }

    private func getFrequentCommands(limit: Int) -> [(AdvancedCommandEngine.CommandIntent, Int)] {
        return commandUsage
            .sorted { $0.value > $1.value }
            .prefix(limit)
            .map { ($0.key, $0.value) }
    }

    private func formatIntentDisplay(_ intent: AdvancedCommandEngine.CommandIntent) -> String {
        intent.rawValue
            .replacingOccurrences(of: "_", with: " ")
            .capitalized
    }

    private func saveUsageData() {
        // Would persist to UserDefaults or file
    }

    private func loadUsageData() {
        // Would load from UserDefaults or file
    }
}
