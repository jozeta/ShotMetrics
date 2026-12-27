import Foundation

/// What an overlay can tell about a run. Worked out once per edit, so that drawing a frame is only looking things up.
public struct OverlayRun: Hashable, Sendable {
    public struct Names: Hashable, Sendable {
        public var shooter: String
        public var drill: String
        /// Already written the way the user reads dates.
        public var date: String

        public init(shooter: String = "", drill: String = "", date: String = "") {
            self.shooter = shooter
            self.drill = drill
            self.date = date
        }
    }

    struct TimedShot: Hashable, Sendable {
        /// Where in the video.
        let seconds: Double
        let number: Int
        let time: DisplayTime
        let split: DisplayTime
        let score: ShotScore?
    }

    let names: Names
    let division: Division?
    let decimalSeparator: String
    let beepSeconds: Double?
    let shots: [TimedShot]
    let summary: ScoreSummary
    let powerLevel: PowerLevel
    let powerFactor: Int?

    public init(document: SessionDocument, names: Names, division: Division?, decimalSeparator: String) {
        self.names = names
        self.division = division
        self.decimalSeparator = decimalSeparator
        let marked = Dictionary(uniqueKeysWithValues: document.markers.shots.map { ($0.id, $0) })
        beepSeconds = document.markers.beep.flatMap { beep in document.audio?.assetSeconds(of: beep.position) }
        shots = (document.timing?.shots ?? []).compactMap { timed in
            guard let shot = marked[timed.id], let audio = document.audio else { return nil }
            return TimedShot(
                seconds: audio.assetSeconds(of: shot.marker.position), number: timed.number, time: timed.time,
                split: timed.split, score: shot.score
            )
        }
        summary = document.score(in: division)
        powerLevel = document.power.level(in: division, cylinderCapacity: document.cylinderCapacity)
        powerFactor = document.power.powerFactor?.value
    }

    /// The shots that have been fired at a point in the video.
    func fired(at seconds: Double) -> ArraySlice<TimedShot> {
        shots.prefix { $0.seconds <= seconds + 0.0005 }
    }
}
