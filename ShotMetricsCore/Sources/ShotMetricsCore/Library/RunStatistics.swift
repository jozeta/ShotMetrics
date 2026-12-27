import Foundation

/// One value, and the run it is from.
public struct RunValue<Value: Sendable & Comparable>: Sendable {
    public let value: Value
    /// Of the session.
    public let run: UUID
}

/// The best, the average and the worst of one number.
public struct Spread<Value: Sendable & Comparable>: Sendable {
    public let best: RunValue<Value>
    public let average: Value
    public let worst: RunValue<Value>
}

/// What many runs come to together. Times are whole hundredths.
public struct RunStatistics: Sendable {
    public struct Period: Hashable, Sendable {
        public let start: Date
        public let runs: Int
        public let shots: Int
    }

    public struct Day: Hashable, Sendable {
        public let date: Date
        public let shots: Int
    }

    public struct Hits: Hashable, Sendable {
        public let score: ShotScore
        public let count: Int
    }

    /// The runs with a first shot from one time up to another.
    public struct TimeGroup: Hashable, Sendable {
        public let from: Int
        public let end: Int
        public let runs: Int
    }

    public struct Drill: Hashable, Sendable {
        public let name: String
        public let runs: Int
    }

    public enum Unit: Sendable { case week, month }

    public let runs: Int
    public let shots: Int
    /// With at least one shot.
    public let days: Int
    /// All runs after each other.
    public let time: DisplayTime
    public let firstShot: Spread<Int>?
    /// The fastest and slowest single split, and the average of all of them.
    public let split: Spread<Int>?
    /// Only for one stage or drill, as others have other targets and distances.
    public let total: Spread<Int>?
    public let hitFactor: Spread<Double>?
    /// In the order they are read out. Without extra shots, which are neither good nor bad.
    public let hits: [Hits]
    /// How many of the shots at paper were in the A zone, in per cent.
    public let alphaShare: Int?
    public let unit: Unit
    /// The latest twelve at most, also those without shots.
    public let periods: [Period]
    public let firstShots: [TimeGroup]
    /// The most trained first.
    public let drills: [Drill]
    public let mostShotsInADay: Day?
    /// Weeks in a row with at least one run.
    public let longestStreak: Int
    public let currentStreak: Int
    /// 1 is Sunday, as in `Calendar`.
    public let favouriteWeekday: Int?
    /// How much the latest ten runs differ from those before. Negative is faster. `nil` when there are too few.
    public let firstShotChange: Int?
    public let splitChange: Int?

    public init(_ records: [RunRecord], filter: RunFilter, calendar: Calendar = .current, now: Date = .now) {
        let found = records.filter { $0.result.shots > 0 && filter.includes($0) }.sorted { $0.date < $1.date }
        runs = found.count
        shots = found.reduce(0) { $0 + $1.result.shots }
        time = DisplayTime(hundredths: found.reduce(0) { $0 + ($1.result.total?.hundredths ?? 0) })

        firstShot = Self.spread(of: found) { $0.firstShot?.hundredths }
        split = Self.splits(of: found)
        let isOneDrill = filter.drill != nil
        total = isOneDrill ? Self.spread(of: found) { $0.total?.hundredths } : nil
        hitFactor = isOneDrill ? Self.hitFactors(of: found) : nil

        func count(_ score: ShotScore) -> Int { found.reduce(0) { $0 + ($1.result.hits[score] ?? 0) } }
        hits = [.alpha, .charlie, .delta, .steel, .miss, .noShoot].map { Hits(score: $0, count: count($0)) }
        let paper = hits.filter { [.alpha, .charlie, .delta, .miss].contains($0.score) }.reduce(0) { $0 + $1.count }
        alphaShare = paper == 0 ? nil : Self.rounded(hits[0].count * 100, over: paper)

        let days = Dictionary(grouping: found) { calendar.startOfDay(for: $0.date) }.mapValues { $0.reduce(0) { $0 + $1.result.shots } }
        self.days = days.count
        // The latest of equals.
        mostShotsInADay = days.max { ($0.value, $0.key) < ($1.value, $1.key) }.map { Day(date: $0.key, shots: $0.value) }
        (unit, periods) = Self.periods(of: found, calendar, now)
        (longestStreak, currentStreak) = Self.streaks(of: found, calendar, now)
        let weekdays = Dictionary(grouping: days.keys) { calendar.component(.weekday, from: $0) }
        favouriteWeekday = weekdays.max { ($0.value.count, $1.key) < ($1.value.count, $0.key) }?.key

        firstShots = Self.groups(found.compactMap { $0.result.firstShot?.hundredths })
        drills = Self.drills(of: found)
        firstShotChange = Self.change(found.compactMap { $0.result.firstShot?.hundredths })
        splitChange = Self.change(found.compactMap { $0.result.averageSplit?.hundredths })
    }
}

extension RunStatistics {
    /// Halves upwards. For numbers that are not negative.
    private static func rounded(_ sum: Int, over count: Int) -> Int { (sum * 2 + count) / (count * 2) }

    /// For times, where less is better.
    private static func spread(of records: [RunRecord], _ value: (RunResult) -> Int?) -> Spread<Int>? {
        let all = records.compactMap { record in value(record.result).map { RunValue<Int>(value: $0, run: record.id) } }
        guard let best = all.min(by: { $0.value < $1.value }), let worst = all.max(by: { $0.value < $1.value }) else { return nil }
        return Spread(best: best, average: rounded(all.reduce(0) { $0 + $1.value }, over: all.count), worst: worst)
    }

