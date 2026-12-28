import Foundation
import Testing
@testable import ShotMetricsCore

struct ScoreCardTests {
    @Test func startsWithTheBestResultAndTakesHitsFromIt() {
        var hits = StageHits(stage: MatchStage(number: 1, paper: 4, steel: 2, noShoots: 1))
        #expect(hits.card == ScoreCard(alpha: 8, steel: 2, steelLeft: 0))
        hits.set(2, of: .charlie)
        hits.set(1, of: .delta)
        hits.set(1, of: .miss)
        hits.set(1, of: .steelLeft)
        hits.set(1, of: .noShoot)
        hits.set(1, of: .procedural)
        #expect(hits.card == ScoreCard(alpha: 4, charlie: 2, delta: 1, steel: 1, misses: 2, noShoots: 1, procedurals: 1, steelLeft: 1))
    }

    @Test func thereAreNeverMoreHitsThanTheStageHas() {
        var hits = StageHits(stage: MatchStage(number: 1, paper: 1, steel: 1, noShoots: 0))
        hits.set(9, of: .charlie)
        #expect(hits[.charlie] == 2 && hits.limit(of: .delta) == 0)
        hits.set(5, of: .steelLeft)
        hits.set(-3, of: .miss)
        // At most two for each no-shoot, and there are none here.
        hits.set(1, of: .noShoot)
        #expect(StageHits(stage: MatchStage(number: 1, paper: 1, steel: 0, noShoots: 2)).limit(of: .noShoot) == 4)
        #expect(hits.card == ScoreCard(charlie: 2, misses: 1, steelLeft: 1))
    }

    @Test func aSavedCardCanBeChanged() {
        let stage = MatchStage(number: 1, paper: 4, steel: 2, noShoots: 1)
        let card = ScoreCard(alpha: 5, charlie: 1, delta: 1, steel: 1, misses: 2, noShoots: 1, procedurals: 2, steelLeft: 1)
        #expect(StageHits(stage: stage, card: card).card == card)
    }

    /// The number of targets was wrong and is corrected after the first shooter.
    @Test func aMissStaysAMissWhenTheStageGetsMoreSteel() {
        var hits = StageHits(stage: MatchStage(number: 1, paper: 4, steel: 2, noShoots: 0))
        hits.set(1, of: .miss)
        let corrected = MatchStage(number: 1, paper: 4, steel: 4, noShoots: 0)
        let again = StageHits(stage: corrected, card: hits.card)
        #expect(again[.miss] == 1 && again[.steelLeft] == 0 && again.card == ScoreCard(alpha: 7, steel: 4, misses: 1, steelLeft: 0))
    }

    @Test func aCardSavedBeforeStandingSteelWasCountedCanBeOpened() throws {
        let old = Data(#"{"alpha":7,"charlie":0,"delta":0,"steel":1,"misses":2,"noShoots":0,"procedurals":0}"#.utf8)
        let card = try JSONDecoder().decode(ScoreCard.self, from: old)
        let hits = StageHits(stage: MatchStage(number: 1, paper: 4, steel: 2, noShoots: 0), card: card)
        #expect(hits[.steelLeft] == 1 && hits[.miss] == 1)
        // More steel than there were misses was never left standing.
        #expect(StageHits(stage: MatchStage(number: 1, paper: 4, steel: 9, noShoots: 0), card: card)[.steelLeft] == 2)
    }

    @Test func aCardIsTheScoreOfTheRun() throws {
        var document = comparedDocument([1, 2, 4], scores: [.miss])
        document.scoreCard = ScoreCard(alpha: 7, charlie: 1, steel: 1, misses: 1, noShoots: 1, procedurals: 1)
        let score = document.score(in: .open)
        // 7 × 5 + 3 + 5 − 10 − 10 − 10, as Minor, in 4 seconds.
        #expect(score.totalPoints == 13 && score.hitFactor == 3.25 && score.isComplete && score.count(of: .miss) == 1)
        let result = RunResult(document, division: .open)
        #expect(result.isScoreComplete && result.points == 13 && result.hits[.alpha] == 7)
        #expect(try SessionDocument(data: document.encoded()) == document)
    }

    /// The timer was heard by nobody, but the time was read from it.
    @Test func aCardWithAnOfficialTimeNeedsNoShots() {
        var document = SessionDocument()
        document.scoreCard = ScoreCard(alpha: 2, procedurals: 0)
        #expect(RunResult(document, division: nil).hitFactor == nil)
        document.officialTime = DisplayTime(hundredths: 200)
        let result = RunResult(document, division: nil)
        #expect(result.isScoreComplete && result.hitFactor == 5 && result.total?.hundredths == 200)
    }
}

struct MatchPlanTests {
    private let kim = MatchShooter(name: "Kim"), robin = MatchShooter(name: "Robin", division: .open, isMajor: true)
    private var plan: MatchPlan {
        MatchPlan(shooters: [kim, robin], stages: [
            MatchStage(number: 1, paper: 4, steel: 2, noShoots: 0), MatchStage(number: 2, paper: 2, steel: 0, noShoots: 0)
        ])
    }

    private func run(_ shooter: MatchShooter, _ stage: Int, points: Int, time: Int, scored: Bool = true, at date: Double = 0) -> MatchRun {
        var result = RunResult(
            shots: 6, unscoredShots: scored ? 0 : 6, total: DisplayTime(hundredths: time), points: points,
            hitFactor: Double(points) / (Double(time) / 100)
        )
        result.hits = [.alpha: points / 5]
        return MatchRun(session: UUID(), shooter: shooter.id, stage: stage, date: Date(timeIntervalSince1970: date), result: result)
    }

