import Testing
@testable import ShotMetricsCore

struct ScoreSummaryTests {
    private func summary(
        _ scores: [ShotScore?], _ level: PowerLevel = .minor, penalties: Penalties = Penalties(), time: Int? = nil
    ) -> ScoreSummary {
        ScoreSummary(
            scores: scores, powerLevel: level, penalties: penalties, time: time.map(DisplayTime.init(hundredths:))
        )
    }

    @Test(arguments: [
        (ShotScore.alpha, 5, 5), (.charlie, 4, 3), (.delta, 2, 1), (.steel, 5, 5),
        (.miss, -10, -10), (.noShoot, -10, -10), (.extra, 0, 0), (.retry, 0, 0)
    ])
    func valuesForMajorAndMinor(score: ShotScore, major: Int, minor: Int) {
        #expect(score.points(at: .major) == major)
        #expect(score.points(at: .minor) == minor)
    }

    @Test func addsUpARun() {
        let result = summary([.alpha, .charlie, .delta, .steel], .major)
        #expect(result.pointsBeforePenalties == 16)
        #expect(result.totalPoints == 16)
        #expect(result.isComplete)
    }

    @Test func aShotThatWasTakenAgainScoresNothingEither() {
        let result = summary([.retry, .steel, .alpha])
        #expect(result.totalPoints == 10 && result.isComplete)
    }

    @Test func extraShotsScoreNothingAndDoNotMakeTheScoreIncomplete() {
        let result = summary([.alpha, .extra, .alpha])
        #expect(result.totalPoints == 10)
        #expect(result.isComplete)
    }

    @Test func subtractsEveryKindOfPenalty() {
        let penalties = Penalties(procedurals: 1, additionalMisses: 2, additionalNoShoots: 1)
        let result = summary([.alpha, .alpha, .alpha, .alpha, .alpha, .alpha, .alpha, .miss, .noShoot] +
            Array(repeating: .steel, count: 8), penalties: penalties)
        #expect(result.pointsBeforePenalties == 75)
        #expect(result.penaltyPoints == 60)
        #expect(result.totalPoints == 15)
    }

    @Test func neverGoesBelowZero() {
        let result = summary([.delta, .miss], time: 200)
        #expect(result.totalPoints == 0)
        #expect(result.hitFactor == 0)
    }

    @Test func negativePenaltyCountsAreTreatedAsNone() {
        #expect(summary([.alpha], penalties: Penalties(procedurals: -3)).totalPoints == 5)
    }

    @Test func reportsAnIncompleteScore() {
        let result = summary([.alpha, nil, nil], time: 200)
        #expect(!result.isComplete)
        #expect(result.unscoredShots == 2)
        #expect(result.totalPoints == 5)
    }

    @Test func aRunWithoutShotsIsNotComplete() {
        #expect(!summary([]).isComplete)
    }

    @Test func dividesPointsByTimeForTheHitFactor() throws {
        let hitFactor = try #require(summary([.alpha, .alpha, .charlie], time: 250).hitFactor)
        #expect(abs(hitFactor - 5.2) < 1e-12)
    }

    @Test func hasNoHitFactorWithoutAPositiveTime() {
        #expect(summary([.alpha]).hitFactor == nil)
        #expect(summary([.alpha], time: 0).hitFactor == nil)
        #expect(summary([.alpha], time: -5).hitFactor == nil)
    }

    @Test func countsEachKindOfHit() {
        let result = summary([.alpha, .alpha, .charlie, .miss, nil], penalties: Penalties(additionalMisses: 1))
        #expect(result.count(of: .alpha) == 2)
        #expect(result.count(of: .miss) == 2)
        #expect(result.count(of: .delta) == 0)
    }

    @Test func absurdPenaltyCountsFromADamagedFileDoNotCrash() {
        #expect(summary([.alpha], penalties: Penalties(procedurals: .max, additionalMisses: .max)).totalPoints == 0)
    }
}
