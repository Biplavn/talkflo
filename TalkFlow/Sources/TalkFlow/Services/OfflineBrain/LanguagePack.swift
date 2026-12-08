import Foundation

/// Protocol defining the interface for a downloadable language pack.
/// Each language pack contains language-specific correction rules, normalization patterns,
/// and vocabulary data that powers the OfflineBrain's Stage 3 (Language Pack Corrections).
public protocol LanguagePackProtocol: Sendable {
    var languageCode: String { get }       // "en-US", "hi-IN", "es-ES"
    var displayName: String { get }        // "English (US)"
    var version: String { get }            // Semantic version "1.0.0"
    var sizeBytes: Int { get }             // Approximate size for download UI

    // Correction rules
    func phoneticCorrections() -> [(pattern: String, replacement: String)]
    func spellingCorrections() -> [String: String]
    func homophoneGroups() -> [[String]]

    // Normalization (ITN)
    func applyITN(_ text: String) async -> String
    func expandAbbreviations(_ text: String, domain: String) -> String

    // Full correction pass
    func applyCorrections(_ text: String) async -> String

    // Vocabulary
    func isKnownWord(_ word: String) -> Bool
    func domainKeywords(for domain: String) -> [String]
}

// MARK: - Language Pack Manifest

/// Describes a language pack available for download
public struct LanguagePackManifest: Codable, Sendable, Identifiable {
    public var id: String { languageCode }
    public let languageCode: String
    public let displayName: String
    public let version: String
    public let sizeBytes: Int
    public let downloadURL: String?
    public let description: String
    public let isBundled: Bool

    public init(
        languageCode: String,
        displayName: String,
        version: String,
        sizeBytes: Int,
        downloadURL: String? = nil,
        description: String = "",
        isBundled: Bool = false
    ) {
        self.languageCode = languageCode
        self.displayName = displayName
        self.version = version
        self.sizeBytes = sizeBytes
        self.downloadURL = downloadURL
        self.description = description
        self.isBundled = isBundled
    }
}

// MARK: - JSON-Based Language Pack

/// A language pack loaded from JSON files on disk.
/// Pack structure on disk:
/// ```
///   en-US.tflang/
///     manifest.json
///     corrections/phonetic.json
///     corrections/spelling.json
///     corrections/homophones.json
///     normalization/itn_rules.json
///     normalization/abbreviations.json
///     vocabulary/common_words.txt
/// ```
public final class JSONLanguagePack: LanguagePackProtocol, @unchecked Sendable {
    public let languageCode: String
    public let displayName: String
    public let version: String
    public let sizeBytes: Int

    private let packDirectory: URL
    private var phonetics: [(pattern: String, replacement: String)] = []
    private var spellings: [String: String] = [:]
    private var homophones: [[String]] = []
    private var itnRules: [ITNRule] = []
    private var abbreviations: [String: [String: String]] = [:] // domain → abbreviation map
    private var commonWords: Set<String> = []
    private var domainKeywordMap: [String: [String]] = [:]
    private var isLoaded = false

    public init(directory: URL, manifest: LanguagePackManifest) {
        self.packDirectory = directory
        self.languageCode = manifest.languageCode
        self.displayName = manifest.displayName
        self.version = manifest.version
        self.sizeBytes = manifest.sizeBytes
    }

