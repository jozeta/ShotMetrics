import Testing
@testable import ShotMetricsCore

/// Uses measurements made up by hand, to reach cases that are hard to create as sound.
struct ShotPickerTests {
    private func position(_ seconds: Double) -> AudioPosition {
        AudioPosition(sampleIndex: Int64((seconds * 48_000).rounded()), sampleRate: 48_000)
    }

    /// - Parameter weaker: how far below a typical shot the echo is, in decibels.
    private func sound(_ seconds: Double, sharpness: Float = 30, echo weaker: Float = 0) -> ShotCandidate {
        ShotCandidate(
            position: position(seconds), sharpness: sharpness, brightness: 0, ringing: 20, ringingLevel: -10,
            echo: [Float](repeating: -weaker, count: 10), boom: 10, boomRise: 20
        )
    }

    private func pick(
        _ sounds: [ShotCandidate], settings: DetectionSettings = .init(), ignoring dismissed: [AudioPosition] = []
    ) -> (shots: [Double], uncertain: [Double]) {
        let analysis = SoundAnalysis(
            timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0),
            shotCandidates: sounds.sorted { $0.position < $1.position }, beepCandidates: []
        )
        let result = SignalShotDetector().pickMarkers(
            from: analysis, settings: settings, startingAt: nil, ignoring: dismissed, keeping: []
        )
        func times(_ sounds: [DetectedSound]) -> [Double] { sounds.map { Double($0.position.sampleIndex) / 48_000 } }
        return (times(result.shots), times(result.uncertainShots))
    }

    private var clearShots: [ShotCandidate] {
        [1, 2, 3, 4, 6, 7].map { sound($0) }
    }

    @Test func aWeakNoiseDoesNotPushOutAClearShot() {
        let result = pick(clearShots + [sound(5, sharpness: 7.3), sound(5.1)])
        #expect(result.shots == [1, 2, 3, 4, 5.1, 6, 7])
        #expect(result.uncertain == [5])
    }

    @Test func ofTwoEquallyClearSoundsTheFirstCounts() {
        let result = pick(clearShots + [sound(5), sound(5.1)])
        #expect(result.shots == [1, 2, 3, 4, 5, 6, 7])
        #expect(result.uncertain == [5.1])
    }

    /// With no other noises there is nothing to say that a weaker shot isn't one.
    @Test func weakerShotsCountInARecordingWithoutOtherNoises() {
        #expect(pick(clearShots + [sound(5, echo: 5), sound(8, echo: 5)]).shots.count == 8)
    }

    @Test func aDeletedNoiseNoLongerBlocksTheShotAfterIt() {
        let sounds = clearShots + [sound(5), sound(5.1)]
        #expect(pick(sounds, ignoring: [position(5)]).shots == [1, 2, 3, 4, 5.1, 6, 7])
    }
}