    private static func splits(of records: [RunRecord]) -> Spread<Int>? {
        guard let fastest = spread(of: records, { $0.fastestSplit?.hundredths }),
              let slowest = spread(of: records, { $0.slowestSplit?.hundredths }) else { return nil }
        // A run with many shots has many splits.
        let sums = records.compactMap { record in
            record.result.averageSplit.map { (sum: $0.hundredths * (record.result.shots - 1), count: record.result.shots - 1) }
        }
        let count = sums.reduce(0) { $0 + $1.count }
        guard count > 0 else { return nil }
        return Spread(best: fastest.best, average: rounded(sums.reduce(0) { $0 + $1.sum }, over: count), worst: slowest.worst)
    }

    /// More is better, and an unfinished score isn't a result.
    private static func hitFactors(of records: [RunRecord]) -> Spread<Double>? {
        let all = records.compactMap { record in
            record.result.isScoreComplete ? record.result.hitFactor.map { RunValue<Double>(value: $0, run: record.id) } : nil
        }
        guard let best = all.max(by: { $0.value < $1.value }), let worst = all.min(by: { $0.value < $1.value }) else { return nil }
        return Spread(best: best, average: all.reduce(0) { $0 + $1.value } / Double(all.count), worst: worst)
    }

    private static func periods(of records: [RunRecord], _ calendar: Calendar, _ now: Date) -> (Unit, [Period]) {
        guard let first = records.first?.date, let last = records.last?.date else { return (.week, []) }
        let end = max(now, last), most = 12
        func start(_ date: Date, _ part: Calendar.Component) -> Date { calendar.dateInterval(of: part, for: date)?.start ?? date }
        let weeks = calendar.dateComponents([.weekOfYear], from: start(first, .weekOfYear), to: start(end, .weekOfYear)).weekOfYear ?? 0
        let unit = weeks < most ? Unit.week : .month, part: Calendar.Component = unit == .week ? .weekOfYear : .month

        let grouped = Dictionary(grouping: records) { start($0.date, part) }
        var starts: [Date] = [], next = start(end, part)
        while starts.count < most, next >= start(first, part) {
            starts.append(next)
            guard let earlier = calendar.date(byAdding: part, value: -1, to: next) else { break }
            next = start(earlier, part)
        }
        return (unit, starts.reversed().map { start in
            let runs = grouped[start] ?? []
            return Period(start: start, runs: runs.count, shots: runs.reduce(0) { $0 + $1.result.shots })
        })
    }

    private static func streaks(of records: [RunRecord], _ calendar: Calendar, _ now: Date) -> (longest: Int, current: Int) {
        func week(_ date: Date) -> Date { calendar.dateInterval(of: .weekOfYear, for: date)?.start ?? date }
        func next(_ date: Date) -> Date? { calendar.date(byAdding: .weekOfYear, value: 1, to: date).map(week) }
        var longest = 0, streak = 0, latest: Date?
        for start in Set(records.map { week($0.date) }).sorted() {
            streak = latest.flatMap(next) == start ? streak + 1 : 1
            longest = max(longest, streak)
            latest = start
        }
        guard let latest else { return (0, 0) }
        // This week may still get its first run.
        let isGoingOn = latest >= week(now) || next(latest) == week(now)
        return (longest, isGoingOn ? streak : 0)
    }

    /// In even steps, wide enough for the bars to be few.
    private static func groups(_ times: [Int]) -> [TimeGroup] {
        guard let shortest = times.min(), let longest = times.max() else { return [] }
        var step = 10
        // 0.10, 0.20, 0.50, 1.00 s and so on.
        var factors = [2, 5, 10].makeIterator(), base = 10
        while longest / step - shortest / step >= 12 {
            if let factor = factors.next() {
                step = base * factor
            } else {
                base *= 10
                factors = [2, 5, 10].makeIterator()
            }
        }
        let counts = Dictionary(grouping: times) { $0 / step }.mapValues(\.count)
        return (shortest / step...longest / step).map { TimeGroup(from: $0 * step, end: ($0 + 1) * step, runs: counts[$0] ?? 0) }
    }

    private static func drills(of records: [RunRecord]) -> [Drill] {
        // Written as the last time.
        var names: [String: String] = [:], counts: [String: Int] = [:]
        for record in records {
            let name = record.drill.trimmingCharacters(in: .whitespaces)
            guard !name.isEmpty else { continue }
            let key = name.folding(options: .caseInsensitive, locale: nil)
            names[key] = name
            counts[key, default: 0] += 1
        }
        return counts.map { Drill(name: names[$0.key] ?? $0.key, runs: $0.value) }.sorted {
            $0.runs == $1.runs ? $0.name.localizedStandardCompare($1.name) == .orderedAscending : $0.runs > $1.runs
        }
    }

    /// - Parameter times: the oldest first.
    private static func change(_ times: [Int]) -> Int? {
        let latest = times.suffix(10), before = times.dropLast(10)
        // One lucky run before isn't something to compare with.
        guard before.count >= 5 else { return nil }
        return rounded(latest.reduce(0, +), over: latest.count) - rounded(before.reduce(0, +), over: before.count)
    }
}