    /// Load all pack data from disk
    public func load() throws {
        guard !isLoaded else { return }

        // Load phonetic corrections
        let phoneticURL = packDirectory.appendingPathComponent("corrections/phonetic.json")
        if let data = try? Data(contentsOf: phoneticURL),
           let entries = try? JSONDecoder().decode([[String]].self, from: data) {
            phonetics = entries.compactMap { entry in
                guard entry.count >= 2 else { return nil }
                return (pattern: entry[0], replacement: entry[1])
            }
        }

        // Load spelling corrections
        let spellingURL = packDirectory.appendingPathComponent("corrections/spelling.json")
        if let data = try? Data(contentsOf: spellingURL),
           let dict = try? JSONDecoder().decode([String: String].self, from: data) {
            spellings = dict
        }

        // Load homophones
        let homophoneURL = packDirectory.appendingPathComponent("corrections/homophones.json")
        if let data = try? Data(contentsOf: homophoneURL),
           let groups = try? JSONDecoder().decode([[String]].self, from: data) {
            homophones = groups
        }

        // Load ITN rules
        let itnURL = packDirectory.appendingPathComponent("normalization/itn_rules.json")
        if let data = try? Data(contentsOf: itnURL),
           let rules = try? JSONDecoder().decode([ITNRule].self, from: data) {
            itnRules = rules
        }

        // Load abbreviations
        let abbrURL = packDirectory.appendingPathComponent("normalization/abbreviations.json")
        if let data = try? Data(contentsOf: abbrURL),
           let dict = try? JSONDecoder().decode([String: [String: String]].self, from: data) {
            abbreviations = dict
        }

        // Load common words
        let wordsURL = packDirectory.appendingPathComponent("vocabulary/common_words.txt")
        if let content = try? String(contentsOf: wordsURL, encoding: .utf8) {
            commonWords = Set(content.components(separatedBy: .newlines)
                .map { $0.trimmingCharacters(in: .whitespaces).lowercased() }
                .filter { !$0.isEmpty })
        }

        // Load domain keywords
        let keywordsURL = packDirectory.appendingPathComponent("vocabulary/domain_keywords.json")
        if let data = try? Data(contentsOf: keywordsURL),
           let dict = try? JSONDecoder().decode([String: [String]].self, from: data) {
            domainKeywordMap = dict
        }

        isLoaded = true
        NSLog("LanguagePack: Loaded \(languageCode) — \(phonetics.count) phonetic, \(spellings.count) spelling, \(homophones.count) homophone groups, \(itnRules.count) ITN rules")
    }

    // MARK: - LanguagePackProtocol

    public func phoneticCorrections() -> [(pattern: String, replacement: String)] {
        return phonetics
    }

    public func spellingCorrections() -> [String: String] {
        return spellings
    }

    public func homophoneGroups() -> [[String]] {
        return homophones
    }

    public func applyCorrections(_ text: String) async -> String {
        var result = text

        // Apply phonetic corrections (case-insensitive word boundary matching)
        for (pattern, replacement) in phonetics {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: pattern))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
            }
        }

        // Apply spelling corrections
        for (wrong, correct) in spellings {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: wrong))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: correct)
            }
        }

        return result
    }

    public func applyITN(_ text: String) async -> String {
        var result = text
        for rule in itnRules {
            if let regex = try? NSRegularExpression(pattern: rule.pattern, options: [.caseInsensitive]) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: rule.replacement)
            }
        }
        return result
    }

    public func expandAbbreviations(_ text: String, domain: String) -> String {
        guard let domainAbbrs = abbreviations[domain] else { return text }
        var result = text
        for (abbr, expansion) in domainAbbrs {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: abbr))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: expansion)
            }
        }
        return result
    }

    public func isKnownWord(_ word: String) -> Bool {
        return commonWords.contains(word.lowercased())
    }

    public func domainKeywords(for domain: String) -> [String] {
        return domainKeywordMap[domain] ?? []
    }
}

// MARK: - ITN Rule

struct ITNRule: Codable, Sendable {
    let pattern: String
    let replacement: String
    let description: String?

    init(pattern: String, replacement: String, description: String? = nil) {
        self.pattern = pattern
        self.replacement = replacement
        self.description = description
    }
}

// MARK: - Built-in English US Pack

/// Hardcoded en-US language pack that ships with the app.
/// This provides immediate functionality without downloading anything.
/// Rules are extracted from the existing CorrectionPipeline + LLMEnhancer.
public final class BuiltinEnUSPack: LanguagePackProtocol, @unchecked Sendable {
    public let languageCode = "en-US"
    public let displayName = "English (US)"
    public let version = "1.0.0"
    public let sizeBytes = 0 // Bundled, no download

