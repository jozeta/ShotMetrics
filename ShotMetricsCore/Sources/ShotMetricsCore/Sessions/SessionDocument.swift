import Foundation

/// Everything the user can edit about a run, saved as one versioned piece of data.
///
/// The video itself is never changed. This document is what turns it into a result.
public struct SessionDocument: Hashable, Sendable, Codable {
    /// Raise this when the format changes, and convert older versions in `init(data:)`.
    public static let currentVersion = 1

    public enum LoadingError: Error, Equatable {
        /// Saved by a newer version of the app. Opening it here could lose what this version doesn't know about.
        case newerVersion(Int)
        case damaged
    }

    /// `nil` until the sound has been read.
    public var audio: AudioTimeline?
    public var markers = MarkerTrack()
    /// The settings the user chose for this recording. `nil` uses the standard ones.
    public var detection: DetectionSettings?
    public var power = PowerSelection.level(.minor)
    /// Rounds in the cylinder, for Revolver, where it decides if Major is possible.
    public var cylinderCapacity: Int?
    public var penalties = Penalties()
    /// The hits counted on the targets. Used instead of the scores of the shots and the penalties when there is one.
    public var scoreCard: ScoreCard?
    /// Replaces the time of the last shot in the hit factor.
    public var officialTime: DisplayTime?
    /// The part of the recording to show, in seconds. `nil` shows all of it.
    public var trim: ClosedRange<Double>?
    /// The design of this video. `nil` uses the standard one.
    public var overlay: OverlayTemplate?
    /// How it was last exported.
    public var export: ExportSettings?
    /// The run has taken its times from a real timer. Undoing it doesn't change that. `nil` in documents from before it was kept.
    public var hasTimerTimes: Bool?
    /// Drawn on the video. `nil` in documents from before there were any.
    public var sketches: [Sketch]?
    /// Spoken over the video.
    public var voice: [VoiceClip]?

    public init() {}

    // MARK: Results

    public var timing: RunTiming? {
        RunTiming(markers)
    }

    public func score(in division: Division?) -> ScoreSummary {
        let timing = timing, time = officialTime ?? timing?.total
        let powerLevel = power.level(in: division, cylinderCapacity: cylinderCapacity)
        if let scoreCard {
            return ScoreSummary(
                scores: scoreCard.scores, powerLevel: powerLevel, penalties: Penalties(procedurals: scoreCard.procedurals), time: time
            )
        }
        // A sound before the beep isn't part of the run.
        let earlyShots = Set(timing?.shotsBeforeBeep ?? [])
        return ScoreSummary(
            scores: markers.shots.filter { !earlyShots.contains($0.id) }.map(\.score),
            powerLevel: powerLevel, penalties: penalties, time: time
        )
    }

    // MARK: Saving and loading

    public func encoded() throws -> Data {
        try VersionedFile(version: Self.currentVersion, document: self).encoded()
    }

    public init(data: Data) throws(LoadingError) {
        self = try VersionedFile.document(in: data, upTo: Self.currentVersion)
    }
}

/// A document with the version of its format next to it.
struct VersionedFile<Document: Codable>: Codable {
    let version: Int
    let document: Document

    func encoded() throws -> Data { try JSONEncoder().encode(self) }

    static func document(in data: Data, upTo currentVersion: Int) throws(SessionDocument.LoadingError) -> Document {
        let decoder = JSONDecoder()
        guard let version = try? decoder.decode(VersionOnly.self, from: data).version else { throw .damaged }
        guard version <= currentVersion else { throw .newerVersion(version) }
        guard let file = try? decoder.decode(Self.self, from: data) else { throw .damaged }
        return file.document
    }
}

/// Read on its own first, because the rest of a newer file may not be readable.
private struct VersionOnly: Decodable {
    let version: Int
}
