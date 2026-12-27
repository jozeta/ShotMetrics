import Foundation
import Testing
@testable import ShotMetricsCore

private func record(
    _ day: Int = 1, title: String = "", shooter: String = "", drill: String = "", division: Division? = nil,
    tags: [String] = [], notes: String = "", result: RunResult = RunResult()
) -> RunRecord {
    RunRecord(
        id: UUID(), date: Date(timeIntervalSince1970: Double(day) * 86_400), title: title, shooter: shooter, drill: drill,
        division: division, tags: tags, notes: notes, result: result
    )
}

private func result(
    total: Int? = nil, first: Int? = nil, average: Int? = nil, points: Int = 0, unscored: Int = 0, shots: Int = 4
) -> RunResult {
    func time(_ hundredths: Int?) -> DisplayTime? { hundredths.map { DisplayTime(hundredths: $0) } }
    return RunResult(
        shots: shots, unscoredShots: unscored, firstShot: time(first), averageSplit: time(average), total: time(total),
        points: points, hitFactor: total.map { Double(points) * 100 / Double($0) }
    )
}

struct RunResultTests {
    @Test func comesFromTheDocument() {
        var document = SessionDocument()
        let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        document.audio = audio
        document.markers.setBeep(at: audio.position(atAssetSeconds: 1))
        for seconds in [0.5, 2.5, 2.75, 3.6] { document.markers.addShot(at: audio.position(atAssetSeconds: seconds)) }
        var found = RunResult(document, division: nil)
        #expect((found.shots, found.unscoredShots, found.isScoreComplete) == (3, 3, false))
        #expect(found.firstShot?.hundredths == 150 && found.total?.hundredths == 260 && found.averageSplit?.hundredths == 55)
        #expect(found.fastestSplit?.hundredths == 25 && found.slowestSplit?.hundredths == 85 && found.hits.isEmpty)

        for shot in document.markers.shots { document.markers.setScore(.alpha, for: shot.id) }
        document.officialTime = DisplayTime(hundredths: 300)
        found = RunResult(document, division: nil)
        #expect(found.isScoreComplete && found.hits == [.alpha: 3])
        #expect(found.points == 15 && found.hitFactor == 5 && found.total?.hundredths == 300)
    }

    /// Scored by hand with the time of the official's timer.
    @Test func anOfficialTimeIsEnoughWithoutABeep() {
        var document = SessionDocument()
        let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        document.audio = audio
        for shot in 1...6 {
            document.markers.setScore(.alpha, for: document.markers.addShot(at: audio.position(atAssetSeconds: Double(shot))))
        }
        #expect(RunResult(document, division: nil).total == nil && RunResult(document, division: nil).shots == 6)
        document.officialTime = DisplayTime(hundredths: 500)
        let found = RunResult(document, division: nil)
        #expect(found.isScoreComplete && found.points == 30 && found.hitFactor == 6 && found.total?.hundredths == 500)
        #expect(found.firstShot == nil && found.averageSplit == nil)
    }

    @Test func aRunWithoutABeepHasNoTimes() {
        let found = RunResult(SessionDocument(), division: nil)
        #expect(found == RunResult() && !found.isScoreComplete && found.total == nil)
    }
}

struct LibraryQueryTests {
    private let records = [
        record(
            1, title: "Tisdag", shooter: "Åsa", drill: "El Presidente", division: .open, tags: ["Match"],
            result: result(total: 612, points: 50)
        ),
        record(2, shooter: "Kim", drill: "Bill drill", division: .standard, notes: "ny rem", result: result(total: 250, points: 30)),
        record(3, shooter: "kim ", drill: "el presidente", tags: ["match", "Regn"], result: result(total: 580, points: 40, unscored: 1)),
        record(4)
    ]

    private func found(_ query: LibraryQuery) -> [Int] {
        query.apply(to: records).map { found in records.firstIndex(of: found)! + 1 }
    }

    @Test(arguments: [
        ("", [4, 3, 2, 1]), ("  ", [4, 3, 2, 1]), ("asa", [1]), ("PRESIDENTE", [3, 1]), ("kim el", [3]), ("standard", [2]),
        ("rem", [2]), ("regn", [3]), ("tis", [1]), ("nothing", [])
    ])
    func searchesEverythingTheUserWrote(text: String, expected: [Int]) {
        #expect(found(LibraryQuery(text: text)) == expected)
    }

    @Test func filtersIgnoreCaseAndSpaces() {
        #expect(found(LibraryQuery(filter: RunFilter(shooter: "Kim"))) == [3, 2])
        #expect(found(LibraryQuery(filter: RunFilter(drill: "El Presidente", tag: "MATCH"))) == [3, 1])
        #expect(found(LibraryQuery(filter: RunFilter(division: .open))) == [1])
        #expect(found(LibraryQuery(filter: RunFilter(since: Date(timeIntervalSince1970: 3 * 86_400)))) == [4, 3])
        #expect(RunFilter().isEmpty && !RunFilter(tag: "a").isEmpty)
    }

    @Test func sorts() {
        #expect(found(LibraryQuery(sort: .oldest)) == [1, 2, 3, 4])
        // Those without a value come last, whatever is sorted by.
        #expect(found(LibraryQuery(sort: .shortestTime)) == [2, 3, 1, 4])
        // An unfinished score isn't a result.
        #expect(found(LibraryQuery(sort: .highestHitFactor)) == [2, 1, 4, 3])
        #expect(found(LibraryQuery(sort: .name)) == [2, 3, 1, 4])
    }

