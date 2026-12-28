import Foundation
import Testing
@testable import ShotMetricsCore

/// The user has said how many shots there were.
struct ShotCountTests {
    private func position(_ seconds: Double) -> AudioPosition {
        AudioPosition(sampleIndex: Int64((seconds * 48_000).rounded()), sampleRate: 48_000)
    }

    /// The lower the sharpness, the less it is like a shot.
    private func analysis(_ sounds: [(seconds: Double, sharpness: Float)]) -> SoundAnalysis {
        SoundAnalysis(
            timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0),
            shotCandidates: sounds.map {
                ShotCandidate(
                    position: position($0.seconds), sharpness: $0.sharpness, brightness: 0, ringing: 20, ringingLevel: -10,
                    echo: [Float](repeating: 0, count: 10), boom: 10, boomRise: 20
                )
            },
            beepCandidates: []
        )
    }

    /// Six clear shots, one likely sound at 5 s, one less likely at 8 s, and one that is nothing like a shot at 9 s.
    private var run: SoundAnalysis {
        analysis([(1, 30), (2, 30), (3, 30), (4, 30), (5, 8), (6, 30), (7, 30), (8, 6), (9, 4)])
    }

    private func detect(_ count: Int?, in analysis: SoundAnalysis, _ track: inout MarkerTrack) -> [Double] {
        let result = SignalShotDetector().pickMarkers(
            from: analysis, settings: DetectionSettings(shotCount: count), startingAt: nil,
            ignoring: track.dismissedDetections, keeping: track.shotsLeftAlone.map(\.marker)
        )
        track.apply(result)
        return seconds(track)
    }

    private func seconds(_ track: MarkerTrack) -> [Double] {
        track.shots.map { Double($0.marker.position.sampleIndex) / 48_000 }
    }

    @Test func keepsTheMostLikelySounds() {
        var track = MarkerTrack()
        let usual = detect(nil, in: run, &track)
        #expect(detect(6, in: run, &track) == [1, 2, 3, 4, 6, 7])
        #expect(track.suggestions.contains { $0.position == position(5) })
        #expect(detect(7, in: run, &track) == [1, 2, 3, 4, 5, 6, 7])
        #expect(detect(8, in: run, &track) == [1, 2, 3, 4, 5, 6, 7, 8])
        #expect(detect(nil, in: run, &track) == usual)
    }

    /// Ten were fired, but nothing else in the sound can be one.
    @Test func neverMakesUpShots() {
        var track = MarkerTrack()
        #expect(detect(10, in: run, &track) == [1, 2, 3, 4, 5, 6, 7, 8])
    }

    @Test func leavesTheUsersOwnShotsAlone() throws {
        var track = MarkerTrack()
        _ = detect(6, in: run, &track)
        let added = track.addShot(at: position(8.5))
        // The added one counts, so one of those that were found has to go. All are as clear, and the last one goes.
        #expect(detect(6, in: run, &track) == [1, 2, 3, 4, 6, 8.5])
        track.removeShot(added)
        track.setScore(.alpha, for: try #require(track.shots.first).id)
        #expect(detect(6, in: run, &track) == [1, 2, 3, 4, 6, 7])
        #expect(detect(3, in: run, &track).count == 3)
        #expect(track.shots.first?.score == .alpha)
        for shot in track.shots { track.setScore(.alpha, for: shot.id) }
        #expect(detect(1, in: run, &track).count == 3)
    }

    @Test func aDeletedSoundIsReplacedByTheNextMostLikely() throws {
        var track = MarkerTrack()
        _ = detect(6, in: run, &track)
        track.removeShot(try #require(track.shots.first).id)
        #expect(detect(6, in: run, &track) == [2, 3, 4, 5, 6, 7])
    }

    /// The noise that follows a shot at once doesn't become a shot because one is missing.
    @Test func soundsTooCloseToAShotDoNotFillTheCount() {
        var track = MarkerTrack()
        let sounds = analysis([(1, 30), (2, 30), (2.1, 30), (3, 30), (4, 8)])
        #expect(detect(4, in: sounds, &track) == [1, 2, 3, 4])
        #expect(detect(5, in: sounds, &track) == [1, 2, 3, 4])
    }

    @Test func oldSettingsHaveNoCount() throws {
        let old = Data(#"{"sensitivity":0.5,"echoFilter":0.5}"#.utf8)
        #expect(try JSONDecoder().decode(DetectionSettings.self, from: old) == DetectionSettings())
    }
}
