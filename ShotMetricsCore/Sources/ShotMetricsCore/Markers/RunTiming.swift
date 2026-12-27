/// The times of a run, worked out from its markers.
public struct RunTiming: Hashable, Sendable {
    public struct TimedShot: Hashable, Sendable, Identifiable {
        public let id: Shot.ID
        /// Counted from 1.
        public let number: Int
        /// Time since the beep.
        public let time: DisplayTime
        /// Time since the previous shot. For the first shot, time since the beep.
        public let split: DisplayTime
    }

    public let shots: [TimedShot]
    /// Shots at or before the beep. They have no time and no number, and the editor points them out.
    public let shotsBeforeBeep: [Shot.ID]

    public var firstShot: DisplayTime? { shots.first?.time }
    public var total: DisplayTime? { shots.last?.time }

    /// `nil` without a beep, since every time is counted from it.
    public init?(_ track: MarkerTrack) {
        guard let beep = track.beep else { return nil }

        var timedShots: [TimedShot] = []
        var earlyShots: [Shot.ID] = []
        var previousTime = DisplayTime(hundredths: 0)

        for shot in track.shots {
            guard shot.marker.position > beep.position else {
                earlyShots.append(shot.id)
                continue
            }
            let time = DisplayTime(from: beep.position, to: shot.marker.position)
            // Subtracting the rounded times, not the exact ones, is what makes the splits add up.
            timedShots.append(TimedShot(
                id: shot.id, number: timedShots.count + 1, time: time, split: time - previousTime
            ))
            previousTime = time
        }

        shots = timedShots
        shotsBeforeBeep = earlyShots
    }
}
