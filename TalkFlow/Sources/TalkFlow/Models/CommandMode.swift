import Foundation
import AppKit

// MARK: - Fuzzy Matching Utilities

/// Levenshtein distance calculator for fuzzy string matching
struct FuzzyMatcher {
    /// Calculate Levenshtein distance between two strings
    static func levenshteinDistance(_ s1: String, _ s2: String) -> Int {
        let s1Chars = Array(s1)
        let s2Chars = Array(s2)
        let m = s1Chars.count
        let n = s2Chars.count

        if m == 0 { return n }
        if n == 0 { return m }

        // Use two rows instead of full matrix for memory efficiency
        var previousRow = [Int](0...n)
        var currentRow = [Int](repeating: 0, count: n + 1)

        for i in 1...m {
            currentRow[0] = i
            for j in 1...n {
                let cost = s1Chars[i - 1] == s2Chars[j - 1] ? 0 : 1
                currentRow[j] = min(
                    currentRow[j - 1] + 1,      // insertion
                    previousRow[j] + 1,          // deletion
                    previousRow[j - 1] + cost    // substitution
                )
            }
            swap(&previousRow, &currentRow)
        }
        return previousRow[n]
    }

    /// Calculate similarity ratio (0.0 to 1.0)
    static func similarity(_ s1: String, _ s2: String) -> Double {
        let maxLen = max(s1.count, s2.count)
        if maxLen == 0 { return 1.0 }
        let distance = levenshteinDistance(s1.lowercased(), s2.lowercased())
        return 1.0 - (Double(distance) / Double(maxLen))
    }

    /// Check if strings are similar enough (threshold 0.0 to 1.0)
    static func isSimilar(_ s1: String, _ s2: String, threshold: Double = 0.7) -> Bool {
        return similarity(s1, s2) >= threshold
    }
}

/// Soundex phonetic encoding for sounds-like matching
struct PhoneticMatcher {
    /// Generate Soundex code for a word
    static func soundex(_ word: String) -> String {
        let input = word.uppercased().filter { $0.isLetter }
        guard let firstLetter = input.first else { return "" }

        // Soundex mapping
        let mapping: [Character: Character] = [
            "B": "1", "F": "1", "P": "1", "V": "1",
            "C": "2", "G": "2", "J": "2", "K": "2", "Q": "2", "S": "2", "X": "2", "Z": "2",
            "D": "3", "T": "3",
            "L": "4",
            "M": "5", "N": "5",
            "R": "6"
        ]

        var code = String(firstLetter)
        var lastCode: Character = mapping[firstLetter] ?? "0"

        for char in input.dropFirst() {
            if let charCode = mapping[char], charCode != lastCode {
                code.append(charCode)
                lastCode = charCode
            } else if mapping[char] == nil {
                lastCode = "0" // Vowels/H/W/Y reset the lastCode
            }
            if code.count >= 4 { break }
        }

        // Pad with zeros
        while code.count < 4 {
            code.append("0")
        }

        return code
    }

    /// Check if two words sound similar
    static func soundsLike(_ word1: String, _ word2: String) -> Bool {
        return soundex(word1) == soundex(word2)
    }

    /// Get Soundex for each word in a phrase
    static func phraseSoundex(_ phrase: String) -> [String] {
        return phrase.split(separator: " ").map { soundex(String($0)) }
    }
}

// MARK: - App Context Detection

/// Represents the current application context
public struct AppContext: Sendable {
    public let bundleIdentifier: String
    public let appName: String
    public let appCategory: AppCategory

    public enum AppCategory: Sendable {
        case textEditor       // VS Code, Sublime, Vim, etc.
        case wordProcessor    // Word, Pages, Google Docs
        case browser          // Safari, Chrome, Firefox
        case terminal         // Terminal, iTerm
        case notes            // Notes, Notion, Obsidian
        case email            // Mail, Outlook, Gmail
        case messaging        // Slack, Discord, Messages
        case spreadsheet      // Excel, Numbers, Sheets
        case presentation     // PowerPoint, Keynote
        case unknown
    }

    /// Get current frontmost application context
    public static func current() -> AppContext {
        guard let frontApp = NSWorkspace.shared.frontmostApplication else {
            return AppContext(bundleIdentifier: "", appName: "Unknown", appCategory: .unknown)
        }

        let bundleId = frontApp.bundleIdentifier ?? ""
        let appName = frontApp.localizedName ?? "Unknown"
        let category = categorize(bundleId: bundleId, appName: appName)

        return AppContext(bundleIdentifier: bundleId, appName: appName, appCategory: category)
    }

    private static func categorize(bundleId: String, appName: String) -> AppCategory {
        let id = bundleId.lowercased()
        let name = appName.lowercased()

        // Text Editors / IDEs
        if id.contains("vscode") || id.contains("visual-studio") ||
           id.contains("sublime") || id.contains("atom") ||
           id.contains("jetbrains") || id.contains("xcode") ||
           id.contains("textmate") || id.contains("bbedit") ||
           id.contains("nova") || id.contains("cursor") ||
           name.contains("vim") || name.contains("neovim") ||
           name.contains("emacs") {
            return .textEditor
        }

        // Word Processors
        if id.contains("pages") || id.contains("word") ||
           id.contains("google docs") || id.contains("libreoffice") ||
           id.contains("openoffice") {
            return .wordProcessor
        }

        // Browsers
        if id.contains("safari") || id.contains("chrome") ||
           id.contains("firefox") || id.contains("brave") ||
           id.contains("arc") || id.contains("edge") ||
           id.contains("opera") {
            return .browser
        }

        // Terminals
        if id.contains("terminal") || id.contains("iterm") ||
           id.contains("warp") || id.contains("alacritty") ||
           id.contains("kitty") || id.contains("hyper") {
            return .terminal
        }

        // Notes Apps
        if id.contains("notes") || id.contains("notion") ||
           id.contains("obsidian") || id.contains("bear") ||
           id.contains("evernote") || id.contains("onenote") ||
           id.contains("craft") || id.contains("ulysses") {
            return .notes
        }

        // Email
        if id.contains("mail") || id.contains("outlook") ||
           id.contains("spark") || id.contains("airmail") {
            return .email
        }

        // Messaging
        if id.contains("slack") || id.contains("discord") ||
           id.contains("messages") || id.contains("telegram") ||
           id.contains("whatsapp") || id.contains("teams") {
            return .messaging
        }

        // Spreadsheets
        if id.contains("numbers") || id.contains("excel") ||
           id.contains("sheets") {
            return .spreadsheet
        }

        // Presentations
        if id.contains("keynote") || id.contains("powerpoint") ||
           id.contains("slides") {
            return .presentation
        }

        return .unknown
    }

    /// Get app-specific command hints
    var commandHints: [String: VoiceCommandType] {
        switch appCategory {
        case .textEditor:
            // Developers might say "comment" to mean something specific
            return [
                "comment": .newLine,  // In code editors, might want to add comment
                "run": .newLine,      // Might be trying to run code
            ]
        case .terminal:
            return [
                "clear": .eraseAll,   // Terminal "clear" = erase all
                "cancel": .undo,      // Ctrl+C behavior
            ]
        case .email, .messaging:
            return [
                "send": .newParagraph, // Don't actually send, but might mean finish
            ]
        default:
            return [:]
        }
    }

    /// Check if formatting commands make sense in this app
    var supportsRichFormatting: Bool {
        switch appCategory {
        case .wordProcessor, .notes, .email, .presentation:
            return true
        case .textEditor, .terminal, .spreadsheet:
            return false
        default:
            return true // Assume yes for unknown
        }
    }

