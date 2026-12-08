import Foundation

/// Multi-pass correction pipeline for transcription enhancement
/// Applies corrections in stages for maximum accuracy
public actor CorrectionPipeline {
    public static let shared = CorrectionPipeline()

    // MARK: - Result Types

    public struct CorrectionResult: Sendable {
        public let originalText: String
        public let correctedText: String
        public let confidence: Float
        public let corrections: [Correction]
        public let alternatives: [Alternative]

        public struct Correction: Sendable {
            public let range: Range<Int>
            public let original: String
            public let corrected: String
            public let type: CorrectionType
            public let confidence: Float
        }

        public enum CorrectionType: String, Sendable {
            case phonetic
            case spelling
            case grammar
            case punctuation
            case capitalization
            case vocabulary
            case contextual
            case userLearned
        }

        public struct Alternative: Sendable {
            public let text: String
            public let confidence: Float
        }
    }

    // MARK: - Correction Stages

    private enum CorrectionStage: Int, CaseIterable {
        case preprocessing = 0
        case phonetic = 1
        case spelling = 2
        case vocabulary = 3
        case grammar = 4
        case punctuation = 5
        case contextual = 6
        case postprocessing = 7
    }

    // MARK: - Phonetic Corrections (Comprehensive)

    private static let phoneticCorrections: [(pattern: String, replacement: String, isRegex: Bool)] = [
        // Contractions without apostrophes
        ("\\bdont\\b", "don't", true),
        ("\\bwont\\b", "won't", true),
        ("\\bcant\\b", "can't", true),
        ("\\bwouldnt\\b", "wouldn't", true),
        ("\\bcouldnt\\b", "couldn't", true),
        ("\\bshouldnt\\b", "shouldn't", true),
        ("\\bdidnt\\b", "didn't", true),
        ("\\bdoesnt\\b", "doesn't", true),
        ("\\bisnt\\b", "isn't", true),
        ("\\bwasnt\\b", "wasn't", true),
        ("\\bwerent\\b", "weren't", true),
        ("\\barent\\b", "aren't", true),
        ("\\bhasnt\\b", "hasn't", true),
        ("\\bhavent\\b", "haven't", true),
        ("\\bhadnt\\b", "hadn't", true),
        ("\\bthats\\b", "that's", true),
        ("\\bwhats\\b", "what's", true),
        ("\\bwhos\\b", "who's", true),
        ("\\bhows\\b", "how's", true),
        ("\\bwheres\\b", "where's", true),
        ("\\btheres\\b", "there's", true),
        ("\\bheres\\b", "here's", true),
        ("\\bits\\s+a\\b", "it's a", true),
        // Only match "lets" -> "let's" when followed by a verb (avoids "the system lets you")
        ("\\blets\\b(?=\\s+(?:go|do|get|try|see|make|take|give|find|start|move|check|say|talk|look|have|be|not|just|all))", "let's", true),
        ("\\byoure\\b", "you're", true),
        ("\\btheyre\\b", "they're", true),
        // Only match "were" -> "we're" at start of sentence (not after they/you/we/noun which is valid past tense)
        ("(?:^|[.!?]\\s+)were\\s+(going|doing|trying|looking|making|getting|coming|having|being|seeing|taking|using)\\b", "we're $1", true),
        ("\\bhes\\b", "he's", true),
        ("\\bshes\\b", "she's", true),
        ("\\bive\\b", "I've", true),
        ("\\byouve\\b", "you've", true),
        ("\\bweve\\b", "we've", true),
        ("\\btheyve\\b", "they've", true),
        ("\\bid\\s+(like|love|want|need|prefer|rather|better)\\b", "I'd $1", true),
        ("\\byoud\\b", "you'd", true),
        ("\\bhed\\b", "he'd", true),
        // Only match shed/wed/ill/hell/shell/well when followed by a verb (avoids corrupting real words)
        ("\\bshed\\b(?=\\s+(?:be|have|do|go|get|need|try|like|love|want|rather|better|never|always|probably))", "she'd", true),
        ("\\bwed\\b(?=\\s+(?:like|love|rather|better|be|have|prefer|need))", "we'd", true),
        ("\\btheyd\\b", "they'd", true),
        ("\\bill\\b(?=\\s+(?:be|have|do|go|get|try|make|take|give|see|need|just|probably|never|always))", "I'll", true),
        ("\\byoull\\b", "you'll", true),
        ("\\bhell\\b(?=\\s+(?:be|have|do|go|get|try|need|never|probably|just))", "he'll", true),
        ("\\bshell\\b(?=\\s+(?:be|have|do|go|get|try|need|never|probably|just))", "she'll", true),
        ("\\bwell\\b(?=\\s+(?:be|have|do|go|get|try|need|never|probably|just|see|take|make))", "we'll", true),
        ("\\btheyll\\b", "they'll", true),

        // Homophones - context-dependent
        ("\\btheir\\s+(going|doing|trying|looking|coming|having|being)\\b", "they're $1", true),
        ("\\bthere\\s+(going|doing|trying|looking|coming|having|being)\\b", "they're $1", true),
        ("\\byour\\s+(going|doing|trying|looking|coming|having|being|welcome)\\b", "you're $1", true),

        // Common Whisper mishearings
        ("\\bluk\\b", "look", true),
        ("\\bluks\\b", "looks", true),
        ("\\bluking\\b", "looking", true),
        ("\\blok\\b", "look", true),
        ("\\bloks\\b", "looks", true),
        ("\\bloking\\b", "looking", true),
        ("\\bsims\\s+t(o|wo|oo)\\s+be\\b", "seems to be", true),
        ("\\bseams\\s+to\\s+be\\b", "seems to be", true),
        ("\\bgud\\b", "good", true),
        ("\\brite\\b", "right", true),
        ("\\bwright\\b", "right", true),
        ("\\bnite\\b", "night", true),
        ("\\blite\\b", "light", true),
        ("\\bmite\\b", "might", true),
        ("\\bwich\\b", "which", true),
        // Removed "witch" -> "which" (too many false positives: "the witch", "witch doctor")
        ("\\bwile\\b", "while", true),
        ("\\bther\\b", "there", true),
        ("\\bwer\\b", "where", true),
        ("\\bwen\\b", "when", true),
        ("\\bwat\\b", "what", true),
        ("\\bhav\\b", "have", true),
        ("\\bthru\\b", "through", true),
        ("\\btho\\b", "though", true),
        ("\\bcuz\\b", "because", true),
        ("\\bbcuz\\b", "because", true),
        ("\\bcoz\\b", "because", true),
        ("\\bur\\b", "your", true),
        // Removed dangerous single-letter replacements (u->you, r->are, n->and, k->okay)
        // that corrupt legitimate uses like "vitamin B", "press R", "plan B", etc.
        ("\\bok\\b", "okay", true),
        ("\\bppl\\b", "people", true),
        ("\\bsmth\\b", "something", true),
        ("\\bsmthing\\b", "something", true),
        ("\\bsumthing\\b", "something", true),
        ("\\bnuthing\\b", "nothing", true),
        ("\\bnuthin\\b", "nothing", true),
        ("\\banythin\\b", "anything", true),
        ("\\beverythin\\b", "everything", true),

        // Informal speech patterns
        ("\\bgonna\\b", "going to", true),
        ("\\bwanna\\b", "want to", true),
        ("\\bgotta\\b", "got to", true),
        ("\\bkinda\\b", "kind of", true),
        ("\\bsorta\\b", "sort of", true),
        ("\\bcoulda\\b", "could have", true),
        ("\\bshoulda\\b", "should have", true),
        ("\\bwoulda\\b", "would have", true),
        ("\\bmusta\\b", "must have", true),
        ("\\boughta\\b", "ought to", true),
        ("\\bhafta\\b", "have to", true),
        ("\\blemme\\b", "let me", true),
        ("\\bgimme\\b", "give me", true),
        ("\\bdunno\\b", "don't know", true),
        // Removed: "aint" -> "isn't" (ain't can mean isn't/aren't/haven't depending on subject)
        ("\\byall\\b", "you all", true),

        // Number/word confusions - very common in Whisper
        // "two/too" before verbs should be "to" (infinitive marker)
        ("\\b(two|too)\\s+(type|write|read|make|do|go|get|see|say|know|take|come|give|find|think|tell|become|show|leave|feel|put|bring|begin|keep|hold|let|seem|help|talk|turn|start|might|try|ask|need|want|work|use|call|move|live|play|look|run|set|open|close|send|build|learn|change|watch|follow|stop|create|speak|add|spend|grow|stand|lose|pay|meet|include|continue|sit|offer|consider|appear|buy|wait|serve|die|expect|reach|remain|suggest|raise|pass|sell|require|report|decide|pull)\\b", "to $2", true),
        ("\\btwo\\s+the\\b", "to the", true),
        ("\\btoo\\s+the\\b", "to the", true),
        ("\\btwo\\s+a\\b", "to a", true),
        ("\\btoo\\s+a\\b", "to a", true),
        ("\\btwo\\s+be\\b", "to be", true),
        ("\\btoo\\s+be\\b", "to be", true),
        ("\\btwo\\s+have\\b", "to have", true),
        ("\\btoo\\s+have\\b", "to have", true),
        ("\\btwo\\s+i\\s+four\\b", "to have", true),  // "two I four" → "to have"
        ("\\btwo\\s+i\\s+for\\b", "to have", true),   // "two I for" → "to have"
        ("\\btwo\\s+eye\\s+four\\b", "to have", true),
        ("\\btwo\\s+i\\b(?=\\s+[a-z])", "to I", true), // preserve if followed by word
        // "for" misheard as preposition
        ("\\bfor\\s+gotten\\b", "forgotten", true),
        ("\\bwon\\s+der\\b", "wonder", true),
        ("\\bfor\\s+ward\\b", "forward", true),
        ("\\bto\\s+gather\\b", "together", true),
        ("\\bwith\\s+out\\b", "without", true),
        ("\\bany\\s+one\\b", "anyone", true),
        ("\\bsome\\s+one\\b", "someone", true),
        ("\\bno\\s+one\\b", "no one", true),  // Keep as two words
        ("\\bevery\\s+one\\b", "everyone", true),
        ("\\bevery\\s+thing\\b", "everything", true),
        ("\\bsome\\s+thing\\b", "something", true),
        ("\\bany\\s+thing\\b", "anything", true),
        ("\\bno\\s+thing\\b", "nothing", true),

        // Removed "headband" -> "headline" (headband is a real word)
        ("\\bnids\\b", "needs", true),
        ("\\bneads\\b", "needs", true),
        ("\\bknees\\b(?=\\s+to\\s+(be|have|do|get|go))", "needs", true),  // "knees to be" → "needs to be"
        // Removed: "leads" -> "needs" (leads is valid: "this leads to be...")
        ("\\bwe\\s+d\\b", "we'd", true),
        ("\\bshe\\s+d\\b", "she'd", true),
        ("\\bhe\\s+d\\b", "he'd", true),

        // Removed: "effect" -> "affect" (too many false positives: "the effect the policy had")
        // Removed: "accept" -> "except" (too many false positives: "I accept that offer")
        // Removed: "then" -> "than" (too many false positives: "then you should...")

        // Marketing/business terms often misheard
        ("\\bgoal-?raterals\\b", "collaterals", true),
        ("\\bgoal\\s+raterals\\b", "collaterals", true),
        ("\\bcall\\s+laterals\\b", "collaterals", true),
        ("\\bco\\s+laterals\\b", "collaterals", true),
        ("\\bcollateral\\s+s\\b", "collaterals", true),
        ("\\bidrs\\b", "ideas", true),
        ("\\bi\\s+drs\\b", "ideas", true),
        ("\\bidr\\b", "idea", true),
        ("\\bide\\s+as\\b", "ideas", true),
        ("\\bid\\s+ears\\b", "ideas", true),
        ("\\bstrategies\\s+goal\\b", "strategies, goal", true),
        ("\\bstrategies\\s+collaterals\\b", "strategies, collaterals", true),
    ]

    // MARK: - Spelling Corrections

    private static let spellingCorrections: [String: String] = [
        // Common typos
        "teh": "the",
        "taht": "that",
        "wiht": "with",
        "adn": "and",
        "hte": "the",
        "fo": "of",
        "ot": "to",
        "ti": "it",
        "si": "is",
        "nto": "not",
        "ont": "not",
        "waht": "what",
        "aobut": "about",
        "becuase": "because",
        "beacuse": "because",
        "definately": "definitely",
        "definitly": "definitely",
        "diffrent": "different",
        "enviroment": "environment",
        "goverment": "government",
        "occured": "occurred",
        "recieve": "receive",
        "seperate": "separate",
        "untill": "until",
        "wich": "which",
        "writting": "writing",

        // Whisper speech-to-text errors
        "nids": "needs",
        "neads": "needs",
        "ned": "need",
        "ned's": "needs",
        // Removed "headband" -> "headline" (headband is a real word)
        "hedline": "headline",
        "hadline": "headline",
        "hed": "head",
        "contexed": "context",
        "contex": "context",
        "contexxt": "context",
        "wer": "were",
        "ware": "were",
        "wher": "where",
        "hav": "have",
        "hve": "have",
        "wuld": "would",
        "cud": "could",
        "shud": "should",
        "sed": "said",
        "sayed": "said",
        "goe": "go",
        "gos": "goes",
        "dose": "does",
        "dosen't": "doesn't",
        "dosent": "doesn't",
    ]

    // MARK: - Pre-compiled Regex Caches

    /// Pre-compiled phonetic correction regexes (avoids recompiling ~175 patterns per call)
    private static let compiledPhoneticRegexes: [(regex: NSRegularExpression, replacement: String)] = {
        phoneticCorrections.compactMap { item in
            guard item.isRegex,
                  let regex = try? NSRegularExpression(pattern: item.pattern, options: .caseInsensitive)
            else { return nil }
            return (regex: regex, replacement: item.replacement)
        }
    }()

    /// Pre-compiled grammar correction regexes
    private static let compiledGrammarRegexes: [(regex: NSRegularExpression, replacement: String)] = {
        grammarPatterns.compactMap { item in
            guard let regex = try? NSRegularExpression(pattern: item.pattern, options: .caseInsensitive)
            else { return nil }
            return (regex: regex, replacement: item.replacement)
        }
    }()

    // MARK: - Grammar Patterns

    private static let grammarPatterns: [(pattern: String, replacement: String)] = [
        // Subject-verb agreement
        ("\\bI\\s+is\\b", "I am"),
        ("\\bI\\s+are\\b", "I am"),
        ("\\byou\\s+is\\b", "you are"),
        ("\\bhe\\s+are\\b", "he is"),
        ("\\bshe\\s+are\\b", "she is"),
        ("\\bit\\s+are\\b", "it is"),
        ("\\bwe\\s+is\\b", "we are"),
        ("\\bthey\\s+is\\b", "they are"),

        // Double negatives (informal)
        ("\\bdon't\\s+got\\s+no\\b", "don't have any"),
        ("\\bain't\\s+got\\s+no\\b", "don't have any"),

        // Common mistakes
        ("\\bcould\\s+of\\b", "could have"),
        ("\\bwould\\s+of\\b", "would have"),
        ("\\bshould\\s+of\\b", "should have"),
        ("\\bmust\\s+of\\b", "must have"),
        ("\\bmight\\s+of\\b", "might have"),

        // Article corrections
        // Article corrections: capture full word to avoid partial matches
        // Exclude all-caps words (likely acronyms where pronunciation varies)
        ("\\ba\\s+([aeiou][a-z]+)\\b", "an $1"),
        ("\\ban\\s+([^aeiou\\sA-Z][a-z]+)\\b", "a $1"),
        // Exceptions: words that look like vowel-start but sound consonant
        ("\\ban\\s+(uni\\w+|euro\\w+|use[drs]?|usu\\w+|utili\\w+)\\b", "a $1"),
        // Exceptions: words that look like consonant-start but sound vowel
        ("\\ba\\s+(hour|honest|honor|honour|heir|herb)\\b", "an $1"),
    ]

    // MARK: - Public API

    /// Process text through the correction pipeline
    public func process(
        text: String,
        context: ContextEngine.EnhancementContext,
        speakerProfile: SpeakerProfile.Profile,
        isFinal: Bool,
        enhancementLevel: VoiceRecognitionEngine.Configuration.EnhancementLevel
    ) async -> CorrectionResult {
        var currentText = text
        var allCorrections: [CorrectionResult.Correction] = []
        var confidence: Float = 1.0

        // Determine which stages to run based on enhancement level
        let stages: [CorrectionStage]
        switch enhancementLevel {
        case .minimal:
            stages = [.preprocessing, .phonetic, .postprocessing]
        case .balanced:
            stages = [.preprocessing, .phonetic, .spelling, .vocabulary, .punctuation, .postprocessing]
        case .aggressive, .adaptive:
            stages = CorrectionStage.allCases
        }

        // Run through selected stages
        for stage in stages {
            let result = await runStage(
                stage,
                text: currentText,
                context: context,
                speakerProfile: speakerProfile,
                isFinal: isFinal
            )
            currentText = result.text
            allCorrections.append(contentsOf: result.corrections)
            confidence *= result.confidence
        }

        // Generate alternatives if confidence is low
        let alternatives: [CorrectionResult.Alternative]
        if confidence < 0.8 {
            alternatives = generateAlternatives(
                original: text,
                corrected: currentText,
                confidence: confidence
            )
        } else {
            alternatives = []
        }

        return CorrectionResult(
            originalText: text,
            correctedText: currentText,
            confidence: confidence,
            corrections: allCorrections,
            alternatives: alternatives
        )
    }

    // MARK: - Stage Processing

    private struct StageResult {
        let text: String
        let corrections: [CorrectionResult.Correction]
        let confidence: Float
    }

    private func runStage(
        _ stage: CorrectionStage,
        text: String,
        context: ContextEngine.EnhancementContext,
        speakerProfile: SpeakerProfile.Profile,
        isFinal: Bool
    ) async -> StageResult {
        switch stage {
        case .preprocessing:
            return preprocessText(text)
        case .phonetic:
            return applyPhoneticCorrections(text)
        case .spelling:
            return applySpellingCorrections(text)
        case .vocabulary:
            return applyVocabularyCorrections(text, profile: speakerProfile)
        case .grammar:
            return applyGrammarCorrections(text)
        case .punctuation:
            return applyPunctuationCorrections(text, context: context)
        case .contextual:
            return await applyContextualCorrections(text, context: context)
        case .postprocessing:
            return postprocessText(text)
        }
    }

    private func preprocessText(_ text: String) -> StageResult {
        var result = text

        // Normalize whitespace
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        result = result.trimmingCharacters(in: .whitespaces)

        return StageResult(text: result, corrections: [], confidence: 1.0)
    }

    private func applyPhoneticCorrections(_ text: String) -> StageResult {
        var result = text
        var corrections: [CorrectionResult.Correction] = []

        for (regex, replacement) in Self.compiledPhoneticRegexes {
            let range = NSRange(result.startIndex..., in: result)
            let matches = regex.matches(in: result, options: [], range: range)

            for match in matches.reversed() {
                if let matchRange = Range(match.range, in: result) {
                    let original = String(result[matchRange])
                    let replaced = regex.stringByReplacingMatches(
                        in: original, options: [],
                        range: NSRange(original.startIndex..., in: original),
                        withTemplate: replacement
                    )
                    let finalReplacement = preserveCase(original: original, replacement: replaced)
                    result.replaceSubrange(matchRange, with: finalReplacement)

                    corrections.append(CorrectionResult.Correction(
                        range: match.range.lowerBound..<match.range.upperBound,
                        original: original,
                        corrected: finalReplacement,
                        type: .phonetic,
                        confidence: 0.9
                    ))
                }
            }
        }

        return StageResult(text: result, corrections: corrections, confidence: corrections.isEmpty ? 1.0 : 0.95)
    }

    private func applySpellingCorrections(_ text: String) -> StageResult {
        var result = text
        var corrections: [CorrectionResult.Correction] = []

        let words = result.components(separatedBy: .whitespacesAndNewlines)
        var offset = 0

        for word in words {
            let cleanWord = word.trimmingCharacters(in: .punctuationCharacters).lowercased()

            if let correction = Self.spellingCorrections[cleanWord] {
                if let range = result.range(of: word, range: result.index(result.startIndex, offsetBy: min(offset, result.count))..<result.endIndex) {
                    let preserved = preserveCase(original: word, replacement: correction)
                    result.replaceSubrange(range, with: preserved)

                    corrections.append(CorrectionResult.Correction(
                        range: offset..<(offset + word.count),
                        original: word,
                        corrected: preserved,
                        type: .spelling,
                        confidence: 0.95
                    ))
                    // Adjust offset for length change from replacement
                    offset += preserved.count + 1
                    continue
                }
            }

            offset += word.count + 1  // +1 for space
        }

        return StageResult(text: result, corrections: corrections, confidence: corrections.isEmpty ? 1.0 : 0.9)
    }

    private func applyVocabularyCorrections(_ text: String, profile: SpeakerProfile.Profile) -> StageResult {
        var result = text
        var corrections: [CorrectionResult.Correction] = []

        // Check against user's correction history
        for entry in profile.correctionHistory {
            guard Self.shouldApplyLearnedCorrection(original: entry.original, corrected: entry.corrected) else {
                continue
            }

            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: entry.original))\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                let range = NSRange(result.startIndex..., in: result)
                if let match = regex.firstMatch(in: result, options: [], range: range),
                   let matchRange = Range(match.range, in: result) {
                    let original = String(result[matchRange])
                    let replacement = preserveCase(original: original, replacement: entry.corrected)
                    result.replaceSubrange(matchRange, with: replacement)

                    corrections.append(CorrectionResult.Correction(
                        range: match.range.lowerBound..<match.range.upperBound,
                        original: original,
                        corrected: replacement,
                        type: .userLearned,
                        confidence: 0.98
                    ))
                }
            }
        }

        return StageResult(text: result, corrections: corrections, confidence: 1.0)
    }

    private func applyGrammarCorrections(_ text: String) -> StageResult {
        var result = text
        var corrections: [CorrectionResult.Correction] = []

        for (regex, replacement) in Self.compiledGrammarRegexes {
            let range = NSRange(result.startIndex..., in: result)
            let matches = regex.matches(in: result, options: [], range: range)

            for match in matches.reversed() {
                if let matchRange = Range(match.range, in: result) {
                    let original = String(result[matchRange])
                    let replaced = regex.stringByReplacingMatches(
                        in: original, options: [],
                        range: NSRange(original.startIndex..., in: original),
                        withTemplate: replacement
                    )
                    result.replaceSubrange(matchRange, with: replaced)

                    corrections.append(CorrectionResult.Correction(
                        range: match.range.lowerBound..<match.range.upperBound,
                        original: original,
                        corrected: replaced,
                        type: .grammar,
                        confidence: 0.85
                    ))
                }
            }
        }

        return StageResult(text: result, corrections: corrections, confidence: corrections.isEmpty ? 1.0 : 0.9)
    }

    private static func shouldApplyLearnedCorrection(original: String, corrected: String) -> Bool {
        let originalWords = original.split { !$0.isLetter && !$0.isNumber }
        let correctedWords = corrected.split { !$0.isLetter && !$0.isNumber }
        guard originalWords.count == 1, correctedWords.count == 1 else { return false }

        let source = String(originalWords[0])
        let replacement = String(correctedWords[0])
        guard source.count >= 5, replacement.count >= 5 else { return false }
        guard !commonEnglishWords.contains(source.lowercased()),
              !commonEnglishWords.contains(replacement.lowercased()) else { return false }
        return true
    }

    private static let commonEnglishWords: Set<String> = [
        "a", "an", "and", "are", "as", "at", "be", "but", "by", "can", "do", "for",
        "from", "go", "had", "has", "have", "he", "her", "his", "how", "i", "if",
        "in", "is", "it", "its", "me", "my", "no", "not", "of", "on", "or", "our",
        "she", "so", "that", "the", "their", "them", "then", "there", "this", "to",
        "was", "we", "what", "when", "where", "which", "who", "why", "will", "with",
        "thank", "thanks", "think", "want", "whatever", "you", "your"
    ]

    private func applyPunctuationCorrections(_ text: String, context: ContextEngine.EnhancementContext) -> StageResult {
        var result = text
        var corrections: [CorrectionResult.Correction] = []

        // Add ending punctuation if missing
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty &&
           !trimmed.hasSuffix(".") &&
           !trimmed.hasSuffix("!") &&
           !trimmed.hasSuffix("?") &&
           !trimmed.hasSuffix(",") {

            // Check context for appropriate punctuation
            let appCategory = context.appContext?.appCategory

            if appCategory == .terminal {
                // No punctuation for terminal
            } else if appCategory == .messaging {
                // Optional punctuation for messaging
            } else {
                // Add period for formal contexts
                if trimmed.split(separator: " ").count > 3 {
                    result = trimmed + "."
                    corrections.append(CorrectionResult.Correction(
                        range: trimmed.count..<(trimmed.count + 1),
                        original: "",
                        corrected: ".",
                        type: .punctuation,
                        confidence: 0.7
                    ))
                }
            }
        }

        // Capitalize first letter
        if let first = result.first, first.isLowercase {
            result = first.uppercased() + result.dropFirst()
            corrections.append(CorrectionResult.Correction(
                range: 0..<1,
                original: String(first),
                corrected: first.uppercased(),
                type: .capitalization,
                confidence: 0.95
            ))
        }

        return StageResult(text: result, corrections: corrections, confidence: 1.0)
    }

    private func applyContextualCorrections(
        _ text: String,
        context: ContextEngine.EnhancementContext
    ) async -> StageResult {
        var result = text
        let corrections: [CorrectionResult.Correction] = []

        // Domain-specific corrections
        switch context.domainContext.primaryDomain {
        case .programming:
            // Convert natural language to code-like terms
            result = result
                .replacingOccurrences(of: "define function", with: "func")
                .replacingOccurrences(of: "define a function", with: "func")
                .replacingOccurrences(of: "for each", with: "forEach")
                .replacingOccurrences(of: "if statement", with: "if")
                .replacingOccurrences(of: "else if", with: "else if")

        case .legal:
            // Legal term capitalization
            let legalTerms = ["plaintiff", "defendant", "court", "judge", "attorney"]
            for term in legalTerms {
                result = result.replacingOccurrences(
                    of: "\\b\(term)\\b",
                    with: term.capitalized,
                    options: .regularExpression
                )
            }

        case .medical:
            // Medical abbreviation expansion
            let medicalAbbrevs = [
                ("\\bpt\\b", "patient"),
                ("\\bdx\\b", "diagnosis"),
                ("\\btx\\b", "treatment"),
                ("\\brx\\b", "prescription"),
                ("\\bhx\\b", "history"),
            ]
            for (pattern, replacement) in medicalAbbrevs {
                if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                    result = regex.stringByReplacingMatches(
                        in: result,
                        options: [],
                        range: NSRange(result.startIndex..., in: result),
                        withTemplate: replacement
                    )
                }
            }

        default:
            break
        }

        return StageResult(text: result, corrections: corrections, confidence: 1.0)
    }

    private func postprocessText(_ text: String) -> StageResult {
        var result = text

        // Final cleanup
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        result = result.trimmingCharacters(in: .whitespaces)

        // Fix common punctuation issues
        result = result
            .replacingOccurrences(of: " ,", with: ",")
            .replacingOccurrences(of: " .", with: ".")
            .replacingOccurrences(of: " !", with: "!")
            .replacingOccurrences(of: " ?", with: "?")
            .replacingOccurrences(of: ",,", with: ",")
            .replacingOccurrences(of: "..", with: ".")

        return StageResult(text: result, corrections: [], confidence: 1.0)
    }

    // MARK: - Helper Methods

    private func preserveCase(original: String, replacement: String) -> String {
        guard !original.isEmpty, !replacement.isEmpty else { return replacement }

        // All uppercase
        if original == original.uppercased() && original != original.lowercased() {
            return replacement.uppercased()
        }

        // First letter uppercase (Title Case)
        if let first = original.first, first.isUppercase {
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        }

        return replacement
    }

    private func generateAlternatives(
        original: String,
        corrected: String,
        confidence: Float
    ) -> [CorrectionResult.Alternative] {
        var alternatives: [CorrectionResult.Alternative] = []

        // Add original as alternative if significantly different
        if original != corrected {
            alternatives.append(CorrectionResult.Alternative(
                text: original,
                confidence: confidence * 0.7
            ))
        }

        // Could add more sophisticated alternative generation here
        // (e.g., using language models, phonetic variations, etc.)

        return alternatives
    }
}
