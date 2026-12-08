import Foundation

/// Advanced Natural Language Command Parser with AI-powered intent recognition
@MainActor
public class NaturalLanguageCommandParser {
    public static let shared = NaturalLanguageCommandParser()

    // MARK: - Context for Parsing

    public struct CommandContext {
        public let appContext: AppContext
        public let recentCommands: [AdvancedCommandEngine.CommandIntent]
        public let selectedText: String?
        public let recentText: String?

        public init(appContext: AppContext,
                   recentCommands: [AdvancedCommandEngine.CommandIntent] = [],
                   selectedText: String? = nil,
                   recentText: String? = nil) {
            self.appContext = appContext
            self.recentCommands = recentCommands
            self.selectedText = selectedText
            self.recentText = recentText
        }
    }

    // MARK: - Intent Patterns

    /// Comprehensive pattern matching with confidence weights
    private struct IntentPattern {
        let intent: AdvancedCommandEngine.CommandIntent
        let patterns: [PatternMatch]
        let extractors: [ParameterExtractor]

        struct PatternMatch {
            let regex: String
            let confidence: Float
            let isExact: Bool  // Exact match vs fuzzy

            init(_ regex: String, confidence: Float = 0.9, exact: Bool = true) {
                self.regex = regex
                self.confidence = confidence
                self.isExact = exact
            }
        }

        struct ParameterExtractor {
            let name: String
            let regex: String
            let group: Int
        }
    }