    /// Get app-specific keyboard shortcut modifiers
    var preferredModifier: String {
        switch appCategory {
        case .terminal:
            return "control" // Terminal uses Ctrl
        default:
            return "command" // Most apps use Cmd
        }
    }
}

// MARK: - Voice Command Types
enum VoiceCommandType: String, Codable, CaseIterable {
    case eraseLastWords = "erase_last_words"
    case eraseLastSentence = "erase_last_sentence"
    case eraseAll = "erase_all"
    case replaceWord = "replace_word"
    case insertBefore = "insert_before"
    case insertAfter = "insert_after"
    case undo = "undo"
    case redo = "redo"
    case newLine = "new_line"
    case newParagraph = "new_paragraph"

    // AI-powered commands
    case summarize = "summarize"
    case expandText = "expand"
    case improveGrammar = "improve_grammar"
    case makeFormal = "make_formal"
    case makeCasual = "make_casual"
    case fixSpelling = "fix_spelling"
    case translateTo = "translate_to"

    // Selection commands
    case selectAll = "select_all"
    case selectLastSentence = "select_last_sentence"
    case selectLastParagraph = "select_last_paragraph"

    // Formatting commands
    case makeBold = "make_bold"
    case makeItalic = "make_italic"
    case makeHeading = "make_heading"
    case makeBulletList = "make_bullet_list"

    var displayName: String {
        switch self {
        case .eraseLastWords: return "Erase Last Words"
        case .eraseLastSentence: return "Erase Last Sentence"
        case .eraseAll: return "Erase All"
        case .replaceWord: return "Replace Word"
        case .insertBefore: return "Insert Before"
        case .insertAfter: return "Insert After"
        case .undo: return "Undo"
        case .redo: return "Redo"
        case .newLine: return "New Line"
        case .newParagraph: return "New Paragraph"
        case .summarize: return "Summarize"
        case .expandText: return "Expand Text"
        case .improveGrammar: return "Improve Grammar"
        case .makeFormal: return "Make Formal"
        case .makeCasual: return "Make Casual"
        case .fixSpelling: return "Fix Spelling"
        case .translateTo: return "Translate To"
        case .selectAll: return "Select All"
        case .selectLastSentence: return "Select Last Sentence"
        case .selectLastParagraph: return "Select Last Paragraph"
        case .makeBold: return "Make Bold"
        case .makeItalic: return "Make Italic"
        case .makeHeading: return "Make Heading"
        case .makeBulletList: return "Make Bullet List"
        }
    }

    var triggerPhrases: [String] {
        switch self {
        case .eraseLastWords: return ["erase last", "delete last", "remove last", "scratch that", "erase word", "delete word"]
        case .eraseLastSentence: return ["erase last sentence", "delete last sentence", "erase sentence", "delete sentence", "remove sentence", "erase the sentence", "delete the sentence"]
        case .eraseAll: return ["erase all", "delete all", "clear all", "start over", "erase everything", "delete everything", "clear everything", "remove everything", "wipe", "start fresh", "start again"]
        case .replaceWord: return ["replace", "change", "swap"]
        case .insertBefore: return ["insert before", "add before"]
        case .insertAfter: return ["insert after", "add after"]
        case .undo: return ["undo", "go back"]
        case .redo: return ["redo", "go forward"]
        case .newLine: return ["new line", "next line", "line break"]
        case .newParagraph: return ["new paragraph", "next paragraph", "paragraph break"]
        case .summarize: return ["summarize", "make shorter", "condense", "tldr", "summary"]
        case .expandText: return ["expand", "elaborate", "make longer", "add more detail"]
        case .improveGrammar: return ["improve grammar", "fix grammar", "make it better", "enhance", "improve", "fix it", "make better"]
        case .makeFormal: return ["make formal", "make professional", "formalize", "formal"]
        case .makeCasual: return ["make casual", "make informal", "make friendly", "casual"]
        case .fixSpelling: return ["fix spelling", "correct spelling", "spell check", "spelling"]
        case .translateTo: return ["translate to", "convert to", "say in", "translate"]
        case .selectAll: return ["select all", "highlight all"]
        case .selectLastSentence: return ["select sentence", "highlight sentence"]
        case .selectLastParagraph: return ["select paragraph", "highlight paragraph"]
        case .makeBold: return ["make bold", "bold this", "bold", "make it bold", "bold that", "bold it"]
        case .makeItalic: return ["make italic", "italicize", "italic", "make it italic", "italic that", "italic it"]
        case .makeHeading: return ["make heading", "heading", "title"]
        case .makeBulletList: return ["make list", "bullet list", "bullets"]
        }
    }

    var requiresArgument: Bool {
        switch self {
        case .eraseLastWords, .replaceWord, .insertBefore, .insertAfter, .translateTo:
            return true
        default:
            return false
        }
    }

    var isAIPowered: Bool {
        switch self {
        case .summarize, .expandText, .improveGrammar, .makeFormal, .makeCasual, .fixSpelling, .translateTo:
            return true
        default:
            return false
        }
    }
}

// MARK: - Parsed Voice Command with Confidence
struct ParsedVoiceCommand {
    let type: VoiceCommandType
    let argument: String?
    let rawText: String
    let confidence: CommandConfidence

    init(type: VoiceCommandType, argument: String? = nil, rawText: String, confidence: CommandConfidence = .high) {
        self.type = type
        self.argument = argument
        self.rawText = rawText
        self.confidence = confidence
    }
}

/// Container for compound commands (multiple commands in sequence)
struct CompoundCommand {
    let commands: [ParsedVoiceCommand]
    let rawText: String

    var isCompound: Bool {
        return commands.count > 1
    }

    var primaryCommand: ParsedVoiceCommand? {
        return commands.first
    }
}

/// Confidence level for parsed commands
enum CommandConfidence: Comparable {
    case low        // Fuzzy match, might be wrong
    case medium     // Partial match or mishearing corrected
    case high       // Exact trigger phrase match
    case definite   // Multiple indicators confirmed

    var numericValue: Double {
        switch self {
        case .low: return 0.3
        case .medium: return 0.6
        case .high: return 0.85
        case .definite: return 1.0
        }
    }

    var shouldConfirm: Bool {
        return self < .high
    }
}

// MARK: - Smart Voice Command Parser
class VoiceCommandParser {
    static let shared = VoiceCommandParser()

    // Fuzzy matching threshold (0.0 to 1.0)
    private let fuzzyMatchThreshold: Double = 0.75

    // Pre-computed Soundex codes for trigger phrases
    private static let triggerSoundexMap: [String: [(trigger: String, type: VoiceCommandType)]] = {
        var map: [String: [(String, VoiceCommandType)]] = [:]
        for commandType in VoiceCommandType.allCases {
            for trigger in commandType.triggerPhrases {
                // Get soundex of first word as key
                let firstWord = trigger.split(separator: " ").first.map(String.init) ?? trigger
                let soundex = PhoneticMatcher.soundex(firstWord)
                if map[soundex] == nil {
                    map[soundex] = []
                }
                map[soundex]?.append((trigger, commandType))
            }
        }
        return map
    }()

    // All trigger phrases for fuzzy matching (pre-sorted by length)
    private static let allTriggers: [(trigger: String, type: VoiceCommandType)] = {
        var triggers: [(String, VoiceCommandType)] = []
        for commandType in VoiceCommandType.allCases {
            for trigger in commandType.triggerPhrases {
                triggers.append((trigger, commandType))
            }
        }
        return triggers.sorted { $0.0.count > $1.0.count }
    }()