    public init() {}

    public func phoneticCorrections() -> [(pattern: String, replacement: String)] {
        return [
            // Contractions without apostrophes (Whisper common errors)
            ("dont", "don't"), ("doesnt", "doesn't"), ("didnt", "didn't"),
            ("cant", "can't"), ("couldnt", "couldn't"), ("shouldnt", "shouldn't"),
            ("wouldnt", "wouldn't"), ("isnt", "isn't"), ("arent", "aren't"),
            ("wasnt", "wasn't"), ("werent", "weren't"), ("hasnt", "hasn't"),
            ("havent", "haven't"), ("hadnt", "hadn't"), ("wont", "won't"),
            ("lets go", "let's go"), ("lets do", "let's do"), ("lets see", "let's see"),
            ("lets try", "let's try"), ("lets get", "let's get"), ("lets make", "let's make"),
            ("lets not", "let's not"), ("lets say", "let's say"), ("lets just", "let's just"),
            ("thats", "that's"), ("whats", "what's"),
            ("heres", "here's"), ("theres", "there's"), ("wheres", "where's"),
            ("hows", "how's"), ("whos", "who's"), ("its been", "it's been"),
            ("its not", "it's not"), ("its a", "it's a"), ("its the", "it's the"),

            // Common Whisper mishearings
            ("gonna", "going to"), ("wanna", "want to"), ("gotta", "got to"),
            ("kinda", "kind of"), ("sorta", "sort of"), ("coulda", "could have"),
            ("shoulda", "should have"), ("woulda", "would have"),
            ("lotta", "lot of"), ("outta", "out of"),

            // Phonetic confusions
            ("sims to be", "seems to be"), ("luk", "look"), ("gud", "good"),
            ("rite", "right"), ("nite", "night"), ("lite", "light"),
            ("thru", "through"), ("tho", "though"), ("cuz", "because"),
            ("ur", "your"),
            // NOTE: Removed ("r", "are") and ("u", "you") — single-letter patterns are too
            // aggressive and corrupt standalone letters in code/variable contexts.

            // Homophones (context-independent safe corrections)
            ("their going", "they're going"), ("their is", "there is"),
            ("their are", "there are"), ("your welcome", "you're welcome"),
            ("your right", "you're right"), ("your going", "you're going"),
            ("its important", "it's important"), ("its time", "it's time"),
            ("its just", "it's just"), ("its like", "it's like"),
            ("its going", "it's going"), ("its really", "it's really"),
            ("its very", "it's very"), ("its about", "it's about"),
            ("its more", "it's more"), ("its also", "it's also"),
            ("its only", "it's only"), ("its still", "it's still"),
            ("its hard", "it's hard"), ("its easy", "it's easy"),
            ("its okay", "it's okay"), ("its fine", "it's fine"),
            ("its great", "it's great"), ("its good", "it's good"),
            ("its bad", "it's bad"), ("its true", "it's true"),
            ("its possible", "it's possible"), ("its clear", "it's clear"),
            ("its so", "it's so"), ("its too", "it's too"),
            ("its pretty", "it's pretty"), ("its quite", "it's quite"),
            ("its always", "it's always"), ("its never", "it's never"),
            ("its definitely", "it's definitely"), ("its probably", "it's probably"),
            ("its basically", "it's basically"), ("its actually", "it's actually"),
            ("its incredibly", "it's incredibly"), ("its absolutely", "it's absolutely"),
            ("whose going", "who's going"), ("whose there", "who's there"),

            // Number/word confusions
            ("two type", "to type"), ("two do", "to do"), ("two be", "to be"),
            ("two go", "to go"), ("two make", "to make"), ("two get", "to get"),
            ("for me two", "for me to"), ("want two", "want to"),
            ("need two", "need to"), ("have two", "have to"),
            ("going two", "going to"), ("able two", "able to"),

            // Tech terms Whisper often mishears
            ("a p i", "API"), ("u r l", "URL"), ("h t t p", "HTTP"),
            ("j s", "JS"), ("c s s", "CSS"), ("h t m l", "HTML"),
            ("s q l", "SQL"), ("g p t", "GPT"), ("a i", "AI"),
            ("i o s", "iOS"), ("mac o s", "macOS"),

            // Common word boundary errors
            ("alot", "a lot"), ("infact", "in fact"), ("infront", "in front"),
            ("atleast", "at least"), ("aswell", "as well"), ("eventhough", "even though"),
            ("thankyou", "thank you"), ("cannot", "can't"),

            // Whisper large-v3-turbo specific mishearings
            ("I'm gonna", "I'm going to"), ("he's gonna", "he's going to"),
            ("she's gonna", "she's going to"), ("we're gonna", "we're going to"),
            ("they're gonna", "they're going to"),

            // Whisper truncation fixes (large-v3-turbo sometimes cuts words short)
            ("whatev", "whatever"), ("whateve", "whatever"),
            ("howev", "however"), ("howeve", "however"),
            ("whenev", "whenever"), ("wheneve", "whenever"),
            ("wherev", "wherever"), ("whereve", "wherever"),
            ("whoev", "whoever"), ("whoeve", "whoever"),
            ("whatso", "whatsoever"),
            ("probab", "probably"), ("probabl", "probably"),
            ("definit", "definitely"), ("definitel", "definitely"),
            ("absolut", "absolutely"), ("absolutel", "absolutely"),
            ("especial", "especially"), ("especiall", "especially"),
            ("unfortunat", "unfortunately"), ("unfortunatel", "unfortunately"),
            ("immedia", "immediately"), ("immediatel", "immediately"),
            ("necessari", "necessarily"), ("necessaril", "necessarily"),
            ("approximatel", "approximately"),

            // Additional truncation patterns — ONLY where source is NOT a valid English word.
            // IMPORTANT: Never add patterns where the source is a real word (e.g., "actual",
            // "general", "import", "interest") as this causes false-positive corrections.
            ("properl", "properly"),
            ("particul", "particularly"), ("particularl", "particularly"),
            ("originall", "originally"),
            ("actuall", "actually"),
            ("generall", "generally"),
            ("basicall", "basically"),
            ("incredibl", "incredibly"),
            // NOTE: Removed ("incred", "incredibly") — ambiguous (incredible/incredibly/incredulous)
            ("completel", "completely"),
            // NOTE: Removed ("compl", "completely") — "compl" is ambiguous (complete/comply/compile)
            ("significan", "significantly"), ("significantl", "significantly"),
            ("fundamentall", "fundamentally"),
            // NOTE: Removed ("fundament", "fundamentally") — "fundament" is a valid English word
            ("specificall", "specifically"),
            ("essentiall", "essentially"),
            ("professionall", "professionally"),
            ("automaticall", "automatically"),
            // NOTE: Removed ("automat", "automatically") — ambiguous (automate/automatic/automation)
            ("continuousl", "continuously"),
            // NOTE: Removed ("continu", "continuously") — ambiguous (continue/continuous/continuing)
            ("importan", "important"),
            ("interestin", "interesting"),
            ("understandin", "understanding"),
            ("recogniz", "recognize"),
            // NOTE: Removed ("recogn", "recognize") — ambiguous (recognition/recognized/recognize)
            ("technolog", "technology"),
            // NOTE: Removed ("technol", "technology") — ambiguous (technological/technologies/technology)

            // Split-word phrase patterns (Whisper splits truncated words into fragments)
            ("prop ly", "properly"), ("proper ly", "properly"),
            ("definite ly", "definitely"), ("definit ly", "definitely"),
            ("absolute ly", "absolutely"), ("absolut ly", "absolutely"),
            ("complete ly", "completely"), ("complet ly", "completely"),
            ("especial ly", "especially"),
            ("unfortunate ly", "unfortunately"),
            ("immediate ly", "immediately"),
            ("particular ly", "particularly"),
            ("original ly", "originally"),
            ("actual ly", "actually"),
            ("general ly", "generally"),
            ("basic ally", "basically"),
            ("fundamental ly", "fundamentally"),
            ("specific ally", "specifically"),
            ("essential ly", "essentially"),
            ("professional ly", "professionally"),
            ("automatic ally", "automatically"),
            ("continuous ly", "continuously"),
            ("significant ly", "significantly"),
            ("incredi bly", "incredibly"),
            ("necessari ly", "necessarily"),
            ("approximate ly", "approximately"),
        ]
    }

