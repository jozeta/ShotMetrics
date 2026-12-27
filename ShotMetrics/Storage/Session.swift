import Foundation
import ShotMetricsCore
import SwiftData

typealias Session = SessionSchemaV2.Session

/// The database format. The second one: it added a name of the user's own, and what each run came to, so that the library can
/// show, sort and draw hundreds of runs without reading their documents.
///
/// New fields with a standard value are added to an older library by the system. There is no copy of the first format here,
/// because SwiftData then mixes up the two classes and crashes. A change that needs more than new fields needs a migration
/// plan, tested with a library in every earlier format (`Fixtures/Library`).
enum SessionSchemaV2: VersionedSchema {
    static let versionIdentifier = Schema.Version(2, 0, 0)
    static let models: [any PersistentModel.Type] = [Session.self]

    /// One saved run. The fields here are the ones the library searches and sorts by; everything edited in the
    /// editor is in `documentData`.
    @Model
    final class Session {
        @Attribute(.unique) private(set) var id: UUID
        var createdAt: Date
        var title: String = ""
        var shooter: String
        var drill: String
        var divisionName: String?
        var tags: [String]
        var notes: String
        /// Found on disk at launch after an interrupted recording or save.
        var wasRecovered: Bool
        /// A `SessionDocument`. Read and written through `SessionStore`.
        var documentData: Data

        // The result of the document. Times are whole hundredths.
        /// How the result was worked out. 0 is never, as in a library from before results were saved.
        var resultVersion: Int = 0
        var shotCount: Int = 0
        var unscoredShots: Int = 0
        var firstShotTime: Int?
        var averageSplitTime: Int?
        var totalTime: Int?
        var points: Int = 0
        var hitFactor: Double?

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
    }
}

extension Session {
    /// Raise this when `RunResult` counts in another way. The next launch works all of them out again.
    static let currentResultVersion = 1

    var division: Division? {
        get { divisionName.flatMap(Division.init(rawValue:)) }
        set { divisionName = newValue?.rawValue }
    }

    var result: RunResult {
        get {
            func time(_ hundredths: Int?) -> DisplayTime? { hundredths.map { DisplayTime(hundredths: $0) } }
            return RunResult(
                shots: shotCount, unscoredShots: unscoredShots, firstShot: time(firstShotTime),
                averageSplit: time(averageSplitTime), total: time(totalTime), points: points, hitFactor: hitFactor
            )
        }
        set {
            resultVersion = Self.currentResultVersion
            shotCount = newValue.shots
            unscoredShots = newValue.unscoredShots
            firstShotTime = newValue.firstShot?.hundredths
            averageSplitTime = newValue.averageSplit?.hundredths
            totalTime = newValue.total?.hundredths
            points = newValue.points
            hitFactor = newValue.hitFactor
        }
    }

    var record: RunRecord {
        RunRecord(
            id: id, date: createdAt, title: title, shooter: shooter, drill: drill, division: division, tags: tags,
            notes: notes, result: result
        )
    }
}

/// What the user can write about a run in the library.
struct SessionDetails: Equatable {
    /// Longer than any note about a run. Keeps a pasted book out of the database.
    static let longestNotes = 5_000

    var title = ""
    var names = RunNames()
    var division: Division?
    var tags: [String] = []
    var notes = ""
}

extension SessionDetails {
    @MainActor
    init(_ session: Session) {
        self.init(
            title: session.title, names: RunNames(session), division: session.division, tags: session.tags, notes: session.notes
        )
    }
}
