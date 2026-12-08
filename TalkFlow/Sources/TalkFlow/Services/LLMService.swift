import Foundation
import AppKit

/// The open-source edition has no remote text provider or endpoint.
actor LLMService {
    static let shared = LLMService()

    func process(text: String, instruction: String) async -> String? {
        await LocalTextProcessor.process(text: text, instruction: instruction)
    }
}

// MARK: - On-device text processing

enum LocalTextProcessor {
    static func process(text: String, instruction: String) async -> String? {
        let lowerInstruction = instruction.lowercased()

        if lowerInstruction.contains("summarize") || lowerInstruction.contains("shorter") {
            return summarize(text)
        } else if lowerInstruction.contains("grammar") || lowerInstruction.contains("improve") {
            // Use SmartTextEnhancer for best-in-class grammar improvement
            return await SmartTextEnhancer.shared.enhance(text)
        } else if lowerInstruction.contains("formal") || lowerInstruction.contains("professional") {
            let enhanced = await SmartTextEnhancer.shared.enhance(text)
            return makeFormal(enhanced)
        } else if lowerInstruction.contains("casual") || lowerInstruction.contains("friendly") {
            let enhanced = await SmartTextEnhancer.shared.enhance(text)
            return makeCasual(enhanced)
        } else if lowerInstruction.contains("spelling") {
            return await MainActor.run { fixSpelling(text) }
        } else if lowerInstruction.contains("punctuation") || lowerInstruction.contains("punctuate") {
            return await SmartTextEnhancer.shared.enhance(text)
        } else if lowerInstruction.contains("expand") || lowerInstruction.contains("elaborate") {
            // Expansion is not supported by the on-device processor.
            return text
        } else if lowerInstruction.contains("translate") {
            // Text-command translation is not provided by this processor.
            return nil
        }

        // Default: use SmartTextEnhancer for full enhancement
        return await SmartTextEnhancer.shared.enhance(text)
    }

    // MARK: - Smart Punctuation

    /// Exclamatory words that typically end with "!"
    private static let exclamatoryWords: Set<String> = [
        "sure", "okay", "ok", "great", "wow", "yes", "no", "yeah", "yep", "nope",
        "nice", "cool", "awesome", "perfect", "excellent", "amazing", "fantastic",
        "alright", "right", "exactly", "absolutely", "definitely", "certainly",
        "fine", "good", "done", "agreed", "thanks", "thank you", "please",
        "hello", "hi", "hey", "bye", "goodbye", "welcome", "sorry", "oops",
        "wait", "stop", "go", "come", "look", "listen", "watch", "careful"
    ]

    /// Short affirmative/response phrases
    private static let shortPhrases: Set<String> = [
        "you go", "go ahead", "that works", "sounds good", "makes sense",
        "got it", "i see", "i know", "i understand", "of course",
        "no problem", "no worries", "for sure", "i agree", "i think so",
        "that's right", "that's true", "that's fine", "that's good"
    ]

