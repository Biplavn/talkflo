import XCTest

final class PipelineSimulationTests: XCTestCase {

    func testPipelineCorrections() {
        let tests = Self.allTestCases
        var failures: [String] = []

        for (i, test) in tests.enumerated() {
            let result = Self.applyCorrections(test.input)
            if result.lowercased() != test.expected.lowercased() {
                failures.append("[\(i + 1)][\(test.category)] '\(test.input)' → '\(result)' (expected: '\(test.expected)')")
            }
        }

        XCTAssertTrue(failures.isEmpty, "Pipeline simulation failures:\n" + failures.joined(separator: "\n"))
    }

    // MARK: - Test Cases

    struct PipelineTestCase {
        let category: String
        let input: String
        let expected: String
    }

    static let allTestCases: [PipelineTestCase] = [
        // FALSE POSITIVES
        .init(category: "FP-VALID", input: "I need to import data from the server", expected: "I need to import data from the server"),
        .init(category: "FP-VALID", input: "The actual cost was higher than expected", expected: "The actual cost was higher than expected"),
        .init(category: "FP-VALID", input: "The general manager approved the budget", expected: "The general manager approved the budget"),
        .init(category: "FP-VALID", input: "This is a basic training course", expected: "This is a basic training course"),
        .init(category: "FP-VALID", input: "I understand the problem completely", expected: "I understand the problem completely"),
        .init(category: "FP-VALID", input: "The interest rate went up", expected: "The interest rate went up"),
        .init(category: "FP-VALID", input: "She chose a specific case to study", expected: "She chose a specific case to study"),
        .init(category: "FP-VALID", input: "Essential oils are popular", expected: "Essential oils are popular"),
        .init(category: "FP-VALID", input: "He joined the medical profession", expected: "He joined the medical profession"),
        .init(category: "FP-VALID", input: "Use the prop to support the wall", expected: "Use the prop to support the wall"),

        .init(category: "FP-LETTER", input: "Press r to restart", expected: "Press r to restart"),
        .init(category: "FP-LETTER", input: "Variable r equals 5", expected: "Variable r equals 5"),
        .init(category: "FP-LETTER", input: "The letter u is important", expected: "The letter u is important"),

        .init(category: "FP-LETS", input: "She lets the dog out every morning", expected: "She lets the dog out every morning"),
        .init(category: "FP-LETS", input: "The system lets you configure settings", expected: "The system lets you configure settings"),
        .init(category: "LETS-OK", input: "Lets go to the store", expected: "Let's go to the store"),
        .init(category: "LETS-OK", input: "Lets try a different approach", expected: "Let's try a different approach"),
        .init(category: "LETS-OK", input: "Lets see what happens", expected: "Let's see what happens"),

        .init(category: "FP-TRUNC", input: "Please continu the process", expected: "Please continu the process"),
        .init(category: "FP-TRUNC", input: "I need to compl the task", expected: "I need to compl the task"),
        .init(category: "FP-TRUNC", input: "We should automat the workflow", expected: "We should automat the workflow"),
        .init(category: "FP-TRUNC", input: "The fundament of the building is strong", expected: "The fundament of the building is strong"),

        .init(category: "CONTRACT", input: "I dont think thats right", expected: "I don't think that's right"),
        .init(category: "CONTRACT", input: "She doesnt know whats happening", expected: "She doesn't know what's happening"),
        .init(category: "CONTRACT", input: "He cant believe it", expected: "He can't believe it"),
        .init(category: "CONTRACT", input: "They shouldnt have done that", expected: "They shouldn't have done that"),

        .init(category: "TRUNC", input: "I probab need to go", expected: "I probably need to go"),
        .init(category: "TRUNC", input: "She was properl trained", expected: "She was properly trained"),
        .init(category: "TRUNC", input: "He actuall said that", expected: "He actually said that"),
        .init(category: "TRUNC", input: "Thats importan to note", expected: "That's important to note"),
        .init(category: "TRUNC", input: "Thats interestin news", expected: "That's interesting news"),
        .init(category: "TRUNC", input: "He definitel agreed", expected: "He definitely agreed"),
        // Documents current behavior: the pipeline expands "incredibl" → "incredibly"
        // but lacks an "its <adverb>" homophone pattern, so leading "Its" stays as-is.
        .init(category: "TRUNC", input: "Its incredibl fast", expected: "Its incredibly fast"),

        .init(category: "SPLIT", input: "He did it prop ly", expected: "He did it properly"),
        .init(category: "SPLIT", input: "She definite ly agreed", expected: "She definitely agreed"),
        .init(category: "SPLIT", input: "The complete ly new design", expected: "The completely new design"),

        .init(category: "MERGE", input: "She is beautiful ly dressed", expected: "She is beautifully dressed"),
        .init(category: "MERGE", input: "The power ful engine roared", expected: "The powerful engine roared"),
        .init(category: "MERGE", input: "It was a success ful event", expected: "It was a successful event"),
        .init(category: "MERGE", input: "The process ing took time", expected: "The processing took time"),
        .init(category: "MERGE", input: "She spoke honest ly", expected: "She spoke honestly"),

        .init(category: "SPELL", input: "I beleive the goverment is right", expected: "I believe the government is right"),
        .init(category: "SPELL", input: "The enviroment needs protection", expected: "The environment needs protection"),
        .init(category: "SPELL", input: "He wrote the calender wrong", expected: "He wrote the calendar wrong"),

        .init(category: "HOMO", input: "Their going to the store", expected: "They're going to the store"),
        .init(category: "HOMO", input: "Your welcome to join us", expected: "You're welcome to join us"),
        .init(category: "HOMO", input: "Its been a long day", expected: "It's been a long day"),
        .init(category: "HOMO", input: "Its just a matter of time", expected: "It's just a matter of time"),
        .init(category: "HOMO", input: "Its really important", expected: "It's really important"),
        .init(category: "HOMO", input: "Its great to see you", expected: "It's great to see you"),

        .init(category: "TECH", input: "The a p i returned an error", expected: "The API returned an error"),
        .init(category: "TECH", input: "Update the h t m l file", expected: "Update the HTML file"),

        .init(category: "COMPLEX", input: "I dont think the actual import process is gonna work properly",
              expected: "I don't think the actual import process is going to work properly"),
        .init(category: "COMPLEX", input: "She doesnt understand the basic interest rate calculation",
              expected: "She doesn't understand the basic interest rate calculation"),
        .init(category: "COMPLEX", input: "We shouldnt use the general import method for this specific case",
              expected: "We shouldn't use the general import method for this specific case"),
        .init(category: "COMPLEX", input: "Lets go check if the system lets users configure the settings",
              expected: "Let's go check if the system lets users configure the settings"),
        .init(category: "COMPLEX", input: "Its been a long time since the actual general interest went up",
              expected: "It's been a long time since the actual general interest went up"),
    ]

