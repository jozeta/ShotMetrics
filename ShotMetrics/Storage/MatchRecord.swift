import Foundation
import ShotMetricsCore
import SwiftData

typealias MatchRecord = SessionSchemaV4.MatchRecord

extension SessionSchemaV4 {
    /// A match that was set up with shooters and targets. Its runs are the sessions with the same `matchID`.
    @Model
    final class MatchRecord {
        @Attribute(.unique) private(set) var id: UUID
        var createdAt: Date
        var name: String
        /// A `MatchPlan`. Read and written through `SessionStore`.
        var planData: Data

        init(id: UUID, createdAt: Date, name: String, planData: Data) {
            self.id = id
            self.createdAt = createdAt
            self.name = name
            self.planData = planData
        }
    }
}

extension Session {
    /// The run as a result in its match. `nil` when it isn't one.
    var matchRun: MatchRun? {
        guard let matchShooterID, let stageNumber else { return nil }
        return MatchRun(session: id, shooter: matchShooterID, stage: stageNumber, date: createdAt, result: result)
    }
}
