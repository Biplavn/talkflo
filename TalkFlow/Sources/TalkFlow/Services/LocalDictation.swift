import Foundation
import os

enum LocalDictation {
    private static let metrics = Logger(subsystem: "com.bartlabs.talkflo", category: "DictationPerformance")

    static func record(_ stage: String, since start: UInt64, outcome: String) {
        let milliseconds = Double(DispatchTime.now().uptimeNanoseconds - start) / 1_000_000
        metrics.notice("\(stage, privacy: .public): \(milliseconds, format: .fixed(precision: 1), privacy: .public) ms [\(outcome, privacy: .public)]")
    }

    /// A single pass: alternatives do not cascade into one another, and literal
    /// replacement text is never interpreted as a regex substitution template.
    static func applyDictionary(_ text: String, entries: [String]) -> String {
        var replacements: [String: String] = [:]
        for entry in entries {
            let parts = entry.split(separator: "→", maxSplits: 1, omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            guard let source = parts.first, let replacement = parts.last,
                  !source.isEmpty, !replacement.isEmpty, source.utf16.count <= 120, replacement.utf16.count <= 120
            else { continue }
            let key = source.lowercased()
            if replacements[key] == nil { replacements[key] = replacement }
        }
        guard !replacements.isEmpty else { return text }
        let alternatives = replacements.keys.sorted {
            $0.count == $1.count ? $0 < $1 : $0.count > $1.count
        }.map(NSRegularExpression.escapedPattern(for:)).joined(separator: "|")
        let word = #"[\p{L}\p{M}\p{N}_]"#
        guard let regex = try? NSRegularExpression(pattern: "(?<!\(word))(?:\(alternatives))(?!\(word))", options: .caseInsensitive)
        else { return text }
        let result = NSMutableString(string: text)
        for match in regex.matches(in: text, range: NSRange(text.startIndex..., in: text)).reversed() {
            guard let range = Range(match.range, in: text),
                  let replacement = replacements[String(text[range]).lowercased()]
            else { continue }
            result.replaceCharacters(in: match.range, with: replacement)
        }
        return result as String
    }

    static func cleanupPreview(_ text: String, forMail: Bool) -> String {
        // Intentionally modest: no rewriting, inferred commands, cloud requests or app inspection.
        let compact = text
            .components(separatedBy: .newlines)
            .map { $0.replacingOccurrences(of: #"[\t ]+"#, with: " ", options: .regularExpression)
                .trimmingCharacters(in: .whitespaces) }
            .joined(separator: "\n")
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: #" +([,;:!?])"#, with: "$1", options: .regularExpression)
        guard forMail, let first = compact.first else { return compact }
        let capitalized = first.uppercased() + compact.dropFirst()
        guard let last = capitalized.last, last.isLetter else { return capitalized }
        return capitalized + (last.unicodeScalars.contains { (0x0900...0x097f).contains($0.value) } ? "।" : ".")
    }
}

struct DictationAudioExtent: Equatable {
    let sampleCount: Int
    let discarded: Int

    func canReuse(lastDecoded: Self?, hasText: Bool) -> Bool {
        hasText && sampleCount > 0 && self == lastDecoded
    }
}