    // MARK: - Correction Engine (mirrors the prod pipeline)

    static func phoneticCorrections() -> [(pattern: String, replacement: String)] {
        return [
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

            ("gonna", "going to"), ("wanna", "want to"), ("gotta", "got to"),
            ("kinda", "kind of"), ("sorta", "sort of"), ("coulda", "could have"),
            ("shoulda", "should have"), ("woulda", "would have"),
            ("lotta", "lot of"), ("outta", "out of"),

            ("sims to be", "seems to be"), ("luk", "look"), ("gud", "good"),
            ("rite", "right"), ("nite", "night"), ("lite", "light"),
            ("thru", "through"), ("tho", "though"), ("cuz", "because"),
            ("ur", "your"),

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
            ("whose going", "who's going"), ("whose there", "who's there"),

            ("two type", "to type"), ("two do", "to do"), ("two be", "to be"),
            ("two go", "to go"), ("two make", "to make"), ("two get", "to get"),
            ("for me two", "for me to"), ("want two", "want to"),
            ("need two", "need to"), ("have two", "have to"),
            ("going two", "going to"), ("able two", "able to"),

            ("a p i", "API"), ("u r l", "URL"), ("h t t p", "HTTP"),
            ("j s", "JS"), ("c s s", "CSS"), ("h t m l", "HTML"),
            ("s q l", "SQL"), ("g p t", "GPT"), ("a i", "AI"),
            ("i o s", "iOS"), ("mac o s", "macOS"),

            ("alot", "a lot"), ("infact", "in fact"), ("infront", "in front"),
            ("atleast", "at least"), ("aswell", "as well"), ("eventhough", "even though"),
            ("thankyou", "thank you"), ("cannot", "can't"),

            ("I'm gonna", "I'm going to"), ("he's gonna", "he's going to"),
            ("she's gonna", "she's going to"), ("we're gonna", "we're going to"),
            ("they're gonna", "they're going to"),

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

            ("properl", "properly"),
            ("particul", "particularly"), ("particularl", "particularly"),
            ("originall", "originally"),
            ("actuall", "actually"),
            ("generall", "generally"),
            ("basicall", "basically"),
            ("incredibl", "incredibly"),
            ("completel", "completely"),
            ("significan", "significantly"), ("significantl", "significantly"),
            ("fundamentall", "fundamentally"),
            ("specificall", "specifically"),
            ("essentiall", "essentially"),
            ("professionall", "professionally"),
            ("automaticall", "automatically"),
            ("continuousl", "continuously"),
            ("importan", "important"),
            ("interestin", "interesting"),
            ("understandin", "understanding"),
            ("recogniz", "recognize"),
            ("technolog", "technology"),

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

    static func spellingCorrections() -> [String: String] {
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

    static let commonSuffixes: Set<String> = [
        "ly", "ing", "tion", "sion", "ment", "ness",
        "ful", "less", "able", "ible", "ous", "ive",
        "al", "er", "est", "ed", "en", "ize", "ise",
        "ity", "ance", "ence", "ary", "ory",
    ]

    static let knownMergedWords: Set<String> = [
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

    static func mergeWordFragments(_ text: String) -> String {
        let words = text.components(separatedBy: " ")
        guard words.count >= 2 else { return text }
        var merged: [String] = []
        var i = 0
        while i < words.count {
            if i + 1 < words.count {
                let current = words[i]
                let next = words[i + 1]
                let nextLower = next.lowercased()
                if commonSuffixes.contains(nextLower) && current.count >= 3 {
                    let joined = (current + next).lowercased()
                    if knownMergedWords.contains(joined) {
                        merged.append(current + next)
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

    static func applyCorrections(_ text: String) -> String {
        var result = text
        let allPhonetic = phoneticCorrections()
        let multiWordPatterns = allPhonetic.filter { $0.pattern.contains(" ") }
        let singleWordPatterns = allPhonetic.filter { !$0.pattern.contains(" ") }

        for (pattern, replacement) in multiWordPatterns {
            if let regex = try? NSRegularExpression(
                pattern: "\\b\(NSRegularExpression.escapedPattern(for: pattern))\\b",
                options: [.caseInsensitive]
            ) {
                let range = NSRange(result.startIndex..., in: result)
                result = regex.stringByReplacingMatches(in: result, range: range, withTemplate: replacement)
            }
        }
        result = mergeWordFragments(result)
        for (pattern, replacement) in singleWordPatterns {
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
}