    public func spellingCorrections() -> [String: String] {
        return [
            "recieve": "receive", "beleive": "believe", "acheive": "achieve",
            "occured": "occurred", "occuring": "occurring", "occurence": "occurrence",
            "definately": "definitely", "seperate": "separate", "neccessary": "necessary",
            "accomodate": "accommodate", "embarass": "embarrass", "harrass": "harass",
            "millenium": "millennium", "occurrance": "occurrence", "persistant": "persistent",
            "recommand": "recommend", "referance": "reference", "relavant": "relevant",
            "restauraunt": "restaurant", "succesful": "successful", "suprise": "surprise",
            "tommorow": "tomorrow", "untill": "until", "wierd": "weird",
            "writting": "writing", "calender": "calendar", "enviroment": "environment",
            "goverment": "government", "independant": "independent",
            "knowlege": "knowledge", "managment": "management",
        ]
    }

    public func homophoneGroups() -> [[String]] {
        return [
            ["to", "too", "two"],
            ["their", "there", "they're"],
            ["your", "you're"],
            ["its", "it's"],
            ["whose", "who's"],
            ["then", "than"],
            ["affect", "effect"],
            ["accept", "except"],
            ["principal", "principle"],
            ["stationary", "stationery"],
            ["complement", "compliment"],
            ["council", "counsel"],
            ["desert", "dessert"],
            ["ensure", "insure"],
            ["farther", "further"],
            ["loose", "lose"],
            ["passed", "past"],
            ["peace", "piece"],
            ["plain", "plane"],
            ["pour", "pore"],
            ["practice", "practise"],
            ["quiet", "quite"],
            ["sight", "site", "cite"],
            ["threw", "through"],
            ["waist", "waste"],
            ["weather", "whether"],
            ["which", "witch"],
            ["write", "right", "rite"],
            ["break", "brake"],
            ["hear", "here"],
            ["know", "no"],
            ["new", "knew"],
            ["pair", "pear", "pare"],
            ["rain", "reign", "rein"],
            ["role", "roll"],
        ]
    }

