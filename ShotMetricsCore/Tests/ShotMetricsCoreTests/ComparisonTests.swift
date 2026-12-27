import Foundation
import Testing
@testable import ShotMetricsCore

/// A beep at 1 s, and shots at these times after it.
func comparedDocument(_ times: [Double], beepAt: Double = 1, scores: [ShotScore?] = [], hasBeep: Bool = true) -> SessionDocument {
    let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
    var document = SessionDocument()
    document.audio = audio
    if hasBeep { document.markers.setBeep(at: audio.position(atAssetSeconds: beepAt)) }
    for (index, time) in times.enumerated() {
        let shot = document.markers.addShot(at: audio.position(atAssetSeconds: beepAt + time))
        if index < scores.count { document.markers.setScore(scores[index], for: shot) }
    }
    return document
}

func comparedRun(_ document: SessionDocument, label: String = "") -> OverlayRun {
    OverlayRun(document: document, names: .init(label: label), division: .production, decimalSeparator: ".")
}

struct ShotPairingTests {
    private func pairing(_ first: [Double], _ second: [Double], gaps: ShotGaps = ShotGaps()) -> ShotPairing {
        ShotPairing(first: comparedRun(comparedDocument(first)), second: comparedRun(comparedDocument(second, beepAt: 4)), gaps: gaps)
    }

    private func lead(_ side: RunSide?, _ hundredths: Int) -> Lead { Lead(side: side, by: DisplayTime(hundredths: hundredths)) }

    @Test func pairsByNumberAndTellsWhoLeads() {
        let rows = pairing([1.5, 1.75, 2.0], [1.4, 1.75, 2.1]).rows
        #expect(rows.map(\.lead) == [lead(.second, 10), lead(nil, 0), lead(.first, 10)])
        // What each shot added to the lead.
        #expect(rows.map(\.difference) == [lead(.second, 10), lead(.first, 10), lead(.first, 10)])
    }

    @Test func theDifferencesAddUpToTheLead() {
        let rows = pairing([1.004, 1.249, 1.496, 2.333], [1.011, 1.2, 1.555, 2.1]).rows
        func signed(_ lead: Lead?) -> Int { (lead?.time.hundredths ?? 0) * (lead?.side == .second ? -1 : 1) }
        #expect(rows.map { signed($0.difference) }.reduce(0, +) == signed(rows.last?.lead))
    }

    @Test(arguments: [([1.0, 1.5, 2.0], [1.1]), ([1.1], [1.0, 1.5, 2.0])])
    func extraShotsAreNeverGivenADifference(first: [Double], second: [Double]) {
        let rows = pairing(first, second).rows
        #expect(rows.count == 3 && rows[0].lead != nil)
        #expect(rows.dropFirst().allSatisfy { $0.lead == nil && $0.difference == nil && ($0.first == nil) != ($0.second == nil) })
    }

    @Test func aRunWithoutShotsOrBeepHasNothingToCompare() {
        #expect(pairing([1, 2], []).rows.allSatisfy { $0.lead == nil })
        #expect(pairing([], []).rows.isEmpty)
        let silent = comparedRun(comparedDocument([1, 2], hasBeep: false))
        let rows = ShotPairing(first: comparedRun(comparedDocument([1, 2])), second: silent, gaps: ShotGaps()).rows
        #expect(rows.allSatisfy { $0.lead == nil })
    }

    /// The second run has a make-up shot that the first one doesn't.
    @Test func aGapRealignsTheRest() throws {
        let first = comparedDocument([1.0, 1.5, 2.5]), second = comparedDocument([1.0, 1.5, 1.7, 2.6])
        var gaps = ShotGaps()
        let third = first.markers.shots[2].id
        gaps.insert(before: third, in: .first)
        let rows = ShotPairing(first: comparedRun(first), second: comparedRun(second), gaps: gaps).rows
        #expect(rows.map { $0.first?.number } == [1, 2, nil, 3] && rows.map { $0.second?.number } == [1, 2, 3, 4])
        #expect(rows[2].lead == nil && rows[2].difference == nil)
        // Counted from the last pair, and not from the shot that has no partner.
        #expect(rows[3].lead == lead(.first, 10) && rows[3].difference == lead(.first, 10))
        gaps.remove(before: third, in: .first)
        #expect(gaps == ShotGaps())
        gaps.remove(before: third, in: .first)
        #expect(gaps == ShotGaps())
    }

