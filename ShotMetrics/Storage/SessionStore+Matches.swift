import Foundation
import ShotMetricsCore
import SwiftData

/// Groups the runs of a competition. The videos and the documents aren't touched.
extension SessionStore {
    struct EmptyMatchName: Error {}

    /// Makes a match, or changes one: its name, which runs are in it, and their stages.
    ///
    /// - Parameter stages: every run in the match, with its number. A run that isn't here is taken out of the match.
    func saveMatch(_ id: UUID, name: String, stages: [UUID: Int?]) throws {
        let name = RunNames(shooter: name).trimmed.shooter
        guard !name.isEmpty else { throw EmptyMatchName() }
        for session in try sessions() {
            if let stage = stages[session.id] {
                moveDrill(of: session, to: stage, in: name)
                session.matchID = id
                session.matchName = name
                session.stageNumber = stage
            } else if session.matchID == id {
                leaveMatch(session)
            }
        }
        try saveOrRollBack()
    }

    /// As the stage after the last one.
    func add(_ session: Session, to match: RunMatch) throws {
        let used = try sessions().filter { $0.matchID == match.id && $0.id != session.id }.map(\.stageNumber)
        let stage = RunMatch.nextStage(after: used)
        moveDrill(of: session, to: stage, in: match.name)
        session.matchID = match.id
        session.matchName = match.name
        session.stageNumber = stage
        try saveOrRollBack()
    }

    func setStage(_ stage: Int?, of session: Session) throws {
        moveDrill(of: session, to: stage, in: session.matchName)
        session.stageNumber = stage
        try saveOrRollBack()
    }

    func removeFromMatch(_ session: Session) throws {
        leaveMatch(session)
        try saveOrRollBack()
    }

    /// The runs stay in the library.
    func ungroup(_ match: UUID) throws {
        for session in try sessions() where session.matchID == match { leaveMatch(session) }
        if let record = try record(of: match) { context.delete(record) }
        try saveOrRollBack()
    }

    /// The match and the stage are the drill of a run in a match with shooters. What the user has written instead stays.
    private func moveDrill(of session: Session, to stage: Int?, in match: String) {
        // Without a stage it is only the match.
        func written(_ stage: Int?, _ match: String) -> String { stage.map { Self.stageName($0, in: match) } ?? match }
        guard !session.drill.isEmpty, session.drill == written(session.stageNumber, session.matchName) else { return }
        session.drill = written(stage, match)
    }

    private func leaveMatch(_ session: Session) {
        moveDrill(of: session, to: nil, in: "")
        session.matchID = nil
        session.matchName = ""
        session.stageNumber = nil
        session.matchShooterID = nil
    }
}

// MARK: - Matches with shooters