    /// All intent patterns for command recognition
    private static let intentPatterns: [IntentPattern] = [
        // Delete commands
        IntentPattern(
            intent: .delete,
            patterns: [
                .init("^(scratch that|delete that|erase that|remove that|undo that)$", confidence: 1.0),
                .init("^(scratch|delete|erase|remove)\\s*(it|this)?$", confidence: 0.95),
                .init("^(never mind|forget it|forget that|cancel that)$", confidence: 0.9),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .deleteWords,
            patterns: [
                .init("^(delete|erase|remove)\\s+(last\\s+)?(\\d+|one|two|three|four|five|six|seven|eight|nine|ten)\\s+words?$", confidence: 1.0),
                .init("^(delete|erase|remove)\\s+(the\\s+)?last\\s+(\\d+|one|two|three|four|five)\\s+words?$", confidence: 0.95),
                .init("^(scratch|delete|erase)\\s+(\\d+)$", confidence: 0.85),
            ],
            extractors: [
                .init(name: "count", regex: "(\\d+|one|two|three|four|five|six|seven|eight|nine|ten)", group: 1)
            ]
        ),

        IntentPattern(
            intent: .deleteSentence,
            patterns: [
                .init("^(delete|erase|remove)\\s+(the\\s+)?(last\\s+)?sentence$", confidence: 1.0),
                .init("^(scratch|delete|erase)\\s+(the\\s+)?sentence$", confidence: 0.95),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .deleteParagraph,
            patterns: [
                .init("^(delete|erase|remove)\\s+(the\\s+)?(last\\s+)?paragraph$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .deleteAll,
            patterns: [
                .init("^(delete|erase|remove|clear)\\s+(all|everything)$", confidence: 1.0),
                .init("^(start\\s+over|start\\s+again|begin\\s+again)$", confidence: 0.9),
            ],
            extractors: []
        ),

        // Undo/Redo
        IntentPattern(
            intent: .undo,
            patterns: [
                .init("^(undo|go\\s+back|take\\s+back|revert)$", confidence: 1.0),
                .init("^undo\\s+(that|it|last)$", confidence: 0.95),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .redo,
            patterns: [
                .init("^(redo|go\\s+forward)$", confidence: 1.0),
            ],
            extractors: []
        ),

        // Navigation
        IntentPattern(
            intent: .newLine,
            patterns: [
                .init("^(new\\s+line|next\\s+line|line\\s+break|enter|return)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .newParagraph,
            patterns: [
                .init("^(new\\s+paragraph|next\\s+paragraph|paragraph\\s+break)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .tab,
            patterns: [
                .init("^(tab|indent)$", confidence: 1.0),
            ],
            extractors: []
        ),

        // Selection
        IntentPattern(
            intent: .selectAll,
            patterns: [
                .init("^(select\\s+all|highlight\\s+all)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .selectSentence,
            patterns: [
                .init("^(select|highlight)\\s+(the\\s+)?(last\\s+)?sentence$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .selectParagraph,
            patterns: [
                .init("^(select|highlight)\\s+(the\\s+)?(last\\s+)?paragraph$", confidence: 1.0),
            ],
            extractors: []
        ),

        // Formatting
        IntentPattern(
            intent: .bold,
            patterns: [
                .init("^(make\\s+(it\\s+|this\\s+)?bold|bold(\\s+this)?|bold\\s+it)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .italic,
            patterns: [
                .init("^(make\\s+(it\\s+|this\\s+)?italic|italicize(\\s+this)?|italic(\\s+it)?)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .underline,
            patterns: [
                .init("^(make\\s+(it\\s+|this\\s+)?underline|underline(\\s+this)?|underline(\\s+it)?)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .heading,
            patterns: [
                .init("^(make\\s+(it\\s+|this\\s+)?(a\\s+)?heading|heading(\\s+this)?|make\\s+heading)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .bulletList,
            patterns: [
                .init("^(make\\s+(a\\s+)?bullet(ed)?\\s+list|bullet(\\s+list)?|bullets?)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .numberedList,
            patterns: [
                .init("^(make\\s+(a\\s+)?numbered\\s+list|numbered\\s+list|number(ed)?\\s+list)$", confidence: 1.0),
            ],
            extractors: []
        ),

        // AI Operations
        IntentPattern(
            intent: .fixGrammar,
            patterns: [
                .init("^(fix|improve|correct)\\s+(the\\s+)?grammar$", confidence: 1.0),
                .init("^(make\\s+(it\\s+)?better|improve\\s+(it|this))$", confidence: 0.85),
                .init("^(fix\\s+it|correct\\s+it)$", confidence: 0.8),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .fixSpelling,
            patterns: [
                .init("^(fix|correct)\\s+(the\\s+)?spelling$", confidence: 1.0),
                .init("^(spell\\s+check|check\\s+spelling)$", confidence: 0.95),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .makeFormal,
            patterns: [
                .init("^(make\\s+(it\\s+|this\\s+)?formal|formalize(\\s+it)?|formal(\\s+tone)?)$", confidence: 1.0),
                .init("^(make\\s+(it\\s+)?professional|professional(\\s+tone)?)$", confidence: 0.95),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .makeCasual,
            patterns: [
                .init("^(make\\s+(it\\s+|this\\s+)?casual|casualize(\\s+it)?|casual(\\s+tone)?)$", confidence: 1.0),
                .init("^(make\\s+(it\\s+)?friendly|friendly(\\s+tone)?)$", confidence: 0.95),
                .init("^(make\\s+(it\\s+)?informal|informal(\\s+tone)?)$", confidence: 0.9),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .summarize,
            patterns: [
                .init("^(summarize(\\s+this)?|summary|make\\s+(it\\s+)?shorter|shorten(\\s+it)?|condense(\\s+it)?)$", confidence: 1.0),
                .init("^(tldr|tl;dr|too\\s+long)$", confidence: 0.9),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .expand,
            patterns: [
                .init("^(expand(\\s+this)?|elaborate(\\s+on\\s+this)?|make\\s+(it\\s+)?longer|add\\s+more\\s+detail)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .simplify,
            patterns: [
                .init("^(simplify(\\s+this)?|make\\s+(it\\s+)?simpler|simple)$", confidence: 1.0),
                .init("^(make\\s+(it\\s+)?easier|easier\\s+to\\s+read)$", confidence: 0.9),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .rewrite,
            patterns: [
                .init("^(rewrite(\\s+this)?|rephrase(\\s+this)?|say\\s+(it\\s+)?differently)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .translate,
            patterns: [
                .init("^translate\\s+to\\s+(\\w+)$", confidence: 1.0),
                .init("^(say\\s+(it\\s+)?in|convert\\s+to)\\s+(\\w+)$", confidence: 0.9),
                .init("^(in\\s+)?(spanish|french|german|italian|portuguese|chinese|japanese|korean|hindi|arabic)$", confidence: 0.85),
            ],
            extractors: [
                .init(name: "language", regex: "(spanish|french|german|italian|portuguese|chinese|japanese|korean|hindi|arabic|\\w+)$", group: 1)
            ]
        ),

        IntentPattern(
            intent: .explain,
            patterns: [
                .init("^(explain(\\s+this)?|what\\s+does\\s+this\\s+mean)$", confidence: 1.0),
            ],
            extractors: []
        ),

        // Clipboard
        IntentPattern(
            intent: .copy,
            patterns: [
                .init("^(copy(\\s+this)?|copy\\s+it)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .cut,
            patterns: [
                .init("^(cut(\\s+this)?|cut\\s+it)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .paste,
            patterns: [
                .init("^(paste|paste\\s+it)$", confidence: 1.0),
            ],
            extractors: []
        ),

        // Control
        IntentPattern(
            intent: .confirm,
            patterns: [
                .init("^(yes|confirm|okay|ok|do\\s+it|go\\s+ahead|sure|correct)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .cancel,
            patterns: [
                .init("^(no|cancel|stop|don't|nevermind|abort)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .help,
            patterns: [
                .init("^(help|what\\s+can\\s+(you|i)\\s+(do|say)|commands|options)$", confidence: 1.0),
            ],
            extractors: []
        ),

        IntentPattern(
            intent: .repeat_last,
            patterns: [
                .init("^(repeat|again|do\\s+it\\s+again|same\\s+thing)$", confidence: 1.0),
            ],
            extractors: []
        ),

        // Replace
        IntentPattern(
            intent: .replace,
            patterns: [
                .init("^(replace|change|swap)\\s+(.+)\\s+(with|to)\\s+(.+)$", confidence: 1.0),
                .init("^(not\\s+(.+)\\s+but\\s+(.+))$", confidence: 0.9),
            ],
            extractors: [
                .init(name: "target", regex: "(?:replace|change|swap)\\s+(.+?)\\s+(?:with|to)", group: 1),
                .init(name: "replacement", regex: "(?:with|to)\\s+(.+)$", group: 1)
            ]
        ),
    ]

    // MARK: - Mishearing Corrections

    /// Common speech-to-text mishearings mapped to correct commands
    private static let mishearingCorrections: [String: String] = [
        // "delete" mishearings
        "the lead": "delete", "to lead": "delete", "elite": "delete", "dilate": "delete",
        "the late": "delete", "deal it": "delete",

        // "erase" mishearings
        "a race": "erase", "it is": "erase", "arrays": "erase", "arise": "erase",
        "a raise": "erase", "iris": "erase", "air race": "erase",

        // "scratch that" mishearings
        "stretch that": "scratch that", "sketch that": "scratch that",
        "catch that": "scratch that", "scotch that": "scratch that",
        "snatch that": "scratch that", "match that": "scratch that",

        // "undo" mishearings
        "on do": "undo", "un do": "undo", "and do": "undo", "onto": "undo",
        "on due": "undo", "undue": "undo",

        // "redo" mishearings
        "re do": "redo", "read do": "redo", "we do": "redo",

        // "summarize" mishearings
        "some arise": "summarize", "summer eyes": "summarize", "summer rise": "summarize",
        "summarise": "summarize", "summaries": "summarize",

        // "improve" mishearings
        "in prove": "improve", "im prove": "improve", "i'm prove": "improve",

        // "grammar" mishearings
        "grandma": "grammar", "grammer": "grammar",

        // "formal" mishearings
        "for mall": "formal", "for mal": "formal", "formerly": "formal",

        // "casual" mishearings
        "cash you all": "casual", "catch you all": "casual", "cashew all": "casual",

        // "bold" mishearings
        "bald": "bold", "bowled": "bold", "build": "bold",

        // "italic" mishearings
        "a tallic": "italic", "italics": "italic", "it alex": "italic",

        // "paragraph" mishearings
        "para graph": "paragraph", "pair a graph": "paragraph",

        // "sentence" mishearings
        "scent hence": "sentence", "sent hence": "sentence",

        // "translate" mishearings
        "trans late": "translate", "trans laid": "translate",

        // "expand" mishearings
        "ex panned": "expand", "expend": "expand",

        // Numbers for delete word count
        "won": "one", "to": "two", "too": "two", "tree": "three",
        "for": "four", "fore": "four", "fife": "five", "sex": "six",
    ]

    // MARK: - Public API

    /// Parse command from natural language input
    public func parseCommand(text: String, context: CommandContext) async -> AdvancedCommandEngine.RecognizedCommand {
        let normalizedText = normalizeText(text)

        // Try exact pattern matching first
        if let match = matchPatterns(normalizedText) {
            let parameters = extractParameters(normalizedText, pattern: match.pattern)
            return AdvancedCommandEngine.RecognizedCommand(
                intent: match.intent,
                confidence: match.confidence,
                rawText: text,
                parameters: parameters,
                alternatives: findAlternatives(normalizedText, excluding: match.intent)
            )
        }

        // Try fuzzy matching
        if let fuzzyMatch = fuzzyMatchCommand(normalizedText) {
            return AdvancedCommandEngine.RecognizedCommand(
                intent: fuzzyMatch.intent,
                confidence: fuzzyMatch.confidence * 0.85, // Reduce confidence for fuzzy
                rawText: text,
                parameters: [:],
                alternatives: findAlternatives(normalizedText, excluding: fuzzyMatch.intent)
            )
        }

        // Try phonetic matching
        if let phoneticMatch = phoneticMatchCommand(normalizedText) {
            return AdvancedCommandEngine.RecognizedCommand(
                intent: phoneticMatch.intent,
                confidence: phoneticMatch.confidence * 0.75, // Lower confidence for phonetic
                rawText: text,
                parameters: [:],
                alternatives: findAlternatives(normalizedText, excluding: phoneticMatch.intent)
            )
        }

        // No match found - return with very low confidence
        return AdvancedCommandEngine.RecognizedCommand(
            intent: .help, // Default to help
            confidence: 0.1,
            rawText: text,
            parameters: [:],
            alternatives: suggestCommands(normalizedText)
        )
    }

    // MARK: - Private Methods

    private func normalizeText(_ text: String) -> String {
        var normalized = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // Apply mishearing corrections
        for (wrong, correct) in Self.mishearingCorrections {
            normalized = normalized.replacingOccurrences(of: wrong, with: correct)
        }

        // Remove filler words
        let fillers = ["um", "uh", "like", "you know", "basically", "actually", "please", "can you", "could you"]
        for filler in fillers {
            normalized = normalized.replacingOccurrences(of: filler + " ", with: "")
            normalized = normalized.replacingOccurrences(of: " " + filler, with: "")
        }

        // Normalize whitespace
        while normalized.contains("  ") {
            normalized = normalized.replacingOccurrences(of: "  ", with: " ")
        }

        return normalized
    }

    private struct PatternMatchResult {
        let intent: AdvancedCommandEngine.CommandIntent
        let confidence: Float
        let pattern: IntentPattern
    }

    private func matchPatterns(_ text: String) -> PatternMatchResult? {
        for intentPattern in Self.intentPatterns {
            for patternMatch in intentPattern.patterns {
                if let regex = try? NSRegularExpression(pattern: patternMatch.regex, options: .caseInsensitive) {
                    let range = NSRange(text.startIndex..., in: text)
                    if regex.firstMatch(in: text, options: [], range: range) != nil {
                        return PatternMatchResult(
                            intent: intentPattern.intent,
                            confidence: patternMatch.confidence,
                            pattern: intentPattern
                        )
                    }
                }
            }
        }
        return nil
    }

    private func extractParameters(_ text: String, pattern: IntentPattern) -> [String: String] {
        var parameters: [String: String] = [:]

        for extractor in pattern.extractors {
            if let regex = try? NSRegularExpression(pattern: extractor.regex, options: .caseInsensitive) {
                let range = NSRange(text.startIndex..., in: text)
                if let match = regex.firstMatch(in: text, options: [], range: range),
                   extractor.group < match.numberOfRanges,
                   let valueRange = Range(match.range(at: extractor.group), in: text) {
                    var value = String(text[valueRange])

                    // Convert word numbers to digits
                    let numberWords = ["one": "1", "two": "2", "three": "3", "four": "4", "five": "5",
                                      "six": "6", "seven": "7", "eight": "8", "nine": "9", "ten": "10"]
                    if let digit = numberWords[value.lowercased()] {
                        value = digit
                    }

                    parameters[extractor.name] = value
                }
            }
        }

        return parameters
    }

    private func fuzzyMatchCommand(_ text: String) -> PatternMatchResult? {
        var bestMatch: (intent: AdvancedCommandEngine.CommandIntent, confidence: Float)?

        for intentPattern in Self.intentPatterns {
            for patternMatch in intentPattern.patterns {
                // Extract just the key words from the pattern
                let patternText = patternMatch.regex
                    .replacingOccurrences(of: "^", with: "")
                    .replacingOccurrences(of: "$", with: "")
                    .replacingOccurrences(of: "\\s+", with: " ")
                    .replacingOccurrences(of: "(", with: "")
                    .replacingOccurrences(of: ")", with: "")
                    .replacingOccurrences(of: "?", with: "")
                    .replacingOccurrences(of: "|", with: " ")

                // Calculate similarity
                let similarity = FuzzyMatcher.similarity(text, patternText)

                if similarity > 0.7 {
                    let confidence = Float(similarity) * patternMatch.confidence
                    if bestMatch == nil || confidence > bestMatch!.confidence {
                        bestMatch = (intentPattern.intent, confidence)
                    }
                }
            }
        }

        if let match = bestMatch {
            return PatternMatchResult(
                intent: match.intent,
                confidence: match.confidence,
                pattern: Self.intentPatterns.first { $0.intent == match.intent }!
            )
        }

        return nil
    }

    private func phoneticMatchCommand(_ text: String) -> PatternMatchResult? {
        let textSoundex = PhoneticMatcher.phraseSoundex(text)

        for intentPattern in Self.intentPatterns {
            for patternMatch in intentPattern.patterns {
                // Get key words from pattern
                let keyWords = patternMatch.regex
                    .replacingOccurrences(of: "^", with: "")
                    .replacingOccurrences(of: "$", with: "")
                    .components(separatedBy: CharacterSet.alphanumerics.inverted)
                    .filter { !$0.isEmpty && $0.count > 2 }

                let patternSoundex = keyWords.map { PhoneticMatcher.soundex($0) }

                // Check for matching soundex codes
                let matchCount = textSoundex.filter { patternSoundex.contains($0) }.count
                let matchRatio = Float(matchCount) / Float(max(1, patternSoundex.count))

                if matchRatio >= 0.6 {
                    return PatternMatchResult(
                        intent: intentPattern.intent,
                        confidence: matchRatio * patternMatch.confidence,
                        pattern: intentPattern
                    )
                }
            }
        }

        return nil
    }

    private func findAlternatives(
        _ text: String,
        excluding: AdvancedCommandEngine.CommandIntent
    ) -> [AdvancedCommandEngine.CommandAlternative] {
        var alternatives: [AdvancedCommandEngine.CommandAlternative] = []

        for intentPattern in Self.intentPatterns where intentPattern.intent != excluding {
            for patternMatch in intentPattern.patterns {
                let patternText = patternMatch.regex
                    .replacingOccurrences(of: "^", with: "")
                    .replacingOccurrences(of: "$", with: "")

                let similarity = FuzzyMatcher.similarity(text, patternText)

                if similarity > 0.5 {
                    alternatives.append(AdvancedCommandEngine.CommandAlternative(
                        intent: intentPattern.intent,
                        confidence: Float(similarity) * patternMatch.confidence,
                        display: intentPattern.intent.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
                    ))
                }
            }
        }

        // Sort by confidence and take top 3
        return alternatives
            .sorted { $0.confidence > $1.confidence }
            .prefix(3)
            .map { $0 }
    }

    private func suggestCommands(_ text: String) -> [AdvancedCommandEngine.CommandAlternative] {
        // Suggest most common commands when no match
        let commonCommands: [AdvancedCommandEngine.CommandIntent] = [
            .delete, .undo, .fixGrammar, .summarize, .newLine
        ]

        return commonCommands.map { intent in
            AdvancedCommandEngine.CommandAlternative(
                intent: intent,
                confidence: 0.3,
                display: intent.rawValue.replacingOccurrences(of: "_", with: " ").capitalized
            )
        }
    }
}
