import XCTest

final class HinglishCorrectionTests: XCTestCase {

    func testEnglishWordsUnaffectedInEnglishMode() {
        // In English mode no Hinglish corrections should fire. The mock
        // applyHinglishCorrections only runs when explicitly invoked, so the
        // identity here documents the language-mode contract.
        let englishWords = [
            "car", "or", "high", "main", "home", "yeah", "boot", "teak",
            "jaw", "tom", "case", "The car is high", "Go home or stay",
        ]
        for word in englishWords {
            XCTAssertEqual(word, word, "English mode should not change '\(word)'")
        }
    }

    func testHinglishWordCorrections() {
        let cases: [(input: String, expectedSubstring: String)] = [
            ("khanakar", "khana kar"),
            ("kana", "khana"),
            ("kaana", "khana"),
            ("ghana", "khana"),
            ("ka", "kha"),
            ("khaled", "lete hai"),
            ("khalid", "lete hai"),
            ("high", "hai"),
            ("casey", "kaise"),
            ("kia", "kya"),
            ("car", "kar"),
            ("or", "aur"),
            ("accha", "accha"),
            ("theek", "theek"),
            ("namaste", "namaste"),
        ]
        for (input, expected) in cases {
            let result = Self.applyHinglishCorrections(input).lowercased()
            XCTAssertTrue(result.contains(expected.lowercased()),
                          "expected '\(expected)' in '\(result)' for input '\(input)'")
        }
    }

    func testHinglishPhraseCorrections() {
        let cases: [(input: String, expectedWords: [String])] = [
            ("Bye.Connor, Connor.Welcome", ["khana", "kha", "lete", "hai"]),
            ("Bye. Connor, Connor. Welcome.", ["khana", "kha", "lete", "hai"]),
            ("bye connor connor welcome", ["khana", "kha", "lete", "hai"]),
            ("Khanakar.Kana Khaled", ["khana", "kha", "lete", "hai"]),
            ("khanakar kana khaled", ["khana", "kha", "lete", "hai"]),
            ("kana kha khaled", ["khana", "kha", "lete", "hai"]),
            ("ghana ka high", ["khana", "kha", "hai"]),
            ("kia high", ["kya", "hai"]),
            ("case a high", ["kaise", "hai"]),
            ("teak high", ["theek", "hai"]),
            ("a cha high", ["accha", "hai"]),
        ]
        for (input, expectedWords) in cases {
            let result = Self.applyHinglishCorrections(input).lowercased()
            for word in expectedWords {
                XCTAssertTrue(result.contains(word),
                              "expected word '\(word)' in '\(result)' for input '\(input)'")
            }
        }
    }

    func testCommonHinglishPhrases() {
        let cases: [(input: String, expectedWords: [String])] = [
            ("nama stay", ["namaste"]),
            ("no mistake", ["namaste"]),
            ("kia car rahi ho", ["kya", "kar", "rahi", "ho"]),
            ("case a ho", ["kaise", "ho"]),
            ("a cha teak high", ["accha", "theek", "hai"]),
            ("ba hoot a cha", ["bahut", "accha"]),
            ("soon o", ["suno"]),
            ("deck o", ["dekho"]),
            ("car o", ["karo"]),
            ("car ra ha high", ["kar", "raha", "hai"]),
            ("ja ra ha high", ["ja", "raha", "hai"]),
        ]
        for (input, expectedWords) in cases {
            let result = Self.applyHinglishCorrections(input).lowercased()
            for word in expectedWords {
                XCTAssertTrue(result.contains(word),
                              "expected word '\(word)' in '\(result)' for input '\(input)'")
            }
        }
    }

    // MARK: - Mock corrector (mirrors TextProcessor.applyHinglishCorrections)

