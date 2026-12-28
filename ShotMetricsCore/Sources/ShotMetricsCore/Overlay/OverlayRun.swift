import Foundation

/// What an overlay can tell about a run. Worked out once per edit, so that drawing a frame is only looking things up.
public struct OverlayRun: Hashable, Sendable {
    public struct Names: Hashable, Sendable {
        public var shooter: String
        public var drill: String
        /// Already written the way the user reads dates.
        public var date: String
        /// What tells the run apart from the one it is compared with.
        public var label: String

        public init(shooter: String = "", drill: String = "", date: String = "", label: String = "") {
            self.shooter = shooter
            self.drill = drill
            self.date = date
            self.label = label
        }
    }

    public struct TimedShot: Hashable, Sendable, Identifiable {
        public let id: Shot.ID
        /// Where in the video.
        let seconds: Double
        public let number: Int
        public let time: DisplayTime
        public let split: DisplayTime
        public let score: ShotScore?
    }

    let names: Names
    let division: Division?
    let decimalSeparator: String
    let beepSeconds: Double?
    let shots: [TimedShot]
    /// The official time when the user entered one, and otherwise that of the last shot.
    let total: DisplayTime?
    let summary: ScoreSummary
    /// The hits were counted on the targets, so they belong to no shot.
    let isScoredOnTargets: Bool
    let powerLevel: PowerLevel
    let powerFactor: Int?
    /// Where in the recording the video ends. `nil` when that isn't known.
    public var endSeconds: Double?
    /// The parts of the recording that are in the video, in order. Empty when nothing is known to be left out.
    private(set) var parts: [ClosedRange<Double>] = []
    /// Also when there is no beep to count from, so that no shot has a time.
    let lastMarkSeconds: Double?

    public init(document: SessionDocument, names: Names, division: Division?, decimalSeparator: String) {
        self.names = names
        self.division = division
        self.decimalSeparator = decimalSeparator
        let marked = Dictionary(uniqueKeysWithValues: document.markers.shots.map { ($0.id, $0) })
        beepSeconds = document.markers.beep.flatMap { beep in document.audio?.assetSeconds(of: beep.position) }
        shots = (document.timing?.shots ?? []).compactMap { timed in
            guard let shot = marked[timed.id], let audio = document.audio else { return nil }
            return TimedShot(
                id: timed.id, seconds: audio.assetSeconds(of: shot.marker.position), number: timed.number, time: timed.time,
                split: timed.split, score: shot.score
            )
        }
        lastMarkSeconds = document.audio.flatMap { audio in
            document.markers.shots.map { audio.assetSeconds(of: $0.marker.position) }.max()
        }
        total = document.officialTime ?? document.timing?.total
        summary = document.score(in: division)
        isScoredOnTargets = document.scoreCard != nil
        powerLevel = document.power.level(in: division, cylinderCapacity: document.cylinderCapacity)
        powerFactor = document.power.powerFactor?.value
    }

    /// What tells it apart from the run it is compared with.
    public var label: String { names.label }
    /// In the order they were fired.
    public var shotIDs: [Shot.ID] { shots.map(\.id) }
    /// Every shot, where in the recording it is.
    public var moments: [VideoEffects.Moment] { shots.map { .init(id: $0.id, seconds: $0.seconds) } }
    /// Where in the recording.
    public var firstShotSeconds: Double? { shots.first?.seconds }

    /// - Parameter seconds: where in the recording. `nil` without a beep.
    public func secondsFromBeep(_ seconds: Double) -> Double? { beepSeconds.map { seconds - $0 } }

    /// - Parameter parts: of the recording, those that are in the video, in order.
    public mutating func follow(_ parts: [ClosedRange<Double>]) {
        self.parts = parts
        endSeconds = parts.last?.upperBound
    }

    /// A place that is left out of the video becomes the next that is shown.
    func nextShown(from seconds: Double) -> Double {
        guard let part = parts.first(where: { $0.upperBound > seconds }) else { return seconds }
        return max(seconds, part.lowerBound)
    }

    /// - Returns: where in the recording this much more of it has been shown. What is left out doesn't count.
    func place(_ length: Double, after start: Double) -> Double {
        var left = length, position = start
        for part in parts where part.upperBound > position {
            position = max(position, part.lowerBound)
            guard left > part.upperBound - position else { return position + left }
            left -= part.upperBound - position
            position = part.upperBound
        }
        return position + left
    }

    /// How much is shown between two places.
    func shownLength(from start: Double, to end: Double) -> Double {
        guard !parts.isEmpty else { return end - start }
        return parts.reduce(0) { $0 + max(0, min(end, $1.upperBound) - max(start, $1.lowerBound)) }
    }

    /// The shots that have been fired at a point in the video.
    func fired(at seconds: Double) -> ArraySlice<TimedShot> {
        shots.prefix { $0.seconds <= seconds + 0.0005 }
    }
}