    // Pre-sorted mishearings (longest first for correct matching)
    // Extensively trained on common Whisper transcription errors
    private static let sortedMishearings: [(key: String, value: String)] = {
        let mishearings: [String: String] = [
            // "erase" mishearings - very common
            "it is": "erase", "a race": "erase", "race": "erase", "arrays": "erase",
            "a raise": "erase", "raise": "erase", "her race": "erase", "the race": "erase",
            "erase it": "erase", "erased": "erase", "erasing": "erase", "a race last": "erase last",
            "e race": "erase", "he race": "erase", "air race": "erase", "your race": "erase",
            "erez": "erase", "eres": "erase", "iris": "erase", "arise": "erase",
            "a racer": "erase", "he raised": "erase", // common when said quickly

            // "delete" mishearings
            "the lead": "delete", "to lead": "delete", "the leet": "delete", "elite": "delete",
            "deletes": "delete", "deleted": "delete", "delete it": "delete",
            "dilate": "delete", "the late": "delete", "deal it": "delete",
            "de-leet": "delete", "deal eat": "delete",

            // "scratch that" mishearings - very common command
            "stretch": "scratch", "sketch": "scratch", "scratched": "scratch", "stretched": "scratch",
            "stretch that": "scratch that", "sketch that": "scratch that",
            "scratch it": "scratch that", "scratch this": "scratch that",
            "scratcher": "scratch that", "scratchpad": "scratch that",
            "scotch that": "scratch that", "catch that": "scratch that",
            "snatch that": "scratch that", "match that": "scratch that",

            // "undo" mishearings
            "on do": "undo", "un do": "undo", "and do": "undo", "undo that": "undo",
            "undoes": "undo", "undone": "undo", "on due": "undo", "undue": "undo",
            "i'm do": "undo", "onto": "undo", "undo it": "undo",

            // "redo" mishearings
            "re do": "redo", "read do": "redo", "we do": "redo", "redo it": "redo",

            // "summarize" mishearings
            "some arise": "summarize", "summer eyes": "summarize", "summer rise": "summarize",
            "summarise": "summarize", "summaries": "summarize", "sum arise": "summarize",
            "some a rise": "summarize", "summer ice": "summarize", "summarizing": "summarize",

            // "improve" mishearings
            "in prove": "improve", "im prove": "improve", "improved": "improve",
            "improving": "improve", "i'm proof": "improve", "i'm prove": "improve",

            // "grammar" mishearings
            "grandma": "grammar", "grammer": "grammar", "gram are": "grammar",

            // "formal" mishearings
            "for mall": "formal", "for mal": "formal", "for more": "formal",
            "formerly": "formal", "for mull": "formal",

            // "casual" mishearings
            "casual": "casual", "casually": "casual", "cash you all": "casual",
            "catch you all": "casual", "cashew": "casual",

            // "translate" mishearings
            "trans late": "translate", "trans laid": "translate", "translate to": "translate",
            "translation": "translate", "trans light": "translate",

            // "bold" mishearings
            "bolds": "bold", "bolded": "bold", "bold it": "bold", "bolt": "bold",
            "bowl": "bold", "bald": "bold", "called": "bold",

            // "italic" mishearings
            "italics": "italic", "italicize": "italic", "italicized": "italic",
            "a tallic": "italic", "metallic": "italic", "i tallic": "italic",

            // "heading" mishearings
            "head in": "heading", "head ink": "heading", "heading": "heading",
            "hitting": "heading", "hedging": "heading",

            // "paragraph" mishearings
            "para graph": "paragraph", "pair a graph": "paragraph",
            "paragraphs": "paragraph", "pair graph": "paragraph",

            // "select" mishearings
            "cell act": "select", "so elect": "select", "selects": "select",

            // "spelling" mishearings
            "spell in": "spelling", "spell ink": "spelling", "spilling": "spelling",

            // "expand" mishearings
            "expands": "expand", "expanded": "expand", "ex panned": "expand",
            "explain": "expand", // sometimes means elaborate

            // "new line" mishearings
            "newline": "new line", "new lion": "new line", "you line": "new line",
            "noon line": "new line",

            // "clear" and "start over" mishearings
            "clear it": "erase all", "start fresh": "erase all", "begin again": "erase all",
            "wipe it": "erase all", "clean slate": "erase all",

            // "select" mishearings
            "select tall": "select all", "cell lect": "select", "so lect": "select",

            // Pronunciation/enunciation command mishearings
            "say it clearly": "improve grammar", "speak better": "improve grammar",
            "pronunciation": "pronunciation", "pronounce": "pronounce",
            "enunciate": "improve grammar", "articulate": "improve grammar",
            "annunciate": "improve grammar",

            // Common filler removal (these get stripped)
            "please erase": "erase", "can you erase": "erase", "could you erase": "erase",
            "please delete": "delete", "can you delete": "delete", "could you delete": "delete",
            "please undo": "undo", "can you undo": "undo",
            "i want to": "", "i need to": "", "i'd like to": "",
            "can you": "", "could you": "", "would you": "", "please": "",

            // More polite phrase removal
            "would you mind": "", "if you could": "", "go ahead": "",
            "just": "", "maybe": "", "perhaps": "",
        ]
        return mishearings.sorted { $0.key.count > $1.key.count }
    }()