    @Test func gapsOnBothSidesLeaveNoEmptyRow() {
        let first = comparedDocument([1, 2]), second = comparedDocument([1, 2])
        var gaps = ShotGaps()
        gaps.insert(before: first.markers.shots[1].id, in: .first)
        gaps.insert(before: second.markers.shots[1].id, in: .second)
        let rows = ShotPairing(first: comparedRun(first), second: comparedRun(second), gaps: gaps).rows
        #expect(rows.count == 2 && rows[1].lead == lead(nil, 0))
    }

    @Test func aDamagedNumberOfGapsIsHarmless() throws {
        let document = comparedDocument([1, 2])
        let id = document.markers.shots[0].id
        for count in [-5, Int.max] {
            let gaps = try JSONDecoder().decode(ShotGaps.self, from: Data(#"{"first":["\#(id)",\#(count)],"second":[]}"#.utf8))
            #expect(ShotPairing(first: comparedRun(document), second: comparedRun(document), gaps: gaps).rows.count <= 200)
        }
    }

    @Test func theSummaryPutsTheRunsNextToEachOther() {
        let first = comparedRun(comparedDocument([1.0, 1.2, 1.7], scores: [.alpha, .alpha, .alpha]))
        let second = comparedRun(comparedDocument([1.1, 1.4, 1.6], scores: [.alpha, .alpha]))
        let lines = Dictionary(uniqueKeysWithValues: ComparisonSummary(first: first, second: second).lines.map { ($0.metric, $0) })
        #expect(lines[.total]?.first == .time(DisplayTime(hundredths: 170)) && lines[.total]?.better == .second)
        #expect(lines[.firstShot]?.better == .first)
        #expect(lines[.averageSplit]?.first == .time(DisplayTime(hundredths: 35)) && lines[.averageSplit]?.better == .second)
        #expect(lines[.fastestSplit]?.better == nil)
        #expect(lines[.slowestSplit]?.second == .time(DisplayTime(hundredths: 30)))
        // An unfinished score isn't a result.
        #expect(lines[.points]?.first == .points(15) && lines[.points]?.second == nil && lines[.points]?.better == nil)
        #expect(lines[.hitFactor]?.better == nil)
    }

    @Test func theTableIsSafeAndSaysWhoLeads() {
        let runs = (first: comparedRun(comparedDocument([1.0, 1.5]), label: "=A1"), second: comparedRun(comparedDocument([1.2])))
        let rows = ComparisonTable.csv(first: runs.first, second: runs.second, gaps: ShotGaps()).split(separator: "\r\n")
        #expect(rows.count == 3)
        #expect(rows[0].contains("\"'=A1"))
        #expect(rows[1] == "1,1,1.00,1.00,\"\",1,1.20,1.20,\"\",0.20,\"A\",0.20,\"A\"")
        #expect(rows[2] == "2,2,1.50,0.50,\"\",,,,\"\",,\"\",,\"\"")
    }
}

struct ComparisonTimelineTests {
    @Test func theBeepsComeAtTheSameTime() {
        let timeline = ComparisonTimeline(clips: .init(first: 0...6, second: 2...12), sync: .init(first: 1, second: 5), offset: 0)
        #expect(timeline.outputTime(of: .first, atSource: 1) == 3 && timeline.outputTime(of: .second, atSource: 5) == 3)
        #expect(timeline.duration == 10)
        #expect(timeline.start(of: .first) == 2 && timeline.start(of: .second) == 0)
    }

    @Test func theLastAndTheFirstPictureAreHeld() {
        let timeline = ComparisonTimeline(clips: .init(first: 0...6, second: 2...12), sync: .init(first: 1, second: 5), offset: 0)
        #expect(timeline.pictureTime(of: .first, atOutput: 9.5) == 6 && timeline.pictureTime(of: .first, atOutput: 0.5) == 0)
        #expect(timeline.pictureTime(of: .second, atOutput: 9.5) == 11.5)
    }

    @Test func anOffsetMovesTheSecondRunLater() {
        let timeline = ComparisonTimeline(clips: .init(first: 0...6, second: 0...6), sync: .init(first: 1, second: 1), offset: 0.25)
        #expect(timeline.outputTime(of: .second, atSource: 1) - timeline.outputTime(of: .first, atSource: 1) == 0.25)
        #expect(timeline.duration == 6.25)
        let broken = ComparisonTimeline(clips: .init(first: 0...6, second: 0...6), sync: .init(first: 1, second: 1), offset: .nan)
        #expect(broken.duration == 6)
    }
}
