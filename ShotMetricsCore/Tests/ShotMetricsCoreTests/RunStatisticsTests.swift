import Foundation
import Testing
@testable import ShotMetricsCore

private let calendar: Calendar = {
    var calendar = Calendar(identifier: .iso8601)
    calendar.timeZone = TimeZone(identifier: "UTC")!
    return calendar
}()

/// Monday 5 January 2026 at 12:00, and days after it.
private func day(_ number: Int) -> Date { Date(timeIntervalSince1970: 1_767_614_400 + Double(number) * 86_400) }

private func run(
    _ number: Int, drill: String = "Bill drill", first: Int? = nil, splits: [Int] = [], total: Int? = nil,
    shots: Int = 6, unscored: Int = 0, hitFactor: Double? = nil, hits: [ShotScore: Int] = [:]
) -> RunRecord {
    func time(_ hundredths: Int?) -> DisplayTime? { hundredths.map { DisplayTime(hundredths: $0) } }
    var result = RunResult(
        shots: shots, unscoredShots: unscored, firstShot: time(first), averageSplit: time(splits.dropFirst().first), total: time(total),
        points: 0, hitFactor: hitFactor
    )
    result.fastestSplit = time(splits.first)
    result.slowestSplit = time(splits.last)
    result.hits = hits
    return RunRecord(
        id: UUID(), date: day(number), title: "", shooter: "", drill: drill, division: nil, tags: [], notes: "", result: result
    )
}

private func statistics(_ records: [RunRecord], drill: String? = nil, now: Int = 0) -> RunStatistics {
    RunStatistics(records, filter: RunFilter(drill: drill), calendar: calendar, now: day(now))
}

struct RunStatisticsTests {
    @Test func countsRunsShotsAndDays() {
        let found = statistics([run(0, total: 250), run(0, total: 350, shots: 4), run(2, shots: 0)])
        // Without shots there is nothing to count.
        #expect((found.runs, found.shots, found.days) == (2, 10, 1))
        #expect(found.time.hundredths == 600 && found.mostShotsInADay == .init(date: calendar.startOfDay(for: day(0)), shots: 10))
        #expect(statistics([]).runs == 0 && statistics([]).mostShotsInADay == nil && statistics([]).periods.isEmpty)
    }

    @Test func bestAverageAndWorst() throws {
        let records = [
            run(0, first: 150, splits: [20, 25, 40]), run(1, first: 120, splits: [18, 30, 35], shots: 2), run(2, first: 181), run(3)
        ]
        let found = statistics(records), first = try #require(found.firstShot), split = try #require(found.split)
        #expect((first.best.value, first.average, first.worst.value) == (120, 150, 181))
        #expect(first.best.run == records[1].id && first.worst.run == records[2].id)
        // Every split counts as much as any other: five of 0.25 and one of 0.30.
        #expect((split.best.value, split.average, split.worst.value) == (18, 26, 40))
    }

    /// Another stage has other targets, so a total time or a hit factor says nothing across them.
    @Test func totalsNeedADrill() throws {
        let records = [
            run(0, total: 300, hitFactor: 10), run(1, total: 250, hitFactor: 12), run(2, total: 200, unscored: 2, hitFactor: 5),
            run(3, drill: "El Presidente", total: 900, hitFactor: 6)
        ]
        #expect(statistics(records).total == nil && statistics(records).hitFactor == nil)
        let found = statistics(records, drill: "bill drill")
        #expect(found.total?.best.value == 200 && found.total?.worst.value == 300 && found.total?.average == 250)
        // Not fully scored, so it is no result. More is better.
        #expect(found.hitFactor?.best.value == 12 && found.hitFactor?.worst.value == 10 && found.hitFactor?.average == 11)
    }

    @Test func hits() {
        let found = statistics([run(0, hits: [.alpha: 5, .charlie: 1]), run(1, hits: [.alpha: 3, .miss: 1, .extra: 2])])
        #expect(found.hits.map(\.score) == [.alpha, .charlie, .delta, .steel, .miss, .noShoot])
        #expect(found.hits.map(\.count) == [8, 1, 0, 0, 1, 0])
        #expect(found.alphaShare == 80 && statistics([run(0)]).alphaShare == nil)
    }

    @Test func shotsPerWeekIncludeWeeksWithoutAny() {
        let found = statistics([run(0, shots: 6), run(3, shots: 4), run(16, shots: 5)], now: 22)
        #expect(found.unit == .week && found.periods.map(\.shots) == [10, 0, 5, 0] && found.periods.map(\.runs) == [2, 0, 1, 0])
        #expect(found.periods[0].start == calendar.startOfDay(for: day(0)))
    }

    @Test func aLongTimeIsShownInMonths() {
        let found = statistics([run(-900), run(-100, shots: 7), run(0)], now: 0)
        #expect(found.unit == .month && found.periods.count == 12 && found.periods.last?.shots == 6)
        #expect(found.periods.map(\.shots).reduce(0, +) == 13)
    }

