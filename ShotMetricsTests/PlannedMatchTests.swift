import Foundation
import ShotMetricsCore
import Testing
@testable import ShotMetrics

@MainActor
struct PlannedMatchTests {
    private let store: SessionStore
    private var kim = MatchShooter(name: "Kim", division: .open, isMajor: true)
    private let robin = MatchShooter(name: "Robin")
    private var plan: MatchPlan { MatchPlan(shooters: [kim, robin], stages: [MatchStage(number: 1, paper: 2, steel: 1, noShoots: 0)]) }

    init() throws {
        let folders = SessionFolders(root: .temporaryDirectory.appending(path: "PlannedMatchTests-\(UUID())"))
        store = try SessionStore(container: SessionStore.makeContainer(inMemory: true), folders: folders)
    }

    private var time: DisplayTime { DisplayTime(hundredths: 500) }

    @Test func aRunBecomesTheResultOfItsShooter() throws {
        let match = try store.savePlan(plan, name: " Spring Cup ")
        #expect(match.name == "Spring Cup")
        #expect(try store.plan(of: match) == plan && store.runs(in: match.id).isEmpty)
        let session = try store.createSession()
        try store.assign(session, to: kim, stage: 1, in: match)
        #expect(session.record.listName == "Stage 1: Kim" && session.drill == "Spring Cup, Stage 1" && session.division == .open)
        #expect(try plan.next(on: 1, after: store.runs(in: match.id)) == robin)

        // Major: 3 × 5 + 4 + 5 points for the steel, less a procedural.
        try store.score(session, card: ScoreCard(alpha: 3, charlie: 1, steel: 1, procedurals: 1), officialTime: time)
        let run = try #require(try store.runs(in: match.id).first)
        #expect(run.isScored && run.result.points == 14 && run.result.procedurals == 1 && run.result.total == time)
    }

    @Test func shootingAgainReplacesTheResultAndKeepsTheVideo() throws {
        let match = try store.savePlan(plan, name: "Cup")
        let sessions = try (0..<2).map { _ in try store.createSession() }
        for session in sessions { try store.assign(session, to: kim, stage: 1, in: match) }
        #expect(try store.runs(in: match.id).map(\.session) == [sessions[1].id])
        #expect(sessions[0].matchID == match.id && sessions[0].stageNumber == 1)
    }

    @Test mutating func aChangedShooterChangesInTheRunsToo() throws {
        let match = try store.savePlan(plan, name: "Cup")
        let session = try store.createSession()
        try store.assign(session, to: kim, stage: 1, in: match)
        try store.score(session, card: ScoreCard(alpha: 3, charlie: 1), officialTime: time)
        #expect(session.points == 19)
        kim.name = "Kim B"
        kim.isMajor = false
        try store.savePlan(plan, name: "Autumn Cup", of: match)
        #expect(session.shooter == "Kim B" && session.title == "Kim B" && session.points == 18)
        #expect(session.matchName == "Autumn Cup" && session.drill == "Autumn Cup, Stage 1")
        // What the user has written stays.
        session.title = "My best"
        kim.name = "Kim C"
        try store.savePlan(plan, name: "Autumn Cup", of: match)
        #expect(session.title == "My best" && session.shooter == "Kim C")
    }

    /// The hits were counted on other targets.
    @Test func aScoreDoesNotFollowARunToAnotherPlace() throws {
        let match = try store.savePlan(plan, name: "Cup"), session = try store.createSession()
        try store.assign(session, to: kim, stage: 1, in: match)
        try store.score(session, card: ScoreCard(alpha: 4), officialTime: time)
        // The same place again changes nothing.
        try store.assign(session, to: kim, stage: 1, in: match)
        #expect(try store.document(of: session).scoreCard == ScoreCard(alpha: 4))
        try store.assign(session, to: robin, stage: 1, in: match)
        let document = try store.document(of: session)
        #expect(document.scoreCard == nil && document.officialTime == time)
        #expect(try store.runs(in: match.id).first?.isScored == false)
    }