    @Test func theNextShooterIsTheFirstWhoHasNotFired() {
        let runs = [run(kim, 1, points: 50, time: 1_000)]
        #expect(plan.next(on: 1, after: []) == kim && plan.next(on: 1, after: runs) == robin)
        #expect(plan.next(on: 1, after: runs + [run(robin, 1, points: 40, time: 1_000, scored: false)]) == nil)
        #expect(plan.next(on: 2, after: runs) == kim)
        #expect(!plan.isFinished(1, runs: runs))
        #expect(!plan.isFinished(1, runs: runs + [run(robin, 1, points: 40, time: 1_000, scored: false)]))
        #expect(plan.isFinished(1, runs: runs + [run(robin, 1, points: 40, time: 1_000)]))
    }

    /// The best hit factor gets all of the stage's points, and the others their share (rule 9.2.1.1).
    @Test func stagePointsFollowTheHitFactor() {
        let results = MatchResults(plan: plan, runs: [run(kim, 1, points: 50, time: 1_000), run(robin, 1, points: 40, time: 500)])
        let stage = results.stage(1)
        #expect(stage.map(\.shooter) == [robin, kim] && stage.map(\.rank) == [1, 2])
        #expect(stage[0].stagePoints == 50 && stage[1].stagePoints == 31.25)
        #expect(stage[1].percent == 62.5)
    }

    @Test func theMatchAddsUpTheStages() {
        let results = MatchResults(plan: plan, runs: [
            run(kim, 1, points: 50, time: 1_000), run(robin, 1, points: 40, time: 500),
            run(kim, 2, points: 20, time: 200), run(robin, 2, points: 10, time: 200)
        ])
        // 31.25 + 20 for Kim, and 50 + 10 for Robin.
        #expect(results.total.map(\.shooter) == [robin, kim] && results.total.map(\.points) == [60, 51.25])
        #expect(results.total[0].percent == 100 && results.total[0].time?.hundredths == 700)
    }

    @Test func equalResultsShareTheirRank() {
        let sam = MatchShooter(name: "Sam")
        let three = MatchPlan(shooters: [kim, robin, sam], stages: [MatchStage(number: 1, paper: 4, steel: 2, noShoots: 0)])
        let results = MatchResults(plan: three, runs: [
            run(kim, 1, points: 50, time: 1_000), run(robin, 1, points: 50, time: 1_000), run(sam, 1, points: 5, time: 1_000)
        ])
        #expect(results.stage(1).map(\.rank) == [1, 1, 3])
    }

    @Test func aMissingOrUnfinishedRunIsLastWithoutPoints() {
        let results = MatchResults(plan: plan, runs: [run(robin, 1, points: 60, time: 500, scored: false)])
        #expect(results.stage(1).allSatisfy { $0.rank == nil && $0.stagePoints == 0 })
        #expect(results.stage(1).map(\.shooter) == [kim, robin])
    }

    /// Rules 9.2.2 and 9.2.3 rank each division on its own.
    @Test func aDivisionHasItsOwnResults() {
        let runs = [run(kim, 1, points: 50, time: 1_000), run(robin, 1, points: 10, time: 1_000)]
        #expect(plan.divisions == [.open])
        let results = MatchResults(plan: plan.only(.open), runs: runs)
        #expect(results.stage(1).map(\.shooter) == [robin] && results.stage(1)[0].percent == 100)
    }

    /// Somebody who shoots again gets the new result.
    @Test func theLatestRunCounts() {
        let runs = [run(kim, 1, points: 10, time: 1_000, at: 20), run(kim, 1, points: 50, time: 1_000, at: 10)]
        #expect(plan.run(of: kim.id, on: 1, in: runs)?.result.points == 10)
    }

    @Test func aStageWithoutPointsDividesByNothing() {
        let results = MatchResults(plan: plan, runs: [run(kim, 1, points: 0, time: 1_000), run(robin, 1, points: 0, time: 500)])
        #expect(results.stage(1).allSatisfy { $0.stagePoints == 0 && $0.percent == 0 } && results.total.allSatisfy { $0.percent == 0 })
    }

    @Test func survivesSavingAndDamage() throws {
        #expect(try MatchPlan(data: plan.encoded()) == plan)
        let odd = MatchStage(number: 1, paper: -4, steel: Int.max, noShoots: 3)
        #expect(odd.paper == 0 && odd.steel == MatchStage.mostTargets)
        #expect(throws: SessionDocument.LoadingError.damaged) { try MatchPlan(data: Data()) }
    }

    @Test func theTableIsSafeForASpreadsheet() {
        let plan = MatchPlan(shooters: [MatchShooter(name: "=1+1")], stages: [MatchStage(number: 1, paper: 2, steel: 0, noShoots: 0)])
        let results = MatchResults(plan: plan, runs: [run(plan.shooters[0], 1, points: 20, time: 400)])
        let rows = results.csv(decimalSeparator: ".").split(separator: "\r\n")
        #expect(rows.count == 2)
        #expect(rows[1] == "1,1,\"'=1+1\",\"\",4.00,20,4,0,0,0,0,0,0,5.0000,20.0000,100.00")
    }
}
