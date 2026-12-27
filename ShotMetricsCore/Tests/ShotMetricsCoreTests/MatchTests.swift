import Foundation
import Testing
@testable import ShotMetricsCore

struct MatchTests {
    private let cup = RunMatch(id: UUID(), name: "Spring Cup")

    private func run(_ day: Int, _ match: RunMatch? = nil, stage: Int? = nil, drill: String = "") -> RunRecord {
        RunRecord(
            id: UUID(), date: Date(timeIntervalSince1970: Double(day) * 86_400), title: "", shooter: "", drill: drill, division: nil,
            tags: [], notes: "", match: match, stage: stage, result: RunResult(SessionDocument(), division: nil)
        )
    }

    /// The place in the list is that of the first of its runs, and inside it the stages are in order.
    @Test func aMatchIsOneEntryWithItsStagesInOrder() {
        let second = run(5, cup, stage: 2), first = run(4, cup, stage: 1), unnumbered = run(3, cup), alone = run(4), old = run(1)
        let entries = LibraryEntry.entries(of: LibraryQuery().apply(to: [old, unnumbered, first, second, alone]))
        #expect(entries.count == 3)
        #expect(entries[0] == .match(cup, [first, second, unnumbered]))
        #expect(entries[1] == .run(alone) && entries[2] == .run(old))
    }

    @Test func matchesWithTheSameNameAreKeptApart() {
        let other = RunMatch(id: UUID(), name: cup.name)
        #expect(LibraryEntry.entries(of: [run(2, cup), run(1, other)]).count == 2)
    }

    @Test func theSameStageTwiceIsInTheOrderItWasFilmed() {
        let again = run(3, cup, stage: 1), before = run(2, cup, stage: 1)
        #expect(LibraryEntry.entries(of: [again, before]) == [.match(cup, [before, again])])
    }

    @Test func findsAMatchAndAStageByTheirNames() {
        let runs = [run(1, cup, stage: 3), run(2, cup, stage: 4), run(3)]
        #expect(LibraryQuery(text: "spring").apply(to: runs).count == 2)
        #expect(LibraryQuery(text: "cup stage 3").apply(to: runs) == [runs[0]])
    }

    @Test func suggestsTheNextStage() {
        #expect(RunMatch.nextStage(after: []) == 1)
        #expect(RunMatch.nextStage(after: [1, nil, 4]) == 5)
        #expect(RunMatch.nextStage(after: [RunMatch.stages.upperBound]) == nil)
    }

    @Test func aDamagedStageIsNoStage() {
        #expect(run(1, cup, stage: 0).stage == nil && run(1, cup, stage: Int.max).stage == nil && run(1, stage: 2).stage == nil)
    }
}
