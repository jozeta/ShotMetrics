import Foundation
import ShotMetricsCore
import SwiftData

typealias Session = SessionSchemaV1.Session

/// The database format of the first release. A later format gets its own schema and a migration step, so that
/// nobody's library is lost in an update.
enum SessionSchemaV1: VersionedSchema {
    static let versionIdentifier = Schema.Version(1, 0, 0)
    static let models: [any PersistentModel.Type] = [Session.self]

    /// One saved run. The fields here are the ones the library searches and sorts by; everything edited in the
    /// editor is in `documentData`.
    @Model
    final class Session {
        @Attribute(.unique) private(set) var id: UUID
        var createdAt: Date
        var shooter: String
        var drill: String
        var divisionName: String?
        var tags: [String]
        var notes: String
        /// Found on disk at launch after an interrupted recording or save.
        var wasRecovered: Bool
        /// A `SessionDocument`. Read and written through `SessionStore`.
        var documentData: Data

        init(id: UUID, createdAt: Date, wasRecovered: Bool, documentData: Data) {
            self.id = id
            self.createdAt = createdAt
            self.wasRecovered = wasRecovered
            self.documentData = documentData
            shooter = ""
            drill = ""
            tags = []
            notes = ""
        }

        var division: Division? {
            get { divisionName.flatMap(Division.init(rawValue:)) }
            set { divisionName = newValue?.rawValue }
        }
    }
}

enum SessionMigrationPlan: SchemaMigrationPlan {
    static let schemas: [any VersionedSchema.Type] = [SessionSchemaV1.self]
    static let stages: [MigrationStage] = []
}