    public func applyCorrections(_ text: String) async -> String {
        var result = text
        let allPhonetic = phoneticCorrections()

        // CRITICAL: Apply multi-word patterns FIRST (split-word fixes like "prop ly" → "properly")
        // before single-word patterns (like "prop" → "properly"). If single-word runs first,
        // "prop" → "properly" then "ly" is orphaned → "properly ly" (wrong!)
        let multiWordPatterns = allPhonetic.filter { $0.pattern.contains(" ") }
        let singleWordPatterns = allPhonetic.filter { !$0.pattern.contains(" ") }

        // Phase 1: Multi-word phrase patterns
        for (pattern, replacement) in multiWordPatterns {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: pattern))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
            }
        }

        // Phase 1.5: Word fragment merging (catches splits not covered by explicit patterns)
        // Must run BEFORE single-word patterns for same reason as multi-word patterns
        result = mergeWordFragments(result)

        // Phase 2: Single-word phonetic patterns
        for (pattern, replacement) in singleWordPatterns {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: pattern))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
            }
        }

        // Phase 3: Spelling corrections
        for (wrong, correct) in spellingCorrections() {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: wrong))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: correct)
            }
        }

        return result
    }

    /// Merge split word fragments where Whisper broke a word into prefix + suffix.
    /// Checks if joining adjacent words forms a known English word.
    private func mergeWordFragments(_ text: String) -> String {
        // Common English suffixes that Whisper often splits off
        let commonSuffixes: Set<String> = [
            "ly", "ing", "tion", "sion", "ment", "ness",
            "ful", "less", "able", "ible", "ous", "ive",
            "al", "er", "est", "ed", "en", "ize", "ise",
            "ity", "ance", "ence", "ary", "ory"
        ]

        // Known long English words that Whisper commonly splits
        // (superset check — if prefix+suffix forms one of these, merge them)
        let knownMergedWords: Set<String> = [
            "properly", "probably", "definitely", "absolutely", "completely",
            "especially", "unfortunately", "immediately", "particularly",
            "originally", "actually", "generally", "basically", "incredibly",
            "fundamentally", "specifically", "essentially", "professionally",
            "automatically", "continuously", "significantly", "necessarily",
            "approximately", "independently", "unfortunately", "occasionally",
            "traditionally", "alternatively", "experimentally", "understanding",
            "interesting", "everything", "something", "nothing", "anything",
            "important", "information", "technology", "application", "development",
            "environment", "management", "government", "communication", "organization",
            "international", "professional", "educational", "additional", "traditional",
            "presentation", "implementation", "consideration", "determination",
            "recommendation", "investigation", "transformation", "documentation",
            "beautiful", "wonderful", "powerful", "successful", "meaningful",
            "beautifully", "wonderfully", "powerfully", "successfully", "meaningfully",
            "carefully", "perfectly", "certainly", "currently", "recently",
            "honestly", "seriously", "literally", "obviously", "previously",
            "extremely", "relatively", "entirely", "directly", "correctly",
            "effectively", "consistently", "consequently", "subsequently",
            "frequently", "constantly", "naturally", "normally", "typically",
            "ultimately", "virtually", "primarily", "precisely", "potentially",
            "happening", "processing", "programming", "developing", "beginning",
            "following", "including", "according", "remaining", "supporting",
            "comfortable", "reasonable", "available", "considerable", "responsible",
            "dangerous", "generous", "creative", "positive", "negative",
        ]

        let words = text.components(separatedBy: " ")
        guard words.count >= 2 else { return text }

        var merged: [String] = []
        var i = 0

        while i < words.count {
            if i + 1 < words.count {
                let current = words[i]
                let next = words[i + 1]
                let nextLower = next.lowercased()

                // Check if next word is a common suffix AND joining them forms a known word
                if commonSuffixes.contains(nextLower) && current.count >= 3 {
                    let joined = (current + next).lowercased()
                    if knownMergedWords.contains(joined) {
                        // Merge: preserve case of the first word's start
                        let mergedWord = current.first?.isUppercase == true
                            ? joined.prefix(1).uppercased() + joined.dropFirst()
                            : joined
                        merged.append(mergedWord)
                        i += 2
                        continue
                    }
                }
            }
            merged.append(words[i])
            i += 1
        }

        return merged.joined(separator: " ")
    }

    public func applyITN(_ text: String) async -> String {
        var result = text

        // Number words to digits
        let numberWords: [(String, String)] = [
            ("zero", "0"), ("one", "1"), ("two", "2"), ("three", "3"),
            ("four", "4"), ("five", "5"), ("six", "6"), ("seven", "7"),
            ("eight", "8"), ("nine", "9"), ("ten", "10"), ("eleven", "11"),
            ("twelve", "12"), ("thirteen", "13"), ("fourteen", "14"),
            ("fifteen", "15"), ("sixteen", "16"), ("seventeen", "17"),
            ("eighteen", "18"), ("nineteen", "19"), ("twenty", "20"),
            ("thirty", "30"), ("forty", "40"), ("fifty", "50"),
            ("sixty", "60"), ("seventy", "70"), ("eighty", "80"),
            ("ninety", "90"), ("hundred", "00"), ("thousand", "000"),
        ]

        // Compound number patterns: "twenty three" → "23", "forty five" → "45"
        let tens = ["twenty": 20, "thirty": 30, "forty": 40, "fifty": 50,
                    "sixty": 60, "seventy": 70, "eighty": 80, "ninety": 90]
        let ones = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                    "six": 6, "seven": 7, "eight": 8, "nine": 9]

        for (tenWord, tenVal) in tens {
            for (oneWord, oneVal) in ones {
                let compound = "\(tenWord) \(oneWord)"
                let numStr = "\(tenVal + oneVal)"
                if let regex = try? NSRegularExpression(
                    pattern: "\\b\(compound)\\b",
                    options: [.caseInsensitive]
                ) {
                    let range = NSRange(result.startIndex..., in: result)
                    result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: numStr)
                }
            }
        }

        // Currency patterns: "ten dollars" → "$10", "twenty five cents" → "$0.25"
        if let regex = try? NSRegularExpression(
            pattern: "\\b(\\d+)\\s+dollars?\\b",
            options: [.caseInsensitive]
        ) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "\\$$1")
        }

        // Percentage: "fifty percent" → "50%"
        if let regex = try? NSRegularExpression(
            pattern: "\\b(\\d+)\\s+percent\\b",
            options: [.caseInsensitive]
        ) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1%")
        }

        // Time: "two thirty PM" → "2:30 PM"
        if let regex = try? NSRegularExpression(
            pattern: "\\b(\\d{1,2})\\s+(\\d{2})\\s*(AM|PM|am|pm)\\b",
            options: []
        ) {
            let range = NSRange(result.startIndex..., in: result)
            result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "$1:$2 $3")
        }

        // Simple number word replacements (only in specific contexts to avoid false positives)
        // Only replace standalone number words followed by a unit or in numeric context
        let safeNumberContexts = ["percent", "dollars", "minutes", "hours", "seconds",
                                   "days", "weeks", "months", "years", "times", "people",
                                   "items", "pages", "files", "steps"]

        for (word, digit) in numberWords.prefix(21) { // 0-20
            for unit in safeNumberContexts {
                let pattern = "\\b\(word)\\s+\(unit)\\b"
                if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                    let range = NSRange(result.startIndex..., in: result)
                    result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "\(digit) \(unit)")
                }
            }
        }

        return result
    }

    public func expandAbbreviations(_ text: String, domain: String) -> String {
        // Don't expand by default — abbreviations are usually intentional
        // This method is available for language packs that want to expand them
        return text
    }

    public func isKnownWord(_ word: String) -> Bool {
        // For the built-in pack, use a simple heuristic
        // Real language packs will have a full 10K word list
        let lowered = word.lowercased()
        return lowered.count >= 2 && lowered.rangeOfCharacter(from: .letters) != nil
    }

    public func domainKeywords(for domain: String) -> [String] {
        switch domain {
        case "programming":
            return ["function", "variable", "class", "method", "array", "string",
                    "integer", "boolean", "interface", "protocol", "struct", "enum",
                    "async", "await", "return", "import", "export", "const", "let", "var"]
        case "medical":
            return ["patient", "diagnosis", "treatment", "prescription", "symptoms",
                    "chronic", "acute", "medication", "therapy", "prognosis"]
        case "legal":
            return ["plaintiff", "defendant", "jurisdiction", "statute", "liability",
                    "contract", "compliance", "precedent", "arbitration", "litigation"]
        case "business":
            return ["revenue", "metrics", "stakeholder", "deliverable", "quarterly",
                    "strategy", "pipeline", "scalable", "synergy", "milestone"]
        default:
            return []
        }
    }
}