    /// Add intelligent punctuation to transcribed text
    static func addSmartPunctuation(_ text: String) -> String {
        var result = text
        let words = text.split(separator: " ", omittingEmptySubsequences: false).map { String($0) }

        guard words.count > 1 else {
            return capitalizeSentences(text)
        }

        var processedWords: [String] = []
        var i = 0

        while i < words.count {
            let word = words[i].lowercased().trimmingCharacters(in: .punctuationCharacters)

            // Check for exclamatory single words at position
            if exclamatoryWords.contains(word) {
                let originalWord = words[i]
                let cleanWord = originalWord.trimmingCharacters(in: .punctuationCharacters)

                // Check if next word starts a new thought (capital or common sentence starter)
                let isEndOfPhrase = i + 1 < words.count && (
                    words[i + 1].first?.isUppercase == true ||
                    isNewThoughtStarter(words[i + 1].lowercased()) ||
                    (i + 1 < words.count && words[i + 1].lowercased() == "but") ||
                    (i + 1 < words.count && words[i + 1].lowercased() == "and") ||
                    (i + 1 < words.count && words[i + 1].lowercased() == "so")
                )

                if isEndOfPhrase && !originalWord.hasSuffix("!") && !originalWord.hasSuffix(".") && !originalWord.hasSuffix("?") {
                    processedWords.append(cleanWord + "!")
                } else {
                    processedWords.append(originalWord)
                }
                i += 1
                continue
            }

            // Check for two-word short phrases
            if i + 1 < words.count {
                let twoWordPhrase = "\(word) \(words[i + 1].lowercased().trimmingCharacters(in: .punctuationCharacters))"
                if shortPhrases.contains(twoWordPhrase) {
                    let phrase = "\(words[i]) \(words[i + 1].trimmingCharacters(in: .punctuationCharacters))"

                    // Check if next word after phrase starts new thought
                    let nextIdx = i + 2
                    let isEndOfPhrase = nextIdx < words.count && (
                        words[nextIdx].first?.isUppercase == true ||
                        isNewThoughtStarter(words[nextIdx].lowercased()) ||
                        words[nextIdx].lowercased() == "but" ||
                        words[nextIdx].lowercased() == "and"
                    )

                    if isEndOfPhrase {
                        processedWords.append(phrase + ".")
                    } else {
                        processedWords.append(phrase)
                    }
                    i += 2
                    continue
                }
            }

            // Check for question patterns
            if isQuestionWord(word) && !hasQuestionMarkLater(words, from: i) {
                // This might be the start of a question
                processedWords.append(words[i])
            } else {
                processedWords.append(words[i])
            }

            i += 1
        }

        result = processedWords.joined(separator: " ")

        // Clean up spacing around punctuation
        result = result.replacingOccurrences(of: " !", with: "!")
        result = result.replacingOccurrences(of: " .", with: ".")
        result = result.replacingOccurrences(of: " ?", with: "?")
        result = result.replacingOccurrences(of: "  ", with: " ")

        // Ensure proper capitalization after punctuation
        result = capitalizeSentences(result)

        // Add final period if missing
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && !trimmed.hasSuffix(".") && !trimmed.hasSuffix("!") && !trimmed.hasSuffix("?") {
            result = trimmed + "."
        }

        return result
    }

    /// Check if word typically starts a new thought/sentence
    private static func isNewThoughtStarter(_ word: String) -> Bool {
        let starters: Set<String> = [
            "i", "you", "we", "they", "he", "she", "it", "the", "this", "that",
            "but", "however", "although", "though", "while", "when", "if",
            "so", "therefore", "thus", "hence", "also", "additionally",
            "first", "second", "third", "finally", "lastly", "next", "then",
            "let", "let's", "maybe", "perhaps", "actually", "basically"
        ]
        return starters.contains(word.lowercased())
    }

    /// Check if word is a question word
    private static func isQuestionWord(_ word: String) -> Bool {
        let questionWords: Set<String> = ["what", "when", "where", "why", "how", "who", "which", "whose", "whom"]
        return questionWords.contains(word.lowercased())
    }

    /// Check if there's already a question mark later in the sentence
    private static func hasQuestionMarkLater(_ words: [String], from index: Int) -> Bool {
        for i in index..<words.count {
            if words[i].contains("?") {
                return true
            }
            // Stop at sentence boundary
            if words[i].hasSuffix(".") || words[i].hasSuffix("!") {
                return false
            }
        }
        return false
    }

    private static func summarize(_ text: String) -> String {
        let sentences = text.components(separatedBy: ". ")
        if sentences.count > 3 {
            // Keep first 2 sentences as summary
            return sentences.prefix(2).joined(separator: ". ") + "."
        }
        return text
    }

    private static func improveGrammar(_ text: String) -> String {
        var result = text

        // Fix contractions
        result = result.replacingOccurrences(of: "dont", with: "don't")
        result = result.replacingOccurrences(of: "cant", with: "can't")
        result = result.replacingOccurrences(of: "wont", with: "won't")
        result = result.replacingOccurrences(of: "didnt", with: "didn't")
        result = result.replacingOccurrences(of: "doesnt", with: "doesn't")
        result = result.replacingOccurrences(of: "isnt", with: "isn't")
        result = result.replacingOccurrences(of: "arent", with: "aren't")
        result = result.replacingOccurrences(of: "wasnt", with: "wasn't")
        result = result.replacingOccurrences(of: "werent", with: "weren't")
        result = result.replacingOccurrences(of: "havent", with: "haven't")
        result = result.replacingOccurrences(of: "hasnt", with: "hasn't")
        result = result.replacingOccurrences(of: "couldnt", with: "couldn't")
        result = result.replacingOccurrences(of: "wouldnt", with: "wouldn't")
        result = result.replacingOccurrences(of: "shouldnt", with: "shouldn't")

        // Fix spacing and capitalization
        result = result.replacingOccurrences(of: " i ", with: " I ")
        result = result.replacingOccurrences(of: " i'", with: " I'")
        result = result.replacingOccurrences(of: "  ", with: " ")
        result = result.replacingOccurrences(of: " ,", with: ",")
        result = result.replacingOccurrences(of: " .", with: ".")

        // Ensure proper sentence capitalization
        result = capitalizeSentences(result)

        // Add period if missing
        let trimmed = result.trimmingCharacters(in: .whitespaces)
        if !trimmed.isEmpty && !trimmed.hasSuffix(".") && !trimmed.hasSuffix("!") && !trimmed.hasSuffix("?") {
            result = trimmed + "."
        }

        return result
    }