    @Test func firstShotsAreGroupedEvenly() {
        let found = statistics([run(0, first: 101), run(1, first: 109), run(2, first: 110), run(3, first: 139)])
        #expect(found.firstShots.map(\.from) == [100, 110, 120, 130] && found.firstShots.map(\.runs) == [2, 1, 0, 1])
        #expect(found.firstShots.allSatisfy { $0.end - $0.from == 10 })
        // One far away doesn't make a hundred narrow bars.
        #expect(statistics([run(0, first: 100), run(1, first: 5_900)]).firstShots.count <= 12)
        #expect(statistics([run(0, first: 1), run(1, first: 100_000_000)]).firstShots.count <= 12)
    }

    @Test func weeksInARow() {
        let found = statistics([run(0), run(8), run(14), run(35), run(42)], now: 43)
        #expect(found.longestStreak == 3 && found.currentStreak == 2)
        // This week isn't over yet, so it doesn't end the streak.
        #expect(statistics([run(0), run(7)], now: 15).currentStreak == 2 && statistics([run(0)], now: 15).currentStreak == 0)
    }

    @Test func favourites() {
        let found = statistics([run(0), run(7, drill: "bill drill "), run(1, drill: "El Presidente"), run(2, drill: "")])
        #expect(found.drills.map(\.name) == ["bill drill", "El Presidente"] && found.drills.map(\.runs) == [2, 1])
        #expect(found.favouriteWeekday == 2)
    }

    /// The latest ten against those before.
    @Test func progress() {
        let before = (0..<10).map { run($0, first: 160, splits: [20, 30, 40]) }
        let latest = (10..<20).map { run($0, first: 145, splits: [20, 32, 40]) }
        #expect(statistics(before + latest).firstShotChange == -15 && statistics(latest + before).splitChange == 2)
        #expect(statistics(latest).firstShotChange == nil)
    }

    @Test func fiveThousandRunsAreQuick() {
        let many = (0..<5_000).map { run($0 % 700, first: 100 + $0 % 90, splits: [15, 22, 40], hits: [.alpha: 6]) }
        #expect(processorTime { _ = statistics(many) } < .seconds(1))
    }
}

struct PlaceTests {
    @Test func thePlaceCanBeLeftOutOfTheName() {
        func name(_ drill: String, _ shows: Bool) -> String? {
            RunRecord(
                id: UUID(), date: .now, title: "", shooter: "", drill: drill, division: nil, tags: [], notes: "", place: "Uppsala",
                showsPlace: shows, result: RunResult(SessionDocument(), division: nil)
            ).name
        }
        #expect(name("Bill drill", true) == "Bill drill, Uppsala" && name("Bill drill", false) == "Bill drill" && name("", false) == nil)
    }

    @Test(arguments: [
        ("+59.8586+017.6389+012.345/", 59.8586, 17.6389), ("-33.86+151.21/", -33.86, 151.21), ("+00.0000-000.5000/", 0, -0.5),
        ("+27.5916+086.5640+8850CRSWGS_84/", 27.5916, 86.564)
    ])
    func readsThePositionOfAVideo(text: String, latitude: Double, longitude: Double) {
        #expect(GeoPosition(iso6709: text) == GeoPosition(latitude: latitude, longitude: longitude))
    }

    @Test(arguments: [
        "", "/", "Uppsala", "+59.0/", "+nan+nan/", "+91.0+010.0/", "+59.0+181.0/", "+1e1+1e1/",
        "+5930.5+01730.5/", "+00.0000+000.0000/"
    ])
    func refusesWhatIsNotAPosition(text: String) {
        #expect(GeoPosition(iso6709: text) == nil)
    }

    /// The name of a town needs no more than that, so no more is sent.
    @Test func isRoundedToAboutAKilometre() {
        #expect(GeoPosition(latitude: 59.85861, longitude: -17.63894)?.rounded == GeoPosition(latitude: 59.86, longitude: -17.64))
    }

    @Test(arguments: [
        ("", "", "", nil), ("", "", "Uppsala", "Uppsala"), ("", "Bill drill", "Uppsala", "Bill drill, Uppsala"),
        ("Club match", "Bill drill", "Uppsala", "Club match, Uppsala"), ("Match in uppsala", "", "Uppsala", "Match in uppsala"),
        ("Club match", "", " ", "Club match")
    ])
    func isAPartOfTheName(title: String, drill: String, place: String, expected: String?) {
        let record = RunRecord(
            id: UUID(), date: .now, title: title, shooter: "", drill: drill, division: nil, tags: [], notes: "", place: place,
            result: RunResult()
        )
        #expect(record.name == expected)
        #expect(place.count < 2 || LibraryQuery(text: "uppsala").apply(to: [record]).count == 1)
    }
}