// MARK: - Built-in Hindi (India) Pack

/// Bundled Hindi language pack for Hinglish and native Hindi support.
/// Provides corrections for common Whisper mishearings of Hindi speech.
public final class BuiltinHiINPack: LanguagePackProtocol, @unchecked Sendable {
    public let languageCode = "hi-IN"
    public let displayName = "Hindi (हिन्दी)"
    public let version = "1.0.0"
    public let sizeBytes = 0 // Bundled, no download

    public init() {}

    public func phoneticCorrections() -> [(pattern: String, replacement: String)] {
        return [
            // Common Whisper mishearings of Hindi words (in romanized form)
            // These apply after CFStringTransform romanization
            ("karanaa", "karna"), ("khaanaa", "khana"),
            ("jaanaa", "jaana"), ("aanaa", "aana"),
            ("dekhna", "dekhna"), ("bolna", "bolna"),
            ("sunna", "sunna"), ("likhna", "likhna"),

            // Whisper often adds English approximations for Hindi sounds
            ("gonna car", "khana kar"), ("gonna cut", "khana kha"),
            ("take high", "theek hai"), ("tick high", "theek hai"),
            ("case a hoe", "kaise ho"), ("casey hoe", "kaise ho"),
            ("no mistake", "namaste"), ("nama stay", "namaste"),
            ("but archer", "bahut accha"), ("boot archer", "bahut accha"),
            ("sugar yeah", "shukriya"),

            // Common phrase-level corrections
            ("connor welcome", "kha lete hai"),
            ("bye connor", "khana kha"),
        ]
    }