    // Natural language phrases that map to commands
    // Includes English and Hinglish variations
    private static let naturalLanguagePatterns: [(pattern: String, type: VoiceCommandType, argument: String?)] = [
        // === ERASE ALL / EVERYTHING ===
        ("erase everything", .eraseAll, nil),
        ("delete everything", .eraseAll, nil),
        ("remove everything", .eraseAll, nil),
        ("clear everything", .eraseAll, nil),
        ("erase all of it", .eraseAll, nil),
        ("delete all of it", .eraseAll, nil),
        ("get rid of everything", .eraseAll, nil),
        ("get rid of all of it", .eraseAll, nil),
        ("wipe it", .eraseAll, nil),
        ("wipe everything", .eraseAll, nil),
        ("clear it all", .eraseAll, nil),
        ("start over", .eraseAll, nil),
        ("start fresh", .eraseAll, nil),
        ("start again", .eraseAll, nil),

        // === ERASE LAST WORD(S) ===
        ("last word", .eraseLastWords, "1"),
        ("erase last word", .eraseLastWords, "1"),
        ("delete last word", .eraseLastWords, "1"),
        ("remove last word", .eraseLastWords, "1"),
        ("erase the last word", .eraseLastWords, "1"),
        ("delete the last word", .eraseLastWords, "1"),
        ("erase that word", .eraseLastWords, "1"),
        ("delete that word", .eraseLastWords, "1"),
        ("last two words", .eraseLastWords, "2"),
        ("last three words", .eraseLastWords, "3"),
        ("last four words", .eraseLastWords, "4"),
        ("last five words", .eraseLastWords, "5"),
        ("erase last two words", .eraseLastWords, "2"),
        ("erase last three words", .eraseLastWords, "3"),
        ("delete last two words", .eraseLastWords, "2"),
        ("delete last three words", .eraseLastWords, "3"),

        // === ERASE VARIATIONS (general) ===
        ("get rid of that", .eraseLastWords, "3"),
        ("take that back", .eraseLastWords, "3"),
        ("never mind", .eraseLastWords, "5"),
        ("oops", .eraseLastWords, "1"),
        ("whoops", .eraseLastWords, "1"),
        ("nope", .eraseLastWords, "1"),
        ("wrong", .eraseLastWords, "1"),
        ("remove that", .eraseLastWords, "3"),
        ("kill that", .eraseLastWords, "3"),
        ("backspace", .eraseLastWords, "1"),
        ("back space", .eraseLastWords, "1"),
        ("no no no", .eraseLastWords, "3"),
        ("wait wait", .eraseLastWords, "2"),
        ("not that", .eraseLastWords, "2"),
        ("delete this", .eraseLastWords, "3"),
        ("remove this", .eraseLastWords, "3"),
        ("clear that", .eraseLastWords, "3"),
        ("that's wrong", .eraseLastWords, "2"),
        ("forget that", .eraseLastWords, "3"),
        ("ignore that", .eraseLastWords, "3"),

        // Hinglish erase
        ("hata do", .eraseLastWords, "3"),          // "remove it"
        ("mita do", .eraseLastWords, "3"),          // "delete it"
        ("delete kar do", .eraseLastWords, "3"),    // "do delete"
        ("ye nahi", .eraseLastWords, "2"),          // "not this"
        ("galat", .eraseLastWords, "1"),            // "wrong"
        ("cancel karo", .eraseLastWords, "3"),      // "cancel it"
        ("hata de", .eraseLastWords, "3"),          // "remove"
        ("nikal do", .eraseLastWords, "3"),         // "take out"

        // === UNDO VARIATIONS ===
        ("go back", .undo, nil),
        ("revert", .undo, nil),
        ("take it back", .undo, nil),
        ("undo that", .undo, nil),
        ("bring it back", .undo, nil),
        ("step back", .undo, nil),
        ("reverse that", .undo, nil),
        ("undo last", .undo, nil),
        ("ctrl z", .undo, nil),
        ("command z", .undo, nil),

        // Hinglish undo
        ("wapas karo", .undo, nil),                 // "bring back"
        ("peeche jao", .undo, nil),                 // "go back"
        ("undo karo", .undo, nil),                  // "do undo"
        ("wapas le jao", .undo, nil),               // "take it back"
        ("pehle wala", .undo, nil),                 // "previous one"

        // === REDO VARIATIONS ===
        ("go forward", .redo, nil),
        ("redo that", .redo, nil),
        ("redo it", .redo, nil),
        ("bring that back", .redo, nil),
        ("redo last", .redo, nil),

        // Hinglish redo
        ("phir se karo", .redo, nil),              // "do again"
        ("aage jao", .redo, nil),                  // "go forward"
        ("redo karo", .redo, nil),                 // "do redo"
        ("dobara", .redo, nil),                    // "again"

        // === GRAMMAR/IMPROVE VARIATIONS ===
        ("clean this up", .improveGrammar, nil),
        ("fix this", .improveGrammar, nil),
        ("make it sound better", .improveGrammar, nil),
        ("polish this", .improveGrammar, nil),
        ("correct this", .improveGrammar, nil),
        ("improve this", .improveGrammar, nil),
        ("make this better", .improveGrammar, nil),
        ("refine this", .improveGrammar, nil),
        ("clean it up", .improveGrammar, nil),
        ("fix the grammar", .improveGrammar, nil),
        ("grammar check", .improveGrammar, nil),
        ("proofread", .improveGrammar, nil),
        ("check grammar", .improveGrammar, nil),
        ("correct grammar", .improveGrammar, nil),

        // Hinglish improve
        ("theek karo", .improveGrammar, nil),       // "fix it"
        ("sahi karo", .improveGrammar, nil),        // "correct it"
        ("sudhaar do", .improveGrammar, nil),       // "improve"
        ("better karo", .improveGrammar, nil),      // "make better"
        ("improve karo", .improveGrammar, nil),     // "do improve"
        ("grammar theek karo", .improveGrammar, nil), // "fix grammar"

        // === FORMAL VARIATIONS ===
        ("sound professional", .makeFormal, nil),
        ("make it professional", .makeFormal, nil),
        ("more formal", .makeFormal, nil),
        ("make formal", .makeFormal, nil),
        ("formalize", .makeFormal, nil),
        ("professional tone", .makeFormal, nil),
        ("business tone", .makeFormal, nil),
        ("office style", .makeFormal, nil),
        ("corporate tone", .makeFormal, nil),

        // Hinglish formal
        ("formal karo", .makeFormal, nil),          // "make formal"
        ("professional banao", .makeFormal, nil),   // "make professional"
        ("office wala style", .makeFormal, nil),    // "office style"

        // === CASUAL VARIATIONS ===
        ("sound friendly", .makeCasual, nil),
        ("make it friendly", .makeCasual, nil),
        ("less formal", .makeCasual, nil),
        ("more casual", .makeCasual, nil),
        ("make casual", .makeCasual, nil),
        ("informal tone", .makeCasual, nil),
        ("relaxed tone", .makeCasual, nil),
        ("chill tone", .makeCasual, nil),
        ("conversational", .makeCasual, nil),
        ("friendly tone", .makeCasual, nil),

        // Hinglish casual
        ("casual karo", .makeCasual, nil),          // "make casual"
        ("halka karo", .makeCasual, nil),           // "lighten it"
        ("friendly banao", .makeCasual, nil),       // "make friendly"
        ("dosti wala", .makeCasual, nil),           // "friendly style"

        // === SUMMARIZE VARIATIONS ===
        ("make it shorter", .summarize, nil),
        ("shorten this", .summarize, nil),
        ("brief version", .summarize, nil),
        ("give me the gist", .summarize, nil),
        ("summarize this", .summarize, nil),
        ("make it brief", .summarize, nil),
        ("condense this", .summarize, nil),
        ("too long", .summarize, nil),
        ("make concise", .summarize, nil),
        ("tldr", .summarize, nil),
        ("tl dr", .summarize, nil),
        ("short version", .summarize, nil),
        ("quick summary", .summarize, nil),
        ("sum it up", .summarize, nil),
        ("wrap it up", .summarize, nil),

        // Hinglish summarize
        ("chhota karo", .summarize, nil),           // "make smaller"
        ("short karo", .summarize, nil),            // "make short"
        ("summarize karo", .summarize, nil),        // "do summarize"
        ("summary de do", .summarize, nil),         // "give summary"
        ("kam karo", .summarize, nil),              // "reduce"

        // === EXPAND VARIATIONS ===
        ("make it longer", .expandText, nil),
        ("add more", .expandText, nil),
        ("elaborate on this", .expandText, nil),
        ("more details", .expandText, nil),
        ("expand this", .expandText, nil),
        ("elaborate", .expandText, nil),
        ("more information", .expandText, nil),
        ("add detail", .expandText, nil),
        ("flesh this out", .expandText, nil),
        ("develop this", .expandText, nil),
        ("extend this", .expandText, nil),
        ("too short", .expandText, nil),
        ("needs more", .expandText, nil),

        // Hinglish expand
        ("bada karo", .expandText, nil),            // "make bigger"
        ("expand karo", .expandText, nil),          // "do expand"
        ("aur likho", .expandText, nil),            // "write more"
        ("detail mein likho", .expandText, nil),    // "write in detail"
        ("lambi karo", .expandText, nil),           // "make longer"

        // === NEW LINE/PARAGRAPH ===
        ("next line", .newLine, nil),
        ("enter", .newLine, nil),
        ("return", .newLine, nil),
        ("break", .newLine, nil),
        ("line break", .newLine, nil),
        ("new line please", .newLine, nil),
        ("go to next line", .newLine, nil),
        ("next paragraph", .newParagraph, nil),
        ("new para", .newParagraph, nil),
        ("paragraph break", .newParagraph, nil),
        ("double enter", .newParagraph, nil),
        ("skip line", .newParagraph, nil),
        ("blank line", .newParagraph, nil),

        // Hinglish line/paragraph
        ("nayi line", .newLine, nil),               // "new line"
        ("next line pe jao", .newLine, nil),        // "go to next line"
        ("agle line", .newLine, nil),               // "next line"
        ("naya paragraph", .newParagraph, nil),     // "new paragraph"
        ("naya para", .newParagraph, nil),          // "new para"

        // === SELECT VARIATIONS ===
        ("select everything", .selectAll, nil),
        ("highlight everything", .selectAll, nil),
        ("select all text", .selectAll, nil),
        ("highlight all", .selectAll, nil),
        ("select the whole thing", .selectAll, nil),
        ("get everything", .selectAll, nil),

        // Hinglish select
        ("sab select karo", .selectAll, nil),       // "select all"
        ("poora select karo", .selectAll, nil),     // "select whole"

        // === SPELLING VARIATIONS ===
        ("fix spelling", .fixSpelling, nil),
        ("spell check", .fixSpelling, nil),
        ("check spelling", .fixSpelling, nil),
        ("correct spelling", .fixSpelling, nil),
        ("spelling mistakes", .fixSpelling, nil),
        ("fix typos", .fixSpelling, nil),

        // Hinglish spelling
        ("spelling theek karo", .fixSpelling, nil),  // "fix spelling"
        ("spelling check karo", .fixSpelling, nil),  // "check spelling"

        // === FORMATTING ===
        ("make bold", .makeBold, nil),
        ("make it bold", .makeBold, nil),
        ("bold this", .makeBold, nil),
        ("bold it", .makeBold, nil),
        ("bold that", .makeBold, nil),
        ("make this bold", .makeBold, nil),
        ("make that bold", .makeBold, nil),
        ("make it italic", .makeItalic, nil),
        ("make italic", .makeItalic, nil),
        ("italicize", .makeItalic, nil),
        ("italicize this", .makeItalic, nil),
        ("italicize that", .makeItalic, nil),
        ("italic this", .makeItalic, nil),
        ("italic that", .makeItalic, nil),
        ("make this italic", .makeItalic, nil),
        ("make heading", .makeHeading, nil),
        ("make it a heading", .makeHeading, nil),
        ("add heading", .makeHeading, nil),
        ("make title", .makeHeading, nil),
        ("make it a title", .makeHeading, nil),
        ("bullet point", .makeBulletList, nil),
        ("bullet points", .makeBulletList, nil),
        ("add bullet", .makeBulletList, nil),
        ("add bullets", .makeBulletList, nil),
        ("bullet list", .makeBulletList, nil),
        ("make it a list", .makeBulletList, nil),
        ("make a list", .makeBulletList, nil),

        // Hinglish formatting
        ("bold karo", .makeBold, nil),              // "make bold"
        ("italic karo", .makeItalic, nil),          // "make italic"
        ("heading banao", .makeHeading, nil),       // "make heading"
        ("bullet lagao", .makeBulletList, nil),     // "add bullet"
    ]

