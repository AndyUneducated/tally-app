import Foundation

/// Splits text into number runs and the rest: digits, and the separators and signs between or
/// right before them ("1,429.46", "-3", "3.4/5"), are a number; letters, spaces and symbols
/// ("$", "h", "年") are not.
public enum NumberRuns {
    public struct Run: Equatable, Sendable {
        public var text: String
        public var isNumber: Bool

        public init(text: String, isNumber: Bool) {
            self.text = text
            self.isNumber = isNumber
        }
    }

    public static func split(_ text: String) -> [Run] {
        let chars = Array(text)
        func isDigit(_ i: Int) -> Bool { chars.indices.contains(i) && chars[i].isNumber }
        func isJoiner(_ c: Character) -> Bool { ".,:/%-−+'\u{2060}".contains(c) }
        var runs: [Run] = []
        for (i, c) in chars.enumerated() {
            let numeric = c.isNumber || (isJoiner(c) && (isDigit(i - 1) || isDigit(i + 1)))
            if let last = runs.last, last.isNumber == numeric {
                runs[runs.count - 1].text.append(c)
            } else {
                runs.append(Run(text: String(c), isNumber: numeric))
            }
        }
        return runs
    }
}
