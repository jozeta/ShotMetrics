import Foundation
import ShotMetricsCore
import SwiftData

typealias Session = SessionSchemaV4.Session

/// The database format. The second one added a name of the user's own, and what each run came to, so that the library can
/// show, sort and draw hundreds of runs without reading their documents. The third one added places, hits, matches and penalties,
/// and the fourth one videos that were removed to save space.
///
/// New fields with a standard value are added to an older library by the system. There is no copy of the earlier formats here,
/// because SwiftData then mixes up the two classes and crashes. A change that needs more than new fields needs a migration
/// plan, tested with a library in every earlier format (`Fixtures/Library`).
enum SessionSchemaV4: VersionedSchema {
    static let versionIdentifier = Schema.Version(4, 0, 0)
    static let models: [any PersistentModel.Type] = [Session.self, MatchRecord.self, ComparisonRecord.self]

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
        /// The town, from the position in the video. The user can change it.
        var place: String = ""
        /// Nothing more to look up: it is found, there is none, or the user has written one.
        var placeIsSettled: Bool = false
        /// The match it belongs to. A match is nothing but the runs that have the same one, so it is gone when the last of them is.
        var matchID: UUID?
        /// The same in every run of the match.
        var matchName: String = ""
        var stageNumber: Int?
        /// Whose result it is, in a match that was set up with shooters.
        var matchShooterID: UUID?
        /// Found on disk at launch after an interrupted recording or save.
        var wasRecovered: Bool
        /// The user removed the video to save space. The times are all that is left.
        var videoIsRemoved: Bool = false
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
        var fastestSplitTime: Int?
        var slowestSplitTime: Int?
        var alphaHits: Int = 0
        var charlieHits: Int = 0
        var deltaHits: Int = 0
        var steelHits: Int = 0
        var misses: Int = 0
        var noShoots: Int = 0
        var extraShots: Int = 0
        var procedurals: Int = 0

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
    static let currentResultVersion = 3

    var division: Division? {
        get { divisionName.flatMap(Division.init(rawValue:)) }
        set { divisionName = newValue?.rawValue }
    }

    var result: RunResult {
        get {
            func time(_ hundredths: Int?) -> DisplayTime? { hundredths.map { DisplayTime(hundredths: $0) } }
            var result = RunResult(
                shots: shotCount, unscoredShots: unscoredShots, firstShot: time(firstShotTime),
                averageSplit: time(averageSplitTime), total: time(totalTime), points: points, hitFactor: hitFactor
            )
            result.fastestSplit = time(fastestSplitTime)
            result.slowestSplit = time(slowestSplitTime)
            result.procedurals = procedurals
            for (kind, field) in Self.hitFields where self[keyPath: field] > 0 { result.hits[kind] = self[keyPath: field] }
            return result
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
            fastestSplitTime = newValue.fastestSplit?.hundredths
            slowestSplitTime = newValue.slowestSplit?.hundredths
            procedurals = newValue.procedurals
            for (kind, field) in Self.hitFields { self[keyPath: field] = newValue.hits[kind] ?? 0 }
        }
    }

    /// Where the count of each kind of hit is kept.
    private static var hitFields: [(ShotScore, ReferenceWritableKeyPath<Session, Int>)] {
        [
            (.alpha, \.alphaHits), (.charlie, \.charlieHits), (.delta, \.deltaHits), (.steel, \.steelHits), (.miss, \.misses),
            (.noShoot, \.noShoots), (.extra, \.extraShots)
        ]
    }

    var match: RunMatch? { matchID.map { RunMatch(id: $0, name: matchName) } }

    var record: RunRecord {
        RunRecord(
            id: id, date: createdAt, title: title, shooter: shooter, drill: drill, division: division, tags: tags,
            notes: notes, place: place, showsPlace: PlaceFinder.isAllowed,
            match: match, stage: stageNumber, result: result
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
    var place = ""
}

extension SessionDetails {
    @MainActor
    init(_ session: Session) {
        self.init(
            title: session.title, names: RunNames(session), division: session.division, tags: session.tags, notes: session.notes,
            place: session.place
        )
    }

    /// Takes over a town that was found after `opened` was read, unless the user has written something else.
    @MainActor
    func catchingUp(with session: Session, since opened: SessionDetails) -> SessionDetails {
        guard place == opened.place else { return self }
        var details = self
        details.place = session.place
        return details
    }
}