    // Number words to digits - comprehensive mapping
    private static let numberWords: [String: Int] = [
        // Basic numbers
        "one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
        "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10,
        "eleven": 11, "twelve": 12, "thirteen": 13, "fourteen": 14, "fifteen": 15,
        "twenty": 20,

        // Common speech patterns
        "a": 1, "the": 1, "last": 1, "single": 1,
        "couple": 2, "couple of": 2, "few": 3, "several": 4,
        "some": 3, "many": 5, "bunch": 5, "lot": 5,

        // Ordinals (treated as counts)
        "first": 1, "second": 2, "third": 3, "fourth": 4, "fifth": 5,

        // Hinglish numbers
        "ek": 1, "do": 2, "teen": 3, "char": 4, "paanch": 5,
        "chhe": 6, "saat": 7, "aath": 8, "nau": 9, "das": 10,

        // Mishearings of numbers
        "won": 1, "to": 2, "too": 2, "tree": 3, "for": 4, "fore": 4,
        "fiv": 5, "sicks": 6, "ate": 8, "nein": 9,
    ]

    // Filler words/phrases to strip from commands
    private static let fillerPatterns: [String] = [
        "please", "can you", "could you", "would you", "will you",
        "i want to", "i need to", "i'd like to", "let's",
        "go ahead and", "just", "actually", "basically",
        "um", "uh", "like", "you know", "so",
        "okay", "ok", "alright", "right",
        "hey", "hi", "hello",
        // Hinglish fillers
        "zara", "thoda", "please", "karo na", "kar do na",
        "abhi", "jaldi", "fatafat",
    ]

    // Pre-built trigger phrase lookup map: [trigger] -> (commandType, requiresArgument)
    // This converts O(n*m) iteration to O(1) lookup
    private static let triggerLookup: [String: (type: VoiceCommandType, requiresArg: Bool)] = {
        var lookup: [String: (VoiceCommandType, Bool)] = [:]
        for commandType in VoiceCommandType.allCases {
            for trigger in commandType.triggerPhrases {
                lookup[trigger.lowercased()] = (commandType, commandType.requiresArgument)
            }
        }
        return lookup
    }()

    // Pre-extracted keywords for fast semantic matching
    private static let eraseKeywords: Set<String> = ["erase", "delete", "remove", "clear", "scratch"]
    private static let aiKeywords: Set<String> = ["summar", "grammar", "improve", "formal", "casual", "spell", "expand", "elaborate"]
    private static let formatKeywords: Set<String> = ["bold", "italic", "heading", "list", "bullet"]
    private static let navigationKeywords: Set<String> = ["new", "line", "paragraph", "undo", "redo"]

    // Command history for prediction (last 5 commands)
    private var recentCommands: [VoiceCommandType] = []
    private let maxRecentCommands = 5

    func parse(_ text: String, context: AppContext? = nil) -> ParsedVoiceCommand? {
        // Get current app context if not provided
        let appContext = context ?? AppContext.current()
        debugLog("VoiceCommandParser: App context: \(appContext.appName) (\(appContext.appCategory))")

        // Normalize once, reuse throughout
        var normalized = text.lowercased().trimmingCharacters(in: .whitespacesAndNewlines)

        // Remove punctuation efficiently
        let punctuation = CharacterSet(charactersIn: ".,!?")
        normalized = normalized.unicodeScalars.filter { !punctuation.contains($0) }
            .map { String($0) }.joined()

        // Apply mishearing corrections (using pre-sorted list)
        normalized = correctMishearings(normalized)

        debugLog("VoiceCommandParser: Normalized text: '\(normalized)'")

        // Extract words once for reuse
        let words = Set(normalized.split(separator: " ").map { String($0) })
        let wordArray = Array(words)

        // Fast keyword detection using pre-built sets
        let hasEraseKeyword = !words.isDisjoint(with: Self.eraseKeywords)
        let hasAIKeyword = normalized.contains("summar") || normalized.contains("grammar") ||
                          normalized.contains("improve") || normalized.contains("formal") ||
                          normalized.contains("casual") || normalized.contains("spell") ||
                          normalized.contains("expand")

        // Check natural language patterns first (highest priority for natural speech)
        if let nlCommand = parseNaturalLanguage(normalized) {
            trackCommand(nlCommand.type)
            return nlCommand
        }

        // Check app-specific command hints
        if let appCommand = checkAppSpecificCommand(normalized, words: wordArray, context: appContext) {
            trackCommand(appCommand.type)
            return appCommand
        }

        // Smart semantic parsing with keyword hints
        if let command = parseSemanticCommand(normalized, words: wordArray,
                                               hasEraseKeyword: hasEraseKeyword,
                                               hasAIKeyword: hasAIKeyword) {
            trackCommand(command.type)
            return command
        }

        // Fast O(1) trigger phrase lookup
        if let command = parseTriggerPhrasesOptimized(normalized) {
            trackCommand(command.type)
            return command
        }

        // Fuzzy matching fallback (for slight mishearings)
        if let command = fuzzyMatchCommand(normalized) {
            trackCommand(command.type)
            return command
        }

        // Phonetic matching fallback (for sounds-like)
        if let command = phoneticMatchCommand(normalized, words: wordArray) {
            trackCommand(command.type)
            return command
        }

        debugLog("VoiceCommandParser: No command matched for '\(normalized)'")
        return nil
    }

