import Foundation
import ShotMetricsCore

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
        session.matchID = match.id
        session.matchName = match.name
        session.stageNumber = RunMatch.nextStage(after: used)
        try saveOrRollBack()
    }

    func setStage(_ stage: Int?, of session: Session) throws {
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
        try saveOrRollBack()
    }

    private func leaveMatch(_ session: Session) {
        session.matchID = nil
        session.matchName = ""
        session.stageNumber = nil
    }
}