    @Test func offersWhatThereIsToChooseFrom() {
        let choices = RunChoices(records)
        // Once each, written as the last time.
        #expect(choices.shooters == ["Åsa", "kim"].sorted { $0.localizedStandardCompare($1) == .orderedAscending })
        #expect(choices.drills == ["Bill drill", "el presidente"] && choices.divisions == [.open, .standard])
        #expect(choices.tags == ["match", "Regn"])
    }

    @Test func manySessionsAreQuick() {
        let many = (0..<5_000).map { record($0, shooter: "Shooter \($0 % 7)", drill: "Drill \($0 % 13)", tags: ["a", "b"], notes: "Notes") }
        let time = processorTime { _ = LibraryQuery(text: "shooter 3 drill", sort: .name).apply(to: many) }
        #expect(time < .seconds(1))
    }
}

struct TagTests {
    @Test func areCleanedUp() {
        #expect(RunTags.clean([" Match ", "#regn", "", "match", "two  words"]) == ["Match", "regn", "two words"])
        #expect(RunTags.read("match, #regn;  inne ,") == ["match", "regn", "inne"])
        #expect(RunTags.clean([String(repeating: "a", count: 500)])[0].count == RunTags.longest)
        #expect(RunTags.clean((0..<100).map { "\($0)" }).count == RunTags.most)
    }
}

struct AddingTagsTests {
    @Test func whatDoesNotFitIsRefusedAndNotDropped() {
        let full = (1...RunTags.most).map { "\($0)" }
        #expect(RunTags.adding("#new, old", to: ["Old"]) == ["Old", "new"])
        #expect(RunTags.adding("  ", to: ["Old"]) == ["Old"])
        #expect(RunTags.adding("one more", to: full) == nil && RunTags.adding("3", to: full) == full)
        #expect(RunTags.adding(String(repeating: "a", count: RunTags.longest + 1), to: []) == nil)
    }
}

struct TrendTests {
    private let records = [
        record(3, drill: "Bill drill", result: result(total: 250, first: 120, average: 26, points: 30)),
        record(1, drill: "bill drill", result: result(total: 300, first: 150, average: 30, points: 28)),
        record(2, drill: "Bill drill", result: result(total: 280, first: 140, average: 28, points: 20, unscored: 2)),
        record(4, drill: "El Presidente", result: result(total: 600, first: 180, average: 40, points: 50)),
        record(5, drill: "Bill drill", result: result(shots: 0))
    ]

    @Test(arguments: [TrendMetric.total, .points, .hitFactor])
    func whatDependsOnTheStageNeedsOne(metric: TrendMetric) {
        #expect(Trend(metric, of: records, filter: RunFilter()) == nil)
        #expect(Trend(metric, of: records, filter: RunFilter(drill: "Bill drill")) != nil)
    }

    @Test func pointsAreInOrder() throws {
        let trend = try #require(Trend(.total, of: records, filter: RunFilter(drill: "Bill drill")))
        #expect(trend.points.map(\.value) == [3, 2.8, 2.5] && trend.points.map(\.id) == [1, 2, 0].map { records[$0].id })
        // No times at all isn't an unfinished score.
        #expect(trend.withoutValue == 1 && trend.incompleteScores == 0)
        #expect(try #require(Trend(.firstShot, of: records, filter: RunFilter())).points.count == 4)
    }

    @Test(arguments: [TrendMetric.points, .hitFactor])
    func unfinishedScoresAreLeftOutAndCounted(metric: TrendMetric) throws {
        let trend = try #require(Trend(metric, of: records, filter: RunFilter(drill: "Bill drill")))
        #expect(trend.points.count == 2 && trend.incompleteScores == 1 && trend.withoutValue == 1)
    }
}

struct SessionFileTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "SessionFileTests-\(UUID())")

    @Test func aCopyHasAVideoOfItsOwn() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SessionFolders(root: root), first = UUID(), second = UUID()
        try Data(count: 100_000).write(to: folders.createFolder(for: first).appending(path: "original.mp4"))
        #expect(try folders.size(of: first) >= 100_000 && folders.size(of: second) == 0)
        try folders.copyVideo(from: first, to: second)
        #expect(try folders.originalVideo(for: second)?.lastPathComponent == "original.mp4")
        #expect(try folders.sessionsOnDisk() == [first, second])
        #expect(throws: (any Error).self) { try folders.copyVideo(from: UUID(), to: UUID()) }
        #expect(throws: (any Error).self) { try folders.copyVideo(from: first, to: second) }
    }

    /// A copy that a crash cut off is no recording.
    @Test func halfCopiesAreRemoved() throws {
        defer { try? FileManager.default.removeItem(at: root) }
        let folders = SessionFolders(root: root), half = root.appending(path: "Copies/\(UUID())")
        try FileManager.default.createDirectory(at: half, withIntermediateDirectories: true)
        #expect(try folders.sessionsOnDisk().isEmpty)
        try folders.removeUnfinishedCopies()
        #expect(!FileManager.default.fileExists(atPath: half.path))
        try folders.removeUnfinishedCopies()
    }
}