    // MARK: - Compound Command Detection

    /// Parse compound commands like "delete that and undo" or "fix grammar then make formal"
    func parseCompound(_ text: String) -> CompoundCommand? {
        // Conjunctions that indicate compound commands
        let conjunctions = [" and then ", " then ", " and ", " after that ", " followed by "]

        for conjunction in conjunctions {
            if text.lowercased().contains(conjunction) {
                let parts = text.lowercased().components(separatedBy: conjunction)
                if parts.count >= 2 {
                    var commands: [ParsedVoiceCommand] = []

                    // Parse all parts as commands
                    for part in parts {
                        if let cmd = parse(part.trimmingCharacters(in: .whitespaces)) {
                            commands.append(cmd)
                        }
                    }

                    if commands.count >= 2 {
                        debugLog("VoiceCommandParser: Compound command detected with \(commands.count) commands")
                        return CompoundCommand(commands: commands, rawText: text)
                    }
                }
            }
        }

        // No compound found, try single command
        if let singleCommand = parse(text) {
            return CompoundCommand(commands: [singleCommand], rawText: text)
        }

        return nil
    }

    // MARK: - Natural Language Parsing

    private func parseNaturalLanguage(_ text: String) -> ParsedVoiceCommand? {
        // Check against natural language patterns (sorted by pattern length for best match)
        for (pattern, type, argument) in Self.naturalLanguagePatterns {
            if text.contains(pattern) {
                debugLog("VoiceCommandParser: Natural language matched '\(pattern)' -> \(type.displayName) [HIGH]")
                return ParsedVoiceCommand(type: type, argument: argument, rawText: text, confidence: .high)
            }
        }

        // Check for fuzzy matches against natural language patterns
        for (pattern, type, argument) in Self.naturalLanguagePatterns {
            if FuzzyMatcher.similarity(text, pattern) >= 0.8 {
                debugLog("VoiceCommandParser: Natural language fuzzy matched '\(text)' -> '\(pattern)' (\(type.displayName)) [MEDIUM]")
                return ParsedVoiceCommand(type: type, argument: argument, rawText: text, confidence: .medium)
            }
        }

        return nil
    }

    // MARK: - App-Specific Command Handling

    private func checkAppSpecificCommand(_ text: String, words: [String], context: AppContext) -> ParsedVoiceCommand? {
        // Check app-specific command hints
        for (trigger, commandType) in context.commandHints {
            if text.contains(trigger) {
                debugLog("VoiceCommandParser: App-specific match '\(trigger)' -> \(commandType.displayName) for \(context.appName)")
                return ParsedVoiceCommand(type: commandType, argument: nil, rawText: text, confidence: .medium)
            }
        }

        // Skip formatting commands in apps that don't support rich text
        if !context.supportsRichFormatting {
            // If user asked for bold/italic in terminal, suggest alternative
            if text.contains("bold") || text.contains("italic") {
                debugLog("VoiceCommandParser: Skipping formatting command - \(context.appName) doesn't support rich text")
                return nil
            }
        }

        return nil
    }

    // MARK: - Fuzzy Matching

    private func fuzzyMatchCommand(_ text: String) -> ParsedVoiceCommand? {
        var bestMatch: (trigger: String, type: VoiceCommandType, similarity: Double)?

        // Compare against all triggers
        for (trigger, type) in Self.allTriggers {
            let similarity = FuzzyMatcher.similarity(text, trigger)
            if similarity >= fuzzyMatchThreshold {
                if bestMatch.map({ similarity > $0.similarity }) ?? true {
                    bestMatch = (trigger, type, similarity)
                }
            }
        }

        if let match = bestMatch {
            let confidence: CommandConfidence = match.similarity >= 0.9 ? .high : .medium
            debugLog("VoiceCommandParser: Fuzzy matched '\(text)' -> '\(match.trigger)' (\(match.type.displayName)) similarity=\(String(format: "%.2f", match.similarity)) [\(confidence)]")
            return ParsedVoiceCommand(type: match.type, argument: nil, rawText: text, confidence: confidence)
        }

        return nil
    }

    // MARK: - Phonetic Matching

    private func phoneticMatchCommand(_ text: String, words: [String]) -> ParsedVoiceCommand? {
        guard let firstWord = words.first else { return nil }
        let inputSoundex = PhoneticMatcher.soundex(firstWord)

        // Look up potential matches by soundex
        guard let candidates = Self.triggerSoundexMap[inputSoundex] else { return nil }

        // Find best phonetic match
        for (trigger, type) in candidates {
            let triggerWords = trigger.split(separator: " ").map { String($0) }

            // Check if remaining words also match phonetically
            var matchScore = 1 // First word already matched via soundex

            if triggerWords.count > 1 && words.count > 1 {
                for i in 1..<min(triggerWords.count, words.count) {
                    if PhoneticMatcher.soundsLike(triggerWords[i], words[i]) {
                        matchScore += 1
                    }
                }
            }

            // If most words match phonetically, it's a good match
            let matchRatio = Double(matchScore) / Double(triggerWords.count)
            if matchRatio >= 0.6 {
                debugLog("VoiceCommandParser: Phonetic matched '\(text)' -> '\(trigger)' (\(type.displayName)) soundex=\(inputSoundex) matchRatio=\(String(format: "%.2f", matchRatio))")
                return ParsedVoiceCommand(type: type, argument: nil, rawText: text, confidence: .low)
            }
        }

        return nil
    }

    /// Track recent commands for prediction
    private func trackCommand(_ type: VoiceCommandType) {
        recentCommands.append(type)
        if recentCommands.count > maxRecentCommands {
            recentCommands.removeFirst()
        }
    }

    /// Get most likely next command based on history
    func predictNextCommand() -> VoiceCommandType? {
        guard !recentCommands.isEmpty else { return nil }

        // Simple frequency-based prediction
        var counts: [VoiceCommandType: Int] = [:]
        for cmd in recentCommands {
            counts[cmd, default: 0] += 1
        }
        return counts.max(by: { $0.value < $1.value })?.key
    }

    // MARK: - Semantic Parsing (Smart understanding)

    private func parseSemanticCommand(_ text: String, words: [String],
                                       hasEraseKeyword: Bool, hasAIKeyword: Bool) -> ParsedVoiceCommand? {
        // Fast path: use pre-detected keywords
        if hasEraseKeyword || text.contains("scratch that") {
            return parseEraseCommand(text, words: words)
        }

        // Undo/Redo
        if words.contains("undo") || text.contains("undo") {
            return ParsedVoiceCommand(type: .undo, argument: nil, rawText: text)
        }
        if words.contains("redo") || text.contains("redo") {
            return ParsedVoiceCommand(type: .redo, argument: nil, rawText: text)
        }

        // AI Commands
        if let aiCommand = parseAICommand(text, words: words) {
            return aiCommand
        }

        // Formatting
        if text.contains("bold") {
            return ParsedVoiceCommand(type: .makeBold, argument: nil, rawText: text)
        }
        if text.contains("italic") {
            return ParsedVoiceCommand(type: .makeItalic, argument: nil, rawText: text)
        }

        // New line/paragraph
        if text.contains("new line") || text.contains("next line") {
            return ParsedVoiceCommand(type: .newLine, argument: nil, rawText: text)
        }
        if text.contains("new paragraph") || text.contains("next paragraph") {
            return ParsedVoiceCommand(type: .newParagraph, argument: nil, rawText: text)
        }

        return nil
    }