    /// Only what the match wrote may be replaced.
    @Test func whatTheUserWroteStaysWhenAVideoIsChosenForAMatch() throws {
        let match = try store.savePlan(plan, name: "Cup"), session = try store.createSession()
        var document = SessionDocument()
        document.power = .measured(bulletWeightInGrains: 180, velocity: .feetPerSecond(1_000))
        try store.save(document, to: session)
        (session.title, session.shooter, session.drill) = ("New holster", "Alex", "El Presidente")
        try store.assign(session, to: kim, stage: 1, in: match)
        #expect(session.title == "New holster" && session.drill == "El Presidente" && session.shooter == "Kim")
        #expect(try store.document(of: session).power == document.power)
        // Another level than the load has must win, or the match is scored wrong.
        try store.assign(session, to: MatchShooter(name: "Sam", division: .open), stage: 1, in: match)
        #expect(try store.document(of: session).power == .level(.minor))
    }

    @Test func aRunThatMovesInAMatchChangesItsNames() throws {
        let match = try store.savePlan(plan, name: "Cup"), session = try store.createSession()
        try store.assign(session, to: kim, stage: 1, in: match)
        try store.assign(session, to: robin, stage: 2, in: match)
        #expect(session.title == "Robin" && session.shooter == "Robin" && session.drill == "Cup, Stage 2")
    }

    /// The editor can be opened from the score. In a match it is the plan that says what everybody shoots.
    @Test func theMatchDecidesThePowerOfAScore() throws {
        let match = try store.savePlan(plan, name: "Cup"), session = try store.createSession()
        try store.assign(session, to: kim, stage: 1, in: match)
        var document = try store.document(of: session)
        document.power = .level(.minor)
        try store.save(document, division: .production, names: RunNames(shooter: "Kim"), to: session)
        try store.score(session, card: ScoreCard(charlie: 4), officialTime: time)
        #expect(session.points == 16 && session.division == .open)
    }

    @Test func aKnownShooterKeepsDivisionAndPower() throws {
        let session = try store.createSession()
        var document = SessionDocument()
        document.power = .level(.major)
        try store.save(document, division: .open, names: RunNames(shooter: "Kim"), to: session)
        let known = store.shooter(named: "kim", from: [session]), new = store.shooter(named: "Sam", from: [session])
        #expect(known.name == "kim" && known.division == .open && known.isMajor)
        #expect(new.division == nil && !new.isMajor)
        // Major isn't possible there.
        session.division = .production
        #expect(!store.shooter(named: "Kim", from: [session]).isMajor)
    }

    @Test func ungroupingTakesThePlanAwayAndKeepsTheRuns() throws {
        let match = try store.savePlan(plan, name: "Cup"), id = match.id
        let session = try store.createSession()
        try store.assign(session, to: kim, stage: 1, in: match)
        try store.ungroup(id)
        #expect(try store.record(of: id) == nil && store.sessions() == [session] && session.matchShooterID == nil)
    }

    @Test func aPlanThatCannotBeReadIsNotReplaced() throws {
        let match = try store.savePlan(plan, name: "Cup")
        match.planData = Data("x".utf8)
        #expect(throws: SessionDocument.LoadingError.damaged) { try store.savePlan(plan, name: "Cup", of: match) }
        #expect(match.planData == Data("x".utf8))
        #expect(throws: SessionStore.EmptyMatchName.self) { try store.savePlan(plan, name: " ") }
    }

    /// A copy isn't a second result.
    @Test func aCopyDoesNotCount() throws {
        let match = try store.savePlan(plan, name: "Cup")
        let video = URL.temporaryDirectory.appending(path: "\(UUID()).mov")
        try Data("video".utf8).write(to: video)
        let session = try store.addVideo(video, filmedAt: nil)
        try store.assign(session, to: kim, stage: 1, in: match)
        let copy = try store.duplicate(session)
        #expect(copy.matchID == match.id && copy.matchShooterID == nil)
        #expect(try store.runs(in: match.id).map(\.session) == [session.id])
    }

    /// Hits that were counted in a match stay until the user chooses the scores of the shots.
    @Test func aScoreCardIsKeptUntilItIsRemoved() {
        var document = SessionDocument()
        document.scoreCard = ScoreCard(alpha: 4)
        var details = RunDetails(document: document, division: nil)
        details.apply(to: &document)
        #expect(document.scoreCard == ScoreCard(alpha: 4))
        details.scoreCard = nil
        details.apply(to: &document)
        #expect(document.scoreCard == nil)
    }
}