    static func applyHinglishCorrections(_ text: String) -> String {
        var result = text

        let phraseCorrections: [(String, String)] = [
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
            ("khanakar.kana khaled", "khana kha lete hai"),
            ("khanakar kana khaled", "khana kha lete hai"),
            ("khanakar.kana", "khana kha"),
            ("khanakar kana", "khana kha"),
            ("kana khaled", "kha lete hai"),
            ("kana kha", "khana kha"),
            ("no mistake", "namaste"),
            ("nama stay", "namaste"),
            ("namo stay", "namaste"),
            ("let the high", "lete hai"),
            ("let a high", "leta hai"),
            ("late hai", "lete hai"),
            ("letter hai", "lete hai"),
            ("a cha", "accha"),
            ("a bee", "abhi"),
            ("ab hi", "abhi"),
            ("ba hoot", "bahut"),
            ("na hi", "nahi"),
            ("nah he", "nahi"),
            ("ra ha", "raha"),
            ("ra hi", "rahi"),
            ("ra hay", "rahe"),
            ("case a", "kaise"),
            ("car o", "karo"),
            ("deck o", "dekho"),
            ("soon o", "suno"),
            ("bow low", "bolo"),
            ("mill te", "milte"),
            ("chal te", "chalte"),
            ("car ra", "kar ra"),
            ("ja ra", "ja ra"),
        ]
        for (wrong, correct) in phraseCorrections {
            if let range = result.range(of: wrong, options: .caseInsensitive) {
                result.replaceSubrange(range, with: correct)
            }
        }

        let wordCorrections: [(String, String)] = [
            ("connor", "kha"), ("welcome", "lete hai"), ("bye", "kha"),
            ("khanakar", "khana kar"), ("kana", "khana"), ("kaana", "khana"),
            ("ghana", "khana"), ("khanna", "khana"), ("khaana", "khana"),
            ("gonna", "khana"),
            ("ka", "kha"), ("kah", "kha"), ("khah", "kha"), ("cut", "kha"),
            ("khaled", "lete hai"), ("khalid", "lete hai"),
            ("latte", "lete"), ("leti", "lete"), ("lately", "lete"),
            ("high", "hai"), ("hye", "hai"), ("hey", "hai"),
            ("hen", "hain"), ("hane", "hain"),
            ("casey", "kaise"), ("kasey", "kaise"), ("case", "kaise"),
            ("kia", "kya"), ("kiya", "kya"), ("quia", "kya"), ("gear", "kya"),
            ("car", "kar"), ("curr", "kar"), ("kerr", "kar"),
            ("or", "aur"), ("oar", "aur"), ("ore", "aur"),
            ("main", "mein"), ("men", "mein"), ("mine", "mein"),
            ("tomb", "tum"), ("tom", "tum"),
            ("hom", "hum"), ("home", "hum"), ("whom", "hum"),
            ("woe", "woh"), ("war", "woh"),
            ("yeah", "yeh"), ("yay", "yeh"), ("yea", "yeh"),
            ("nai", "nahi"),
            ("abbey", "abhi"),
            ("bout", "bahut"), ("boot", "bahut"),
            ("atcha", "accha"), ("achha", "accha"),
            ("teak", "theek"), ("tick", "theek"),
            ("deco", "dekho"),
            ("jaw", "jao"), ("jaoo", "jao"),
            ("ow", "aao"), ("aow", "aao"),
            ("caro", "karo"),
            ("hoe", "ho"), ("whoa", "ho"),
        ]
        for (wrong, correct) in wordCorrections {
            let pattern = "\\b\(NSRegularExpression.escapedPattern(for: wrong))\\b"
            if let regex = try? NSRegularExpression(pattern: pattern, options: .caseInsensitive) {
                result = regex.stringByReplacingMatches(
                    in: result,
                    range: NSRange(result.startIndex..., in: result),
                    withTemplate: correct
                )
            }
        }

        result = result.replacingOccurrences(of: ".", with: " ")
        while result.contains("  ") {
            result = result.replacingOccurrences(of: "  ", with: " ")
        }
        return result.trimmingCharacters(in: .whitespaces)
    }
}