extension SessionStore {
    func record(of match: UUID) throws -> MatchRecord? {
        try context.fetch(FetchDescriptor<MatchRecord>(predicate: #Predicate { $0.id == match })).first
    }

    /// The first number that is free. No date, because the name ends up in the overlay and the file name of the videos.
    var standardMatchName: String {
        let records = (try? context.fetch(FetchDescriptor<MatchRecord>()).map(\.name)) ?? []
        let used = Set(records + ((try? sessions().map(\.matchName)) ?? []))
        let free = (1...(used.count + 1)).lazy.map { String(localized: "Match \($0)") }.first { !used.contains($0) }
        return free ?? String(localized: "Match \(used.count + 1)")
    }

    func plan(of match: MatchRecord) throws -> MatchPlan { try MatchPlan(data: match.planData) }

    /// The runs that count as results.
    func runs(in match: UUID) throws -> [MatchRun] { try sessions().filter { $0.matchID == match }.compactMap(\.matchRun) }

    /// Makes a match or changes it. What was changed about a shooter also changes in the runs that are filmed already.
    @discardableResult
    func savePlan(_ plan: MatchPlan, name: String, of match: MatchRecord? = nil) throws -> MatchRecord {
        let name = RunNames(shooter: name).trimmed.shooter
        guard !name.isEmpty else { throw EmptyMatchName() }
        let data = try plan.encoded()
        // Read first. A plan that can't be read must not be replaced.
        let old = try match.map { try (name: $0.name, plan: self.plan(of: $0)) }
        let saved = match ?? MatchRecord(id: UUID(), createdAt: .now, name: name, planData: data)
        do {
            if let old {
                for session in try sessions() where session.matchID == saved.id {
                    try update(session, from: old, to: (name, plan))
                }
            } else {
                context.insert(saved)
            }
            saved.name = name
            saved.planData = data
        } catch {
            context.rollback()
            throw error
        }
        try saveOrRollBack()
        return saved
    }

    private func update(_ session: Session, from old: (name: String, plan: MatchPlan), to new: (name: String, plan: MatchPlan)) throws {
        // Only what the match wrote, and not what the user has changed since.
        moveDrill(of: session, to: session.stageNumber, in: new.name)
        session.matchName = new.name
        guard let id = session.matchShooterID,
              let before = old.plan.shooters.first(where: { $0.id == id }),
              let after = new.plan.shooters.first(where: { $0.id == id }) else { return }
        guard before != after else { return }
        if session.title == before.name { session.title = after.name }
        if session.shooter == before.name { session.shooter = after.name }
        if before.division != after.division || before.isMajor != after.isMajor { try setPower(of: session, as: after) }
    }

    /// Makes a run the result of a shooter on a stage. An earlier one stays in the match, but doesn't count.
    func assign(_ session: Session, to shooter: MatchShooter, stage: Int, in match: MatchRecord) throws {
        do {
            for other in try sessions() where other.matchID == match.id && other.stageNumber == stage
                && other.matchShooterID == shooter.id && other.id != session.id {
                other.matchShooterID = nil
            }
            // Hits that were counted on other targets say nothing here. A run that was replaced has no shooter, only the name.
            let isSamePlace = session.matchID == match.id && session.stageNumber == stage
                && (session.matchShooterID == shooter.id || session.matchShooterID == nil && session.shooter == shooter.name)
            // Only what a match has written is replaced, and not what the user has.
            moveDrill(of: session, to: stage, in: match.name)
            if session.title.isEmpty || session.title == session.shooter { session.title = shooter.name }
            if session.drill.isEmpty { session.drill = Self.stageName(stage, in: match.name) }
            session.matchID = match.id
            session.matchName = match.name
            session.stageNumber = stage
            session.matchShooterID = shooter.id
            session.shooter = shooter.name
            try setPower(of: session, as: shooter, keepsHits: isSamePlace)
        } catch {
            context.rollback()
            throw error
        }
        try saveOrRollBack()
    }

    /// Somebody who has shot before gets the division and the power of the last time.
    /// - Parameter sessions: the newest first.
    func shooter(named name: String, from sessions: [Session]) -> MatchShooter {
        let last = sessions.first { $0.shooter.lowercased() == name.lowercased() && $0.division != nil }
        let level = last.flatMap { try? document(of: $0) }?.level(in: last?.division)
        return MatchShooter(name: name, division: last?.division, isMajor: level == .major)
    }

    /// The hits on the targets, and the time when it isn't the last shot that was heard.
    func score(_ session: Session, card: ScoreCard, officialTime: DisplayTime?) throws {
        var document = try document(of: session)
        document.scoreCard = card
        document.officialTime = officialTime
        // The power can have been changed in the editor. In a match, everybody shoots what the plan says.
        if let match = session.matchID, let id = session.matchShooterID, let record = try record(of: match),
           let shooter = try plan(of: record).shooters.first(where: { $0.id == id }) {
            document.usePower(of: shooter)
            session.division = shooter.division
        }
        try save(document, to: session)
    }

    private func setPower(of session: Session, as shooter: MatchShooter, keepsHits: Bool = true) throws {
        var document = try document(of: session)
        if !keepsHits { document.scoreCard = nil }
        document.usePower(of: shooter)
        session.documentData = try document.encoded()
        session.division = shooter.division
        session.result = RunResult(document, division: shooter.division)
    }

    private static func stageName(_ stage: Int, in match: String) -> String {
        let stage = String(localized: "Stage \(stage)")
        return "\(match.prefix(RunNames.longest - stage.count - 2)), \(stage)"
    }
}

extension SessionDocument {
    fileprivate func level(in division: Division?) -> PowerLevel { power.level(in: division, cylinderCapacity: cylinderCapacity) }

    /// Keeps a load that was measured, if it gives the same level.
    mutating func usePower(of shooter: MatchShooter) {
        let wanted: PowerLevel = shooter.isMajor ? .major : .minor
        // Where the division has no Major, both are scored as Minor.
        let scored = PowerSelection.level(wanted).level(in: shooter.division, cylinderCapacity: cylinderCapacity)
        if power.powerFactor == nil || level(in: shooter.division) != scored { power = .level(wanted) }
    }
}
