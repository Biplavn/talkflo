import Foundation

actor TextProcessor {
    static let shared = TextProcessor()

    // Filler words to remove
    private static let fillerWords = [
        "um", "uh", "er", "ah", "like", "you know", "basically",
        "actually", "literally", "I mean", "sort of", "kind of",
        "right", "so yeah", "yeah so", "well um", "well uh"
    ]

    // Common Whisper misspellings to autocorrect
    private static let spellingCorrections: [String: String] = [
        // Common word misspellings
        "coffi": "coffee",
        "coffe": "coffee",
        "coffey": "coffee",
        "teh": "the",
        "hte": "the",
        "taht": "that",
        "waht": "what",
        "becuase": "because",
        "beacuse": "because",
        "recieve": "receive",
        "reciept": "receipt",
        "definately": "definitely",
        "seperate": "separate",
        "occured": "occurred",
        "untill": "until",
        "thier": "their",
        "wierd": "weird",
        "truely": "truly",
        "occassion": "occasion",
        "accomodate": "accommodate",
        "necesary": "necessary",
        "goverment": "government",
        "enviroment": "environment",
        "tommorow": "tomorrow",
        "calender": "calendar",
        "embarass": "embarrass",
        "harrass": "harass",
        "millenium": "millennium",
        "miniscule": "minuscule",
        "momento": "memento",
        "pasttime": "pastime",
        "playwrite": "playwright",
        "publically": "publicly",
        "supercede": "supersede",
        "threshhold": "threshold",
        "saught": "sought",
        "nided": "needed",
        "neaded": "needed",

        // Additional common misspellings
        "alot": "a lot",
        "alright": "all right",
        "beleive": "believe",
        "concious": "conscious",
        "existance": "existence",
        "foriegn": "foreign",
        "freind": "friend",
        "gaurd": "guard",
        "guidence": "guidance",
        "hieght": "height",
        "independant": "independent",
        "judgement": "judgment",
        "knowlege": "knowledge",
        "liason": "liaison",
        "maintainance": "maintenance",
        "mischievious": "mischievous",
        "noticable": "noticeable",
        "occurence": "occurrence",
        "perseverance": "perseverance",
        "priviledge": "privilege",
        "pronounciation": "pronunciation",
        "questionaire": "questionnaire",
        "recomend": "recommend",
        "refered": "referred",
        "relevent": "relevant",
        "resistence": "resistance",
        "sargent": "sergeant",
        "sieze": "seize",
        "successfull": "successful",
        "tendancy": "tendency",
        "therefor": "therefore",
        "tounge": "tongue",
        "transfered": "transferred",
        "underate": "underrate",
        "vaccuum": "vacuum",
        "villian": "villain",
        "wether": "whether",
        "writting": "writing",

        // Common Whisper transcription errors (pronunciation-based)
        "annunciation": "enunciation",  // Common confusion
        "pronouncation": "pronunciation",
        "articualtion": "articulation",
        "enuncation": "enunciation",
        "articulation": "articulation",
        "diction": "diction",
        "elocution": "elocution",

        // NOTE: Informal speech patterns (gonna, wanna, etc.) are intentionally NOT corrected here.
        // They are handled context-awarely by the LLM post-processor which decides based on
        // the active app whether to formalize or preserve casual speech.

        // NOTE: Homophones (won/one, too/two, for/four, etc.) are intentionally NOT corrected here.
        // These require sentence-level context to resolve correctly and are handled by the
        // LLM post-processor. Rule-based homophone correction causes more errors than it fixes.
        // Examples of why: "He won the game" → "He one the game" ❌
        //                  "I need to go" → "I need two go" ❌

        // Only unambiguous possessive corrections (no context needed)
        "their's": "theirs",
        "your's": "yours",
        "whose's": "whose",
    ]

    // ===========================================
    // HINGLISH MISHEARING CORRECTIONS
    // Only applied for explicit As It Is mixed-language styles.
    // These are kept separate to avoid interfering with English or Native Hindi.
    // ===========================================
    private static let hinglishCorrections: [String: String] = [
        // "Khana" (food) mishearings
        "khanakar": "khana kar",
        "kana": "khana",
        "kaana": "khana",
        "ghana": "khana",
        "khanna": "khana",
        "khaana": "khana",

        // "Kha" (eat) mishearings - only unambiguous ones
        "kah": "kha",
        "khah": "kha",

        // "lete hai" / "leta hai" (let's take/do) mishearings
        "khaled": "lete hai",
        "khalid": "lete hai",
        "latte": "lete",
        "leti": "lete",
        "late hai": "lete hai",
        "letter hai": "lete hai",
        "let the high": "lete hai",
        "let a high": "leta hai",

        // "hai" (is/are) mishearings
        "high": "hai",
        "hye": "hai",

        // "hain" (are - plural) mishearings
        "hain't": "hain",
        "hane": "hain",

        // "kaise" (how) mishearings
        "case a": "kaise",
        "casey": "kaise",
        "kasey": "kaise",

        // "kya" (what) mishearings
        "kia": "kya",
        "kiya": "kya",
        "quia": "kya",

        // "kar" (do) mishearings
        "curr": "kar",
        "kerr": "kar",

        // "raha/rahi/rahe" (continuous tense) mishearings
        "ra ha": "raha",
        "ra hi": "rahi",
        "ra hay": "rahe",

        // "aur" (and) mishearings - only unambiguous ones
        "oar": "aur",
        "ore": "aur",

        // "mein" (in/I) mishearings - only unambiguous ones
        "mein": "mein",

        // "tum" (you) mishearings
        "tomb": "tum",

        // "hum" (we) mishearings - only unambiguous ones
        "hom": "hum",

        // "woh/wo" (he/she/that) mishearings
        "woe": "woh",

        // "nahi" (no/not) mishearings
        "nah he": "nahi",
        "na hi": "nahi",
        "nai": "nahi",

        // "abhi" (now) mishearings
        "a bee": "abhi",
        "abbey": "abhi",
        "ab hi": "abhi",

        // "bahut" (very/much) mishearings
        "ba hoot": "bahut",
        "bout": "bahut",

        // "accha" (good/okay) mishearings
        "a cha": "accha",
        "atcha": "accha",
        "achha": "accha",

        // "theek" (okay/fine) mishearings
        "teak": "theek",

        // "dekho" (look/see) mishearings
        "deco": "dekho",
        "deck o": "dekho",

        // "suno" (listen) mishearings
        "soon o": "suno",
        "sue no": "suno",

        // "jao" (go) mishearings
        "jaoo": "jao",

        // "aao" (come) mishearings
        "aow": "aao",

        // "karo" (do - imperative) mishearings
        "car o": "karo",
        "caro": "karo",

        // "bolo" (speak/say) mishearings
        "bow low": "bolo",

        // "milte" (meet) mishearings
        "mill te": "milte",
        "milt e": "milte",

        // "chalte" (go/walk) mishearings
        "chal te": "chalte",
        "shall te": "chalte",

        // Common phrase corrections
        "khanakar.kana": "khana kha",
        "khanakar kana": "khana kha",
        "kana khaled": "kha lete hai",
        "kana kha": "khana kha",

        // "namaste" mishearings
        "nama stay": "namaste",
        "namo stay": "namaste",
        "no mistake": "namaste",

        // "dhanyavaad" (thank you) mishearings
        "done ya wad": "dhanyavaad",
        "than ya wad": "dhanyavaad",

        // "kripya" (please) mishearings
        "creep ya": "kripya",
        "kripia": "kripya",
    ]

    // Hinglish phrase corrections (applied before word corrections)
    // These handle common Whisper mishearings when it tries to map Hindi to English words
    private static let hinglishPhraseCorrections: [(String, String)] = [
        // Original mishearings
        ("khanakar.kana khaled", "khana kha lete hai"),
        ("khanakar kana khaled", "khana kha lete hai"),
        ("khanakar.kana", "khana kha"),
        ("khanakar kana", "khana kha"),
        ("kana khaled", "kha lete hai"),

        // Extreme English mishearings for "khana kha lete hai"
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

        // Other common extreme mishearings for Hindi phrases
        ("gonna gonna", "khana khana"),
        ("gonna cut", "khana kha"),
        ("gonna car", "khana kar"),
        ("cut the high", "kha lete hai"),
        ("cut late high", "kha lete hai"),
        ("cut lately", "kha lete"),
        ("gonna cut lately", "khana kha lete"),

        // "kaise ho" mishearings
        ("case a hoe", "kaise ho"),
        ("casey hoe", "kaise ho"),
        ("case who", "kaise ho"),

        // "kya kar rahe ho" mishearings
        ("care car raw who", "kya kar rahe ho"),
        ("gear car raw who", "kya kar rahe ho"),
        ("care car", "kya kar"),

        // "theek hai" mishearings
        ("take high", "theek hai"),
        ("tick high", "theek hai"),
        ("tea kai", "theek hai"),

        // "accha" mishearings
        ("a char", "accha"),
        ("archer", "accha"),
        ("i char", "accha"),

        // "bahut accha" mishearings
        ("but archer", "bahut accha"),
        ("boot archer", "bahut accha"),
        ("ba hoot a char", "bahut accha"),

        // "namaste" mishearings
        ("no mistake", "namaste"),
        ("nama stay", "namaste"),
        ("namo stay", "namaste"),
        ("gnome a stay", "namaste"),

        // "shukriya" (thank you) mishearings
        ("sugar yeah", "shukriya"),
        ("shook ria", "shukriya"),
        ("sugar ia", "shukriya"),

        // "haan" (yes) mishearings
        ("han", "haan"),
        ("hahn", "haan"),
        ("hon", "haan"),

        // "nahi" (no) mishearings
        ("nah he", "nahi"),
        ("na hi", "nahi"),
        ("nay", "nahi"),
        ("neigh", "nahi"),

        // "aap" (you formal) mishearings
        ("up", "aap"),
        ("app", "aap"),

        // "main" (I) mishearings
        ("main", "main"),  // This is actually correct in Hinglish context
        ("may", "mai"),

        // Common verbs
        ("car now", "karo"),
        ("car oh", "karo"),
        ("bolo", "bolo"),
        ("bowl oh", "bolo"),
        ("jail", "jao"),
        ("jaw oh", "jao"),
        ("i oh", "aao"),
        ("a ow", "aao"),
    ]

    // Pre-compiled filler word regexes (compiled once at init)
    private static let fillerWordRegexes: [(word: String, regex: NSRegularExpression)] = {
        fillerWords.compactMap { word in
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: word))\\b[,]?\\s*"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                return (word, regex)
            }
            return nil
        }
    }()

    /// Pre-compiled spelling correction regexes (avoids NSRegularExpression in loop)
    private static let compiledSpellingRegexes: [(regex: NSRegularExpression, correction: String)] = {
        spellingCorrections.compactMap { misspelling, correction in
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: misspelling))\\b"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
            return (regex: regex, correction: correction)
        }
    }()

    /// Pre-compiled Hinglish correction regexes (avoids NSRegularExpression in loop)
    private static let compiledHinglishRegexes: [(regex: NSRegularExpression, correction: String)] = {
        hinglishCorrections.compactMap { misspelling, correction in
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: misspelling))\\b"
            guard let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) else { return nil }
            return (regex: regex, correction: correction)
        }
    }()

    // Pre-compiled speech pattern regexes
    private static let speechPatternRegexes: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            ("\\s+", " "),                           // Multiple spaces
            ("\\b(\\w+)\\s+\\1\\b", "$1"),          // Repeated words
            ("\\s+([.,!?;:])", "$1"),               // Space before punctuation
            ("([.,!?;:])(?=[A-Za-z])", "$1 "),     // Missing space after punctuation
        ]
        return patterns.compactMap { pattern, replacement in
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                return (regex, replacement)
            }
            return nil
        }
    }()

    // Pre-compiled correction patterns
    private static let correctionRegexes: [(regex: NSRegularExpression, replacement: String)] = {
        let patterns: [(String, String)] = [
            ("(\\w+)\\s+actually\\s+(\\w+)", "$2"),     // "word actually correction"
            ("(\\w+)\\s+I mean\\s+(\\w+)", "$2"),       // "word I mean correction"
            ("(\\w+)\\s+(no wait|no,?)\\s+(\\w+)", "$3") // "word no correction"
        ]
        return patterns.compactMap { pattern, replacement in
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                return (regex, replacement)
            }
            return nil
        }
    }()

    // Pre-compiled question pattern regex
    private static let questionPatternRegex: NSRegularExpression? = {
        try? NSRegularExpression(
            pattern: "^(what|where|when|who|why|how)\\b|^(is|are|do|does|can|could|would|should|will|have|has|did)\\s+(i|you|we|they|he|she|it|this|that|there)\\b",
            options: .caseInsensitive
        )
    }()

    // Pre-compiled sentence capitalization regex
    private static let sentenceCapitalizationRegex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: "([.!?])\\s+(\\w)")
    }()

    // Pre-compiled comma spacing regex
    private static let commaSpacingRegex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: ",([A-Za-z])")
    }()

    // Pre-compiled period spacing regex
    private static let periodSpacingRegex: NSRegularExpression? = {
        try? NSRegularExpression(pattern: "\\.([A-Z])")
    }()

    func processText(_ text: String) async -> String {
        var result = text

        let settings = await MainActor.run { AppState.shared.settings }

        // Fix common Whisper misspellings FIRST (English corrections - always apply)
        result = fixSpellingErrors(result)

        // Apply Hinglish corrections only for explicit chat-style preservation.
        // Native Hindi can remain Hindi-native; Auto should not mutate normal English.
        let shouldApplyHinglishCorrections =
            settings.language == "hinglish" ||
            (settings.transcriptionMode == .codeSwitch && settings.asItIsSpokenStyle != .english)
        if shouldApplyHinglishCorrections {
            result = applyHinglishCorrections(result)
        }

        // Remove filler words
        if settings.removeFillerWords {
            result = removeFillers(result)
        }

        // Apply snippet replacements
        result = await applySnippets(result, snippets: settings.snippets)

        // Apply custom dictionary
        result = await applyCustomDictionary(result, dictionary: settings.customDictionary)

        // Auto punctuation
        if settings.autoPunctuation {
            result = addPunctuation(result)
        }

        // Auto capitalization
        if settings.autoCapitalization {
            result = capitalizeText(result)
        }

        // Clean up speech patterns
        result = cleanSpeechPatterns(result)

        // Handle mid-sentence corrections (e.g., "let's meet at 2 actually 3")
        result = handleCorrections(result)

        return result.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Apply Hinglish-specific corrections for explicit As It Is mixed-language output.
    private func applyHinglishCorrections(_ text: String) -> String {
        var result = text

        // First apply phrase-level corrections (order matters)
        for (wrong, correct) in Self.hinglishPhraseCorrections {
            if let range = result.range(of: wrong, options: .caseInsensitive) {
                result.replaceSubrange(range, with: correct)
            }
        }

        // Then apply word-level corrections (using pre-compiled regexes)
        for (regex, correction) in Self.compiledHinglishRegexes {
            let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
            for match in matches.reversed() {
                if let range = Range(match.range, in: result) {
                    let original = String(result[range])
                    let replacement = matchCase(original: original, replacement: correction)
                    result.replaceSubrange(range, with: replacement)
                }
            }
        }

        // Clean up double spaces (don't strip ALL periods — that destroys English sentence structure)
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }

        return result.trimmingCharacters(in: .whitespaces)
    }

    /// Fix common Whisper misspellings
    private func fixSpellingErrors(_ text: String) -> String {
        var result = text

        // Use pre-compiled regexes to avoid NSRegularExpression creation in loop
        for (regex, correction) in Self.compiledSpellingRegexes {
            let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))
            for match in matches.reversed() {
                if let range = Range(match.range, in: result) {
                    let original = String(result[range])
                    let replacement = matchCase(original: original, replacement: correction)
                    result.replaceSubrange(range, with: replacement)
                }
            }
        }

        return result
    }

    /// Match the case pattern of the original word to the replacement
    private func matchCase(original: String, replacement: String) -> String {
        if original.allSatisfy({ $0.isUppercase }) {
            // ALL CAPS
            return replacement.uppercased()
        } else if original.first?.isUppercase == true {
            // Title Case
            return replacement.prefix(1).uppercased() + replacement.dropFirst()
        } else {
            // lowercase
            return replacement.lowercased()
        }
    }

    private func removeFillers(_ text: String) -> String {
        var result = text

        // Use pre-compiled regexes for efficiency
        for (_, regex) in Self.fillerWordRegexes {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: ""
            )
        }

        return result
    }

    private func applySnippets(_ text: String, snippets: [Snippet]) async -> String {
        var result = text

        for snippet in snippets {
            // Check if trigger phrase is in the text
            if result.lowercased().contains(snippet.trigger.lowercased()) {
                let pattern = "\\b\(NSRegularExpression.escapedPattern(for: snippet.trigger))\\b"
                if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                    result = regex.stringByReplacingMatches(
                        in: result,
                        range: NSRange(result.startIndex..., in: result),
                        withTemplate: snippet.content
                    )
                }
            }
        }

        return result
    }

    private func applyCustomDictionary(_ text: String, dictionary: [String]) async -> String {
        // Custom dictionary helps with proper capitalization and spelling of names/terms
        var result = text

        for term in dictionary {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: term.lowercased()))\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: term
                )
            }
        }

        return result
    }

    private func addPunctuation(_ text: String) -> String {
        var result = text

        // Smart spacing after punctuation
        result = addSmartSpacing(result)

        // Handle quotes properly
        result = handleQuotes(result)

        // Add period at end if missing
        let trimmed = result.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty && !trimmed.hasSuffix(".") && !trimmed.hasSuffix("!") && !trimmed.hasSuffix("?") && !trimmed.hasSuffix("\"") {
            result = trimmed + "."
        }

        // Convert common speech patterns to questions using pre-compiled regex
        if let regex = Self.questionPatternRegex,
           regex.firstMatch(in: result, range: NSRange(result.startIndex..., in: result)) != nil {
            // It's likely a question
            if result.hasSuffix(".") {
                result = String(result.dropLast()) + "?"
            }
        }

        return result
    }

    /// Add smart spacing around punctuation
    private func addSmartSpacing(_ text: String) -> String {
        var result = text

        // Remove space before punctuation (comma, period, etc.)
        result = result.replacingOccurrences(of: " ,", with: ",")
        result = result.replacingOccurrences(of: " .", with: ".")
        result = result.replacingOccurrences(of: " !", with: "!")
        result = result.replacingOccurrences(of: " ?", with: "?")
        result = result.replacingOccurrences(of: " ;", with: ";")
        result = result.replacingOccurrences(of: " :", with: ":")

        // Add space after comma if missing using pre-compiled regex
        if let regex = Self.commaSpacingRegex {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: ", $1"
            )
        }

        // Add space after period if missing using pre-compiled regex
        if let regex = Self.periodSpacingRegex {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: ". $1"
            )
        }

        return result
    }

    /// Handle quote marks properly
    private func handleQuotes(_ text: String) -> String {
        var result = text
        var inQuote = false

        // Convert straight quotes to smart quotes
        var chars = Array(result)
        for i in 0..<chars.count {
            if chars[i] == "\"" {
                chars[i] = inQuote ? "\u{201D}" : "\u{201C}" // Right/Left double quote
                inQuote.toggle()
            } else if chars[i] == "'" {
                // Check context for apostrophe vs quote
                let prevChar = i > 0 ? chars[i-1] : " "
                let nextChar = i < chars.count - 1 ? chars[i+1] : " "

                // If surrounded by letters, it's an apostrophe
                if prevChar.isLetter && nextChar.isLetter {
                    chars[i] = "\u{2019}" // Right single quote (apostrophe)
                }
            }
        }
        result = String(chars)

        // Add space before opening quote if missing
        result = result.replacingOccurrences(of: "\\B\u{201C}", with: " \u{201C}", options: .regularExpression)

        // Remove space after opening quote
        result = result.replacingOccurrences(of: "\u{201C} ", with: "\u{201C}")

        // Remove space before closing quote
        result = result.replacingOccurrences(of: " \u{201D}", with: "\u{201D}")

        return result
    }

    private func capitalizeText(_ text: String) -> String {
        var result = text

        // Capitalize first letter
        if let firstChar = result.first {
            result = firstChar.uppercased() + String(result.dropFirst())
        }

        // Capitalize after sentence endings using pre-compiled regex
        if let regex = Self.sentenceCapitalizationRegex {
            let matches = regex.matches(in: result, range: NSRange(result.startIndex..., in: result))

            for match in matches.reversed() {
                if let range = Range(match.range(at: 2), in: result) {
                    let char = String(result[range]).uppercased()
                    result.replaceSubrange(range, with: char)
                }
            }
        }

        // Capitalize "I"
        result = result.replacingOccurrences(of: " i ", with: " I ")
        result = result.replacingOccurrences(of: " i'", with: " I'")

        return result
    }

    private func cleanSpeechPatterns(_ text: String) -> String {
        var result = text

        // Use pre-compiled regexes for efficiency
        for (regex, replacement) in Self.speechPatternRegexes {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: replacement
            )
        }

        return result
    }

    private func handleCorrections(_ text: String) -> String {
        var result = text

        // Use pre-compiled correction regexes
        for (regex, replacement) in Self.correctionRegexes {
            result = regex.stringByReplacingMatches(
                in: result,
                range: NSRange(result.startIndex..., in: result),
                withTemplate: replacement
            )
        }

        return result
    }
}