    private func parseEraseCommand(_ text: String, words: [String]) -> ParsedVoiceCommand {
        // Check what to erase - assign confidence based on specificity

        // "erase/delete everything" or "erase/delete all" or "clear all" or "start over"
        if text.contains("everything") || text.contains("all") || text.contains("start over") {
            debugLog("VoiceCommandParser: Matched -> Erase All [HIGH]")
            return ParsedVoiceCommand(type: .eraseAll, argument: nil, rawText: text, confidence: .high)
        }

        // "erase/delete sentence" or "erase/delete last sentence" or "erase/delete the sentence"
        if text.contains("sentence") {
            debugLog("VoiceCommandParser: Matched -> Erase Last Sentence [HIGH]")
            return ParsedVoiceCommand(type: .eraseLastSentence, argument: nil, rawText: text, confidence: .high)
        }

        // "erase/delete paragraph"
        if text.contains("paragraph") {
            debugLog("VoiceCommandParser: Matched -> Erase Last Sentence (paragraph) [HIGH]")
            return ParsedVoiceCommand(type: .eraseLastSentence, argument: nil, rawText: text, confidence: .high)
        }

        // "scratch that" - erase last few words - DEFINITE (very common phrase)
        if text.contains("scratch") && text.contains("that") {
            debugLog("VoiceCommandParser: Matched -> Scratch That (erase 3 words) [DEFINITE]")
            return ParsedVoiceCommand(type: .eraseLastWords, argument: "3", rawText: text, confidence: .definite)
        }

        // "erase/delete that" - erase last dictated chunk
        if text.contains("that") && !text.contains("scratch") {
            debugLog("VoiceCommandParser: Matched -> Erase That (erase 5 words) [MEDIUM]")
            return ParsedVoiceCommand(type: .eraseLastWords, argument: "5", rawText: text, confidence: .medium)
        }

        // "erase/delete last N words" or "erase/delete N words"
        let wordCount = extractWordCount(from: text, words: words)

        // "erase/delete word" (singular) = 1 word
        if text.contains("word") && !text.contains("words") && wordCount == 1 {
            debugLog("VoiceCommandParser: Matched -> Erase 1 Word [HIGH]")
            return ParsedVoiceCommand(type: .eraseLastWords, argument: "1", rawText: text, confidence: .high)
        }

        // Default: erase with extracted count - MEDIUM confidence (inferred)
        let confidence: CommandConfidence = words.contains(where: { Int($0) != nil }) ? .high : .medium
        debugLog("VoiceCommandParser: Matched -> Erase \(wordCount) Words [\(confidence)]")
        return ParsedVoiceCommand(type: .eraseLastWords, argument: String(wordCount), rawText: text, confidence: confidence)
    }

    private func parseAICommand(_ text: String, words: [String]) -> ParsedVoiceCommand? {
        // Summarize
        if text.contains("summar") || text.contains("shorter") || text.contains("brief") || text.contains("condense") {
            debugLog("VoiceCommandParser: Matched -> Summarize")
            return ParsedVoiceCommand(type: .summarize, argument: nil, rawText: text)
        }

        // Improve/Fix grammar
        if text.contains("grammar") || text.contains("improve") || text.contains("better") ||
           text.contains("fix it") || text.contains("fix this") || text.contains("enhance") {
            debugLog("VoiceCommandParser: Matched -> Improve Grammar")
            return ParsedVoiceCommand(type: .improveGrammar, argument: nil, rawText: text)
        }

        // Make formal
        if text.contains("formal") || text.contains("professional") {
            debugLog("VoiceCommandParser: Matched -> Make Formal")
            return ParsedVoiceCommand(type: .makeFormal, argument: nil, rawText: text)
        }

        // Make casual
        if text.contains("casual") || text.contains("friendly") || text.contains("informal") {
            debugLog("VoiceCommandParser: Matched -> Make Casual")
            return ParsedVoiceCommand(type: .makeCasual, argument: nil, rawText: text)
        }

        // Fix spelling
        if text.contains("spell") {
            debugLog("VoiceCommandParser: Matched -> Fix Spelling")
            return ParsedVoiceCommand(type: .fixSpelling, argument: nil, rawText: text)
        }

        // Expand/elaborate
        if text.contains("expand") || text.contains("elaborate") || text.contains("longer") || text.contains("more detail") {
            debugLog("VoiceCommandParser: Matched -> Expand Text")
            return ParsedVoiceCommand(type: .expandText, argument: nil, rawText: text)
        }

        return nil
    }

    private func extractWordCount(from text: String, words: [String]) -> Int {
        // Look for numbers in the text
        for word in words {
            // Check digit
            if let num = Int(word), num > 0 && num <= 20 {
                return num
            }
            // Check word number using comprehensive static lookup
            // Skip contextual words that shouldn't set count
            let skipWords = Set(["last", "the", "a", "word", "words"])
            if !skipWords.contains(word), let num = Self.numberWords[word] {
                return num
            }
        }

        // Check for special patterns
        if text.contains("couple") || text.contains("couple of") {
            return 2
        }
        if text.contains("few") || text.contains("some") {
            return 3
        }
        if text.contains("several") || text.contains("many") || text.contains("bunch") {
            return 5
        }
        if text.contains("all") || text.contains("everything") {
            return 20 // Effectively "all" for erase commands
        }

        // Default based on context
        if text.contains("words") && !text.contains("word") {
            return 3 // "delete last words" = 3 words
        }
        if text.contains("sentence") {
            return 10 // Approximate sentence length
        }
        return 1 // "delete last word" = 1 word
    }

    // MARK: - Trigger Phrase Matching (Optimized with O(1) lookup)

    /// Optimized trigger phrase matching using pre-built lookup map
    private func parseTriggerPhrasesOptimized(_ text: String) -> ParsedVoiceCommand? {
        // Try direct lookup first (O(1) for exact matches) - DEFINITE confidence
        if let match = Self.triggerLookup[text] {
            debugLog("VoiceCommandParser: Direct match '\(text)' -> \(match.type.displayName) [DEFINITE]")
            return ParsedVoiceCommand(type: match.type, argument: nil, rawText: text, confidence: .definite)
        }

        // Try prefix matching with longest triggers first - HIGH confidence
        let sortedTriggers = Self.triggerLookup.keys.sorted { $0.count > $1.count }
        for trigger in sortedTriggers {
            if text.hasPrefix(trigger) {
                guard let match = Self.triggerLookup[trigger] else { continue }

                var argument: String? = nil
                if match.requiresArg {
                    let remaining = String(text.dropFirst(trigger.count)).trimmingCharacters(in: .whitespaces)
                    argument = extractArgument(for: match.type, from: remaining)
                }
                debugLog("VoiceCommandParser: Prefix matched '\(trigger)' -> \(match.type.displayName) [HIGH]")
                return ParsedVoiceCommand(type: match.type, argument: argument, rawText: text, confidence: .high)
            }
        }

        // Try contains matching - MEDIUM confidence (less certain)
        for trigger in sortedTriggers {
            if text.contains(trigger) {
                guard let match = Self.triggerLookup[trigger] else { continue }

                var argument: String? = nil
                if match.requiresArg {
                    if let range = text.range(of: trigger) {
                        let remaining = String(text[range.upperBound...]).trimmingCharacters(in: .whitespaces)
                        argument = extractArgument(for: match.type, from: remaining)
                    }
                }
                debugLog("VoiceCommandParser: Contains matched '\(trigger)' -> \(match.type.displayName) [MEDIUM]")
                return ParsedVoiceCommand(type: match.type, argument: argument, rawText: text, confidence: .medium)
            }
        }
        return nil
    }