    private static func capitalizeSentences(_ text: String) -> String {
        var result = ""
        var capitalizeNext = true

        for char in text {
            if capitalizeNext && char.isLetter {
                result.append(char.uppercased())
                capitalizeNext = false
            } else {
                result.append(char)
                if char == "." || char == "!" || char == "?" {
                    capitalizeNext = true
                }
            }
        }

        return result
    }

    private static func makeFormal(_ text: String) -> String {
        var result = improveGrammar(text)

        let formalReplacements: [(String, String)] = [
            ("gonna", "going to"),
            ("wanna", "want to"),
            ("gotta", "have to"),
            ("kinda", "kind of"),
            ("sorta", "sort of"),
            ("dunno", "do not know"),
            ("yeah", "yes"),
            ("yep", "yes"),
            ("nope", "no"),
            ("nah", "no"),
            ("hey", "hello"),
            ("hi", "hello"),
            ("thanks", "thank you"),
            ("thx", "thank you"),
            ("ok", "agreed"),
            ("okay", "agreed"),
            ("cool", "acceptable"),
            ("awesome", "excellent"),
            ("great", "excellent"),
            ("stuff", "items"),
            ("things", "matters"),
            ("a lot", "significantly"),
            ("lots of", "numerous"),
            ("really", "particularly"),
            ("pretty", "quite"),
            ("kind of", "somewhat"),
            ("basically", "essentially"),
            ("actually", "in fact"),
            ("like", "such as"),
            ("get", "obtain"),
            ("got", "obtained"),
            ("big", "substantial"),
            ("small", "minor"),
            ("good", "satisfactory"),
            ("bad", "unsatisfactory"),
            ("nice", "pleasant")
        ]

        for (informal, formal) in formalReplacements {
            // Word boundary replacement
            result = result.replacingOccurrences(
                of: "\\b\(informal)\\b",
                with: formal,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return result
    }

    private static func makeCasual(_ text: String) -> String {
        var result = text

        let casualReplacements: [(String, String)] = [
            ("going to", "gonna"),
            ("want to", "wanna"),
            ("have to", "gotta"),
            ("kind of", "kinda"),
            ("sort of", "sorta"),
            ("hello", "hey"),
            ("thank you", "thanks"),
            ("agreed", "ok"),
            ("excellent", "awesome"),
            ("satisfactory", "good"),
            ("unsatisfactory", "bad"),
            ("substantial", "big"),
            ("minor", "small"),
            ("obtain", "get"),
            ("obtained", "got"),
            ("numerous", "lots of"),
            ("significantly", "a lot"),
            ("particularly", "really"),
            ("somewhat", "kinda"),
            ("essentially", "basically"),
            ("in fact", "actually"),
            ("pleasant", "nice")
        ]

        for (formal, casual) in casualReplacements {
            result = result.replacingOccurrences(
                of: "\\b\(formal)\\b",
                with: casual,
                options: [.regularExpression, .caseInsensitive]
            )
        }

        return result
    }

    @MainActor
    private static func fixSpelling(_ text: String) -> String {
        let checker = NSSpellChecker.shared
        var result = text
        var searchStart = 0

        while searchStart < result.count {
            let misspelledRange = checker.checkSpelling(of: result, startingAt: searchStart)

            if misspelledRange.location == NSNotFound || misspelledRange.location >= result.utf16.count {
                break
            }

            if let correction = checker.correction(forWordRange: misspelledRange, in: result, language: "en", inSpellDocumentWithTag: 0) {
                let nsResult = result as NSString
                result = nsResult.replacingCharacters(in: misspelledRange, with: correction)
                searchStart = misspelledRange.location + correction.count
            } else {
                searchStart = misspelledRange.location + misspelledRange.length
            }
        }

        return result
    }
}