    public func spellingCorrections() -> [String: String] {
        return [
            // Common romanized Hindi misspellings
            "acccha": "accha",
            "theeck": "theek",
            "namastee": "namaste",
            "shukria": "shukriya",
            "bhaut": "bahut",
        ]
    }

    public func homophoneGroups() -> [[String]] {
        return [
            // Hindi homophones in romanized form
            ["hai", "he", "hain"],
            ["ka", "ki", "ke"],
            ["se", "say"],
            ["ko", "koh"],
            ["me", "mein"],
        ]
    }

    public func applyCorrections(_ text: String) async -> String {
        var result = text

        for (pattern, replacement) in phoneticCorrections() {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: pattern))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
            }
        }

        for (wrong, correct) in spellingCorrections() {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: wrong))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: correct)
            }
        }

        return result
    }

    public func applyITN(_ text: String) async -> String {
        var result = text

        // Hindi number words to digits
        let hindiNumbers: [(String, String)] = [
            ("ek", "1"), ("do", "2"), ("teen", "3"), ("char", "4"),
            ("paanch", "5"), ("chhah", "6"), ("saat", "7"), ("aath", "8"),
            ("nau", "9"), ("das", "10"), ("gyarah", "11"), ("barah", "12"),
            ("sau", "100"), ("hazaar", "1000"), ("lakh", "100000"),
            ("crore", "10000000"),
        ]

        // Apply in numeric contexts
        let units = ["rupees", "rupaye", "minute", "ghante", "din", "saal",
                     "logo", "baar", "baje"]
        for (word, digit) in hindiNumbers {
            for unit in units {
                let pattern = "\\b\(word)\\s+\(unit)\\b"
                if let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) {
                    let range = NSRange(result.startIndex..., in: result)
                    result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: "\(digit) \(unit)")
                }
            }
        }

        return result
    }

    public func expandAbbreviations(_ text: String, domain: String) -> String {
        return text
    }

    public func isKnownWord(_ word: String) -> Bool {
        // Common Hindi words in romanized form
        let commonWords: Set<String> = [
            "hai", "hain", "ka", "ki", "ke", "ko", "se", "me", "mein",
            "aur", "ya", "lekin", "par", "toh", "bhi", "nahi", "haan",
            "kya", "kaise", "kab", "kahan", "kyun", "kaun", "kitna",
            "accha", "theek", "bahut", "thoda", "zyada", "kam",
            "aaj", "kal", "abhi", "phir", "pehle", "baad",
            "khana", "pani", "ghar", "kaam", "log", "din", "raat",
            "namaste", "shukriya", "dhanyavaad",
        ]
        return commonWords.contains(word.lowercased())
    }

    public func domainKeywords(for domain: String) -> [String] {
        return [] // Hindi domain keywords would be added in downloadable pack
    }
}