    /// Legacy trigger phrase matching (fallback)
    private func parseTriggerPhrases(_ text: String) -> ParsedVoiceCommand? {
        return parseTriggerPhrasesOptimized(text)
    }

    private func correctMishearings(_ text: String) -> String {
        var result = text

        // First, strip filler patterns
        for filler in Self.fillerPatterns {
            result = result.replacingOccurrences(of: filler, with: " ")
        }

        // Clean up extra spaces
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        result = result.trimmingCharacters(in: .whitespaces)

        // Then apply mishearing corrections (longest first)
        for (mishearing, correction) in Self.sortedMishearings {
            result = result.replacingOccurrences(of: mishearing, with: correction)
        }

        return result
    }

    private func debugLog(_ message: @autoclosure () -> String) {}

    private func extractArgument(for type: VoiceCommandType, from text: String) -> String? {
        switch type {
        case .eraseLastWords:
            // "erase last 5 words" -> extract "5"
            let words = text.components(separatedBy: " ")
            for word in words {
                if let num = Int(word) {
                    return String(num)
                }
                // Handle word numbers
                let wordToNum = ["one": 1, "two": 2, "three": 3, "four": 4, "five": 5,
                                "six": 6, "seven": 7, "eight": 8, "nine": 9, "ten": 10]
                if let num = wordToNum[word] {
                    return String(num)
                }
            }
            return "1" // Default to 1 word

        case .replaceWord:
            // "replace X with Y" -> extract "X|Y"
            if let withRange = text.range(of: " with ") {
                let target = String(text[..<withRange.lowerBound])
                let replacement = String(text[withRange.upperBound...])
                return "\(target)|\(replacement)"
            }
            return nil

        case .translateTo:
            // "translate to Spanish" -> extract "Spanish"
            return text.isEmpty ? nil : text

        default:
            return text.isEmpty ? nil : text
        }
    }
}

// MARK: - Hotkey Configuration
struct HotkeyConfig: Codable, Equatable, Identifiable {
    var id: String { action }
    var action: String
    var keyCode: UInt16
    var modifiers: UInt
    var displayName: String
    var isEnabled: Bool

    static var defaults: [HotkeyConfig] {
        [
            HotkeyConfig(
                action: "dictate",
                keyCode: 58, // Option key
                modifiers: 0,
                displayName: "Hold to Dictate",
                isEnabled: true
            ),
            HotkeyConfig(
                action: "command_mode",
                keyCode: 56, // Shift key (left)
                modifiers: 0,
                displayName: "Command Mode (while dictating)",
                isEnabled: true
            ),
            HotkeyConfig(
                action: "hands_free_toggle",
                keyCode: 49, // Space
                modifiers: UInt(NSEvent.ModifierFlags.option.rawValue), // Option
                displayName: "Toggle Hands-Free Mode",
                isEnabled: false  // Disabled by default - interferes with normal typing
            ),
            HotkeyConfig(
                action: "cancel",
                keyCode: 53, // Escape
                modifiers: 0,
                displayName: "Cancel Dictation",
                isEnabled: true
            ),
            HotkeyConfig(
                action: "quick_command",
                keyCode: 49, // Space
                modifiers: UInt(NSEvent.ModifierFlags.control.rawValue), // Control
                displayName: "Quick Command (tap)",
                isEnabled: true
            )
        ]
    }

    var normalizedForCurrentModifierFlags: HotkeyConfig {
        var copy = self
        copy.modifiers = Self.normalizedModifiers(modifiers)
        return copy
    }

    static func normalizedModifiers(_ modifiers: UInt) -> UInt {
        var normalized = modifiers

        // Migration from the legacy Carbon-style constants previously stored by
        // TalkFlow (Command=256, Shift=512, Option=2048, Control=4096) to
        // NSEvent.ModifierFlags.rawValue, which is what NSEvent reports at run time.
        if modifiers & 256 != 0 { normalized |= UInt(NSEvent.ModifierFlags.command.rawValue) }
        if modifiers & 512 != 0 { normalized |= UInt(NSEvent.ModifierFlags.shift.rawValue) }
        if modifiers & 2048 != 0 { normalized |= UInt(NSEvent.ModifierFlags.option.rawValue) }
        if modifiers & 4096 != 0 { normalized |= UInt(NSEvent.ModifierFlags.control.rawValue) }

        // Clear the legacy bits so persistence has exactly one representation.
        normalized &= ~UInt(256 | 512 | 2048 | 4096)
        return normalized
    }

    static func normalizedList(_ configs: [HotkeyConfig]) -> [HotkeyConfig] {
        configs.map { $0.normalizedForCurrentModifierFlags }
    }

    static func modifierMask(forModifierOnlyKeyCode keyCode: UInt16) -> UInt {
        switch keyCode {
        case 58, 61: return UInt(NSEvent.ModifierFlags.option.rawValue)
        case 56, 60: return UInt(NSEvent.ModifierFlags.shift.rawValue)
        case 59, 62: return UInt(NSEvent.ModifierFlags.control.rawValue)
        case 55, 54: return UInt(NSEvent.ModifierFlags.command.rawValue)
        default: return 0
        }
    }

    var modifierString: String {
        var parts: [String] = []
        let normalized = Self.normalizedModifiers(modifiers)
        if normalized & UInt(NSEvent.ModifierFlags.command.rawValue) != 0 { parts.append("⌘") }
        if normalized & UInt(NSEvent.ModifierFlags.shift.rawValue) != 0 { parts.append("⇧") }
        if normalized & UInt(NSEvent.ModifierFlags.option.rawValue) != 0 { parts.append("⌥") }
        if normalized & UInt(NSEvent.ModifierFlags.control.rawValue) != 0 { parts.append("⌃") }
        return parts.joined()
    }

    var keyString: String {
        let specialKeys: [UInt16: String] = [
            49: "Space",
            53: "Esc",
            58: "Option",
            59: "Control",
            55: "Command",
            56: "Shift",
            63: "Fn",
            36: "Return",
            48: "Tab",
            51: "Delete",
            123: "←",
            124: "→",
            125: "↓",
            126: "↑"
        ]

        if let special = specialKeys[keyCode] {
            return special
        }

        // Convert keyCode to character
        let keyMap: [UInt16: String] = [
            0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X",
            8: "C", 9: "V", 11: "B", 12: "Q", 13: "W", 14: "E", 15: "R",
            16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
            23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0",
            30: "]", 31: "O", 32: "U", 33: "[", 34: "I", 35: "P", 37: "L",
            38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",", 44: "/",
            45: "N", 46: "M", 47: "."
        ]

        return keyMap[keyCode] ?? "Key \(keyCode)"
    }

    var fullDisplayString: String {
        if modifierString.isEmpty {
            return keyString
        }
        return "\(modifierString) + \(keyString)"
    }
}

// MARK: - Command Mode State
enum DictationMode: Equatable {
    case normal           // Regular dictation
    case command          // Listening for voice commands
    case aiProcessing     // AI is processing a command
}

// MARK: - Extended App State for Commands
extension TalkFlowSettings {
    static var defaultHotkeys: [HotkeyConfig] {
        HotkeyConfig.defaults
    }
}
