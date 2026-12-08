import Foundation
import AppKit
import NaturalLanguage

/// Context-aware enhancement engine
/// Provides smart context awareness for formatting and vocabulary
public actor ContextEngine {
    public static let shared = ContextEngine()

    // MARK: - Context Types

    public struct EnhancementContext: Sendable {
        public let appContext: AppContext?
        public let documentContext: DocumentContext?
        public let conversationContext: ConversationContext
        public let domainContext: DomainContext
        public let timestamp: Date

        public init(
            appContext: AppContext?,
            documentContext: DocumentContext?,
            conversationContext: ConversationContext,
            domainContext: DomainContext
        ) {
            self.appContext = appContext
            self.documentContext = documentContext
            self.conversationContext = conversationContext
            self.domainContext = domainContext
            self.timestamp = Date()
        }
    }

    public struct DocumentContext: Sendable {
        public let recentText: String
        public let documentType: DocumentType
        public let cursorPosition: CursorPosition
        public let selectedText: String?

        public enum DocumentType: String, Sendable {
            case code
            case email
            case document
            case chat
            case terminal
            case notes
            case unknown
        }

        public enum CursorPosition: Sendable {
            case beginningOfLine
            case middleOfSentence
            case endOfSentence
            case newParagraph
            case unknown
        }
    }

    public struct ConversationContext: Sendable {
        public let recentSegments: [String]
        public let totalWords: Int
        public let averageSegmentLength: Int
        public let dominantTopic: String?
        public let mentionedEntities: [String]

        public init(
            recentSegments: [String] = [],
            totalWords: Int = 0,
            averageSegmentLength: Int = 0,
            dominantTopic: String? = nil,
            mentionedEntities: [String] = []
        ) {
            self.recentSegments = recentSegments
            self.totalWords = totalWords
            self.averageSegmentLength = averageSegmentLength
            self.dominantTopic = dominantTopic
            self.mentionedEntities = mentionedEntities
        }
    }

    public struct DomainContext: Sendable {
        public let primaryDomain: Domain
        public let confidence: Float
        public let keywords: [String]
        public let suggestedVocabulary: [String]

        public enum Domain: String, Sendable, CaseIterable {
            case general
            case technology
            case programming
            case medical
            case legal
            case scientific
            case business
            case creative
            case casual
        }

        public init(
            primaryDomain: Domain = .general,
            confidence: Float = 1.0,
            keywords: [String] = [],
            suggestedVocabulary: [String] = []
        ) {
            self.primaryDomain = primaryDomain
            self.confidence = confidence
            self.keywords = keywords
            self.suggestedVocabulary = suggestedVocabulary
        }
    }

    // MARK: - State

    private var currentSessionId: UUID?
    private var sessionHistory: [String] = []
    private var detectedEntities: Set<String> = []
    private var domainKeywordCounts: [DomainContext.Domain: Int] = [:]

    // Domain keyword dictionaries
    private let domainKeywords: [DomainContext.Domain: Set<String>] = [
        .technology: Set(["API", "server", "database", "cloud", "software", "hardware",
                         "network", "system", "application", "platform", "interface",
                         "protocol", "framework", "architecture", "deployment"]),
        .programming: Set(["function", "variable", "class", "method", "array", "object",
                          "loop", "condition", "parameter", "return", "import", "export",
                          "async", "await", "promise", "callback", "module", "package",
                          "git", "commit", "branch", "merge", "pull", "push", "repository"]),
        .medical: Set(["patient", "diagnosis", "treatment", "symptom", "medication",
                      "prescription", "doctor", "hospital", "clinical", "therapy",
                      "condition", "examination", "procedure", "surgery", "recovery"]),
        .legal: Set(["contract", "agreement", "clause", "liability", "party", "plaintiff",
                    "defendant", "court", "judgment", "attorney", "counsel", "litigation",
                    "settlement", "damages", "breach", "terms", "conditions"]),
        .scientific: Set(["hypothesis", "experiment", "data", "analysis", "results",
                         "methodology", "research", "study", "findings", "conclusion",
                         "variable", "control", "sample", "population", "correlation"]),
        .business: Set(["revenue", "profit", "margin", "strategy", "market", "customer",
                       "stakeholder", "ROI", "KPI", "metrics", "quarterly", "fiscal",
                       "budget", "forecast", "growth", "investment", "portfolio"]),
        .creative: Set(["story", "character", "plot", "scene", "dialogue", "narrative",
                       "theme", "imagery", "metaphor", "description", "setting",
                       "protagonist", "conflict", "resolution", "chapter"]),
        .casual: Set(["hey", "yeah", "cool", "awesome", "great", "nice", "okay",
                     "sure", "thanks", "please", "sorry", "maybe", "probably",
                     "gonna", "wanna", "kinda", "sorta", "stuff", "things"])
    ]

    // MARK: - Public API

    /// Start a context session
    public func startSession(_ sessionId: UUID) {
        currentSessionId = sessionId
        sessionHistory.removeAll()
        detectedEntities.removeAll()
        domainKeywordCounts.removeAll()
    }

    /// End the context session and clear accumulated state
    public func endSession(_ sessionId: UUID) {
        guard currentSessionId == sessionId else { return }
        currentSessionId = nil
        sessionHistory.removeAll()
        detectedEntities.removeAll()
        domainKeywordCounts.removeAll()
    }

    /// Get comprehensive context for enhancement
    public func getContext(
        currentText: String,
        appContext: AppContext?,
        sessionHistory: [VoiceRecognitionEngine.TranscriptionSegment]
    ) async -> EnhancementContext {
        // Update session history
        self.sessionHistory = sessionHistory.map { $0.finalText }

        // Build conversation context
        let conversationContext = buildConversationContext(from: sessionHistory)

        // Detect domain
        let domainContext = detectDomain(from: currentText, history: self.sessionHistory)

        // Build document context if possible
        let documentContext = await buildDocumentContext(appContext: appContext)

        return EnhancementContext(
            appContext: appContext,
            documentContext: documentContext,
            conversationContext: conversationContext,
            domainContext: domainContext
        )
    }

    /// Format text based on context
    public func formatForContext(text: String, appContext: AppContext) async -> String {
        var result = text

        switch appContext.appCategory {
        case .terminal:
            result = formatForTerminal(text)
        case .email:
            result = formatForEmail(text)
        case .messaging:
            result = formatForMessaging(text)
        case .textEditor:
            result = formatForEditor(text, bundleId: appContext.bundleIdentifier)
        case .browser:
            result = formatForBrowser(text)
        default:
            result = formatDefault(text)
        }

        return result
    }

    /// Get vocabulary suggestions based on context
    public func getVocabularySuggestions(context: EnhancementContext) -> [String] {
        var suggestions: [String] = []

        // Add domain-specific vocabulary
        suggestions.append(contentsOf: context.domainContext.suggestedVocabulary)

        // Add mentioned entities
        suggestions.append(contentsOf: context.conversationContext.mentionedEntities)

        return suggestions
    }

    // MARK: - Private Methods

    private func buildConversationContext(
        from history: [VoiceRecognitionEngine.TranscriptionSegment]
    ) -> ConversationContext {
        let recentTexts = history.suffix(10).map { $0.finalText }
        let allText = recentTexts.joined(separator: " ")
        let words = allText.split(separator: " ")

        // Extract entities (simple heuristic: capitalized words)
        let entities = words
            .map { String($0) }
            .filter { word in
                guard let first = word.first else { return false }
                return first.isUppercase && word.count > 2
            }

        for entity in entities {
            if detectedEntities.count < 200 {
                detectedEntities.insert(entity)
            }
        }

        return ConversationContext(
            recentSegments: recentTexts,
            totalWords: words.count,
            averageSegmentLength: recentTexts.isEmpty ? 0 : words.count / recentTexts.count,
            dominantTopic: detectTopic(from: allText),
            mentionedEntities: Array(detectedEntities.prefix(20))
        )
    }

    private func detectDomain(from text: String, history: [String]) -> DomainContext {
        let allText = (history + [text]).joined(separator: " ").lowercased()
        let words = Set(allText.split(separator: " ").map { String($0) })

        // Count keyword matches for each domain
        var scores: [DomainContext.Domain: Int] = [:]

        for (domain, keywords) in domainKeywords {
            let matches = words.intersection(keywords.map { $0.lowercased() })
            if !matches.isEmpty {
                scores[domain] = matches.count
                domainKeywordCounts[domain, default: 0] += matches.count
            }
        }

        // Combine with historical counts
        var combinedScores: [DomainContext.Domain: Float] = [:]
        for domain in DomainContext.Domain.allCases {
            let currentScore = Float(scores[domain] ?? 0)
            let historicalScore = Float(domainKeywordCounts[domain] ?? 0) * 0.5
            combinedScores[domain] = currentScore + historicalScore
        }

        // Find dominant domain
        let sorted = combinedScores.sorted { $0.value > $1.value }
        let primaryDomain = sorted.first?.key ?? .general
        let maxScore = sorted.first?.value ?? 0
        let totalScore = combinedScores.values.reduce(0, +)
        let confidence = totalScore > 0 ? maxScore / totalScore : 1.0

        // Get suggested vocabulary for domain
        let suggestedVocab = Array(domainKeywords[primaryDomain] ?? []).prefix(20)

        return DomainContext(
            primaryDomain: primaryDomain,
            confidence: confidence,
            keywords: Array(words.prefix(10)),
            suggestedVocabulary: Array(suggestedVocab)
        )
    }

    private func detectTopic(from text: String) -> String? {
        // Simple topic detection based on most frequent content words
        let stopWords = Set(["the", "a", "an", "is", "are", "was", "were", "be", "been",
                            "being", "have", "has", "had", "do", "does", "did", "will",
                            "would", "could", "should", "may", "might", "must", "shall",
                            "can", "need", "dare", "ought", "used", "to", "of", "in",
                            "for", "on", "with", "at", "by", "from", "as", "into",
                            "through", "during", "before", "after", "above", "below",
                            "between", "under", "again", "further", "then", "once",
                            "and", "but", "or", "nor", "so", "yet", "both", "either",
                            "neither", "not", "only", "own", "same", "than", "too",
                            "very", "just", "also", "now", "i", "you", "he", "she",
                            "it", "we", "they", "this", "that", "these", "those"])

        let words = text.lowercased()
            .components(separatedBy: .whitespacesAndNewlines)
            .map { $0.trimmingCharacters(in: .punctuationCharacters) }
            .filter { !$0.isEmpty && !stopWords.contains($0) && $0.count > 3 }

        // Count word frequencies
        var wordCounts: [String: Int] = [:]
        for word in words {
            wordCounts[word, default: 0] += 1
        }

        // Return most frequent word as topic
        return wordCounts.max(by: { $0.value < $1.value })?.key
    }

    private func buildDocumentContext(appContext: AppContext?) async -> DocumentContext? {
        guard let context = appContext else { return nil }

        let documentType: DocumentContext.DocumentType
        switch context.appCategory {
        case .terminal:
            documentType = .terminal
        case .email:
            documentType = .email
        case .messaging:
            documentType = .chat
        case .textEditor:
            if context.bundleIdentifier.contains("xcode") ||
               context.bundleIdentifier.contains("vscode") ||
               context.bundleIdentifier.contains("sublime") {
                documentType = .code
            } else {
                documentType = .document
            }
        default:
            documentType = .unknown
        }

        return DocumentContext(
            recentText: "",  // Would need clipboard/accessibility access
            documentType: documentType,
            cursorPosition: .unknown,
            selectedText: nil
        )
    }

    // MARK: - Formatting Methods

    private func formatForTerminal(_ text: String) -> String {
        // Terminal: lowercase, no ending punctuation, command-friendly
        var result = text.lowercased()
        result = result.trimmingCharacters(in: .punctuationCharacters)

        // Convert natural language commands to shell syntax (only at start of text)
        let commandMappings: [(String, String)] = [
            ("list ", "ls "),
            ("change directory to ", "cd "),
            ("go to ", "cd "),
            ("show ", "cat "),
            ("remove ", "rm "),
            ("delete ", "rm "),
            ("copy ", "cp "),
            ("move ", "mv "),
        ]
        for (natural, shell) in commandMappings {
            if result.hasPrefix(natural) {
                result = shell + result.dropFirst(natural.count)
                break  // Only replace the first command verb
            }
        }

        return result
    }

    private func formatForEmail(_ text: String) -> String {
        // Email: proper capitalization, formal tone
        var result = text

        // Ensure first letter is capitalized
        if let first = result.first?.uppercased() {
            result = first + result.dropFirst()
        }

        // Ensure ending punctuation
        if !result.hasSuffix(".") && !result.hasSuffix("!") && !result.hasSuffix("?") {
            result += "."
        }

        return result
    }

    private func formatForMessaging(_ text: String) -> String {
        // Messaging: casual, no period at end (unless multiple sentences)
        var result = text

        // Use NLTokenizer for accurate sentence counting
        // (naive period-splitting breaks on "Dr. Smith", "3.5", "U.S.", etc.)
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = result
        var sentenceCount = 0
        tokenizer.enumerateTokens(in: result.startIndex..<result.endIndex) { _, _ in
            sentenceCount += 1
            return true
        }

        // Remove trailing period for single sentences (casual messaging style)
        if sentenceCount <= 1 && result.hasSuffix(".") {
            result = String(result.dropLast())
        }

        return result
    }

    private func formatForEditor(_ text: String, bundleId: String) -> String {
        // Code editor: preserve technical terms, smart formatting
        var result = text

        // If it looks like a comment, format appropriately
        if result.lowercased().hasPrefix("comment") || result.lowercased().hasPrefix("add comment") {
            result = result
                .replacingOccurrences(of: "comment ", with: "// ", options: .caseInsensitive)
                .replacingOccurrences(of: "add comment ", with: "// ", options: .caseInsensitive)
        }

        return result
    }

    private func formatForBrowser(_ text: String) -> String {
        // Browser: could be search or URL
        var result = text

        // If it sounds like a URL
        if result.lowercased().hasPrefix("go to ") {
            result = result.replacingOccurrences(of: "go to ", with: "", options: .caseInsensitive)
            result = result.replacingOccurrences(of: " ", with: "")
            if !result.contains(".") {
                result += ".com"
            }
        }

        return result
    }

    private func formatDefault(_ text: String) -> String {
        var result = text

        // Basic formatting: capitalize first letter, ensure ending punctuation
        if let first = result.first?.uppercased() {
            result = first + result.dropFirst()
        }

        return result
    }
}
