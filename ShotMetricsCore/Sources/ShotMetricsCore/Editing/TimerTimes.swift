import Foundation

/// The times of a run as a shot timer shows them, read from what the user typed or pasted.
///
/// One time per line, or several on a line. Timers often write more than the time, such as "Shot 3: 2.41 0.39".
public struct TimerTimes: Hashable, Sendable {
    /// Lines are counted from 1, as the user sees them.
    public enum Problem: Error, Hashable, Sendable {
        case empty, tooLong, tooMany
        case unreadable(line: Int, text: String)
        case outOfRange(line: Int, time: DisplayTime)
        case notRising(line: Int, time: DisplayTime)
    }

    /// Far more than any stage has.
    public static let mostTimes = 200
    public static let longestTime = DisplayTime(hundredths: 60_000)
    private static let mostBytes = 20_000

    /// Rising, and never empty.
    public let times: [DisplayTime]

    public init(text: String) throws(Problem) {
        // The text can be anything that was copied, also a whole book.
        guard text.utf8.count <= Self.mostBytes else { throw .tooLong }
        let lines = text.split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .enumerated().map { (number: $0.offset + 1, words: Self.words($0.element)) }.filter { !$0.words.isEmpty }
        let reader = Reader(isAlone: lines.count == 1, numbersShots: Self.numbersShots(lines.map(\.words)))
        var times: [DisplayTime] = []
        for line in lines {
            for time in try reader.times(in: line.words, line: line.number) {
                guard time.hundredths > 0, time <= Self.longestTime else { throw .outOfRange(line: line.number, time: time) }
                if let last = times.last, time <= last { throw .notRising(line: line.number, time: time) }
                times.append(time)
                guard times.count <= Self.mostTimes else { throw .tooMany }
            }
        }
        guard !times.isEmpty else { throw .empty }
        self.times = times
    }

    // MARK: Reading a line

    private static func words(_ line: Substring) -> [Substring] {
        line.split { $0.isWhitespace || $0 == ";" }
    }

    /// Whether the number in "8:10.35" is the shot's and not minutes. It is the same in the whole text.
    private static func numbersShots(_ lines: [[Substring]]) -> Bool {
        var numbers: [(number: Int, seconds: DisplayTime)] = []
        for words in lines {
            for (index, word) in words.enumerated() {
                guard let parts = Reader.parts(of: word), let number = parts.label.flatMap({ Int($0) }) else { continue }
                // Minutes are followed by two digits, and come after no such word.
                if !parts.hasTwoDigits || (index > 0 && words[index - 1].lowercased().hasPrefix("shot")) { return true }
                numbers.append((number, parts.seconds))
            }
        }
        // They count up one by one, and the seconds don't start over as they do after a minute.
        guard numbers.count > 1, numbers[0].number > 0 else { return false }
        return zip(numbers, numbers.dropFirst()).allSatisfy { $1.number == $0.number + 1 && $1.seconds > $0.seconds }
    }

    private static func short(_ word: Substring) -> String {
        word.count > 20 ? word.prefix(20) + "…" : String(word)
    }

    private struct Parts {
        /// What is before the colon.
        let label: Substring?
        let seconds: DisplayTime
        let hasTwoDigits: Bool
    }

    private struct Reader {
        let isAlone: Bool
        let numbersShots: Bool

        func times(in words: [Substring], line: Int) throws(Problem) -> [DisplayTime] {
            var found: [DisplayTime] = []
            for word in words {
                if let time = time(word) {
                    found.append(time)
                } else if word.contains(/[0-9][.,][0-9]/) {
                    // Meant as a time, so skipping it would lose a shot.
                    throw .unreadable(line: line, text: TimerTimes.short(word))
                }
            }
            if isAlone, isShotWithSplit(words, found) { return [found[0]] }
            // Numbers without decimals are mostly the shots' own. Where they can be times, the user has to say which.
            let number = words.first { $0.contains(/[0-9]/) && time($0) == nil }
            let isOnlyNumbers = !words.contains { $0.contains(where: \.isLetter) }
            if let number, found.isEmpty || (isAlone && isOnlyNumbers) {
                throw .unreadable(line: line, text: TimerTimes.short(number))
            }
            guard !isAlone, zip(found, found.dropFirst()).contains(where: { $0 >= $1 }) else { return found }
            // After the time comes its split, which is never longer.
            return [found[0]]
        }

        /// "Shot 1: 1.52 1.52". Without the number of the shot, two times are only that when they are the same.
        private func isShotWithSplit(_ words: [Substring], _ found: [DisplayTime]) -> Bool {
            guard found.count == 2, found[0] >= found[1], words.count > 1, let split = Self.parts(of: words[words.count - 1]),
                  split.label == nil, let first = Self.parts(of: words[words.count - 2]) else { return false }
            let isNumbered = first.label != nil || words.dropLast(2).contains { $0.contains(/[0-9]/) }
            return isNumbered || found[0] == found[1]
        }

        private func time(_ word: Substring) -> DisplayTime? {
            guard let parts = Self.parts(of: word) else { return nil }
            guard !numbersShots, parts.hasTwoDigits, let minutes = parts.label.flatMap({ Int($0) }) else { return parts.seconds }
            guard (0..<1_000).contains(minutes), parts.seconds.hundredths < 6_000 else { return nil }
            return DisplayTime(hundredths: minutes * 6_000 + parts.seconds.hundredths)
        }

        /// "2.41", "2,4", "+0.39", "2.41s", "1:02.41" with minutes, or "3:2.41" with the number of the shot.
        static func parts(of word: Substring) -> Parts? {
            guard let parts = word.wholeMatch(of: /(?:\+|([^.,]*):)?([0-9]+)[.,]([0-9]{1,2})(?:s|sec)?[,:]?/)?.output,
                  let time = DisplayTime(text: "\(parts.2).\(parts.3)") else { return nil }
            return Parts(label: parts.1, seconds: time, hasTwoDigits: parts.2.count == 2)
        }
    }
}
