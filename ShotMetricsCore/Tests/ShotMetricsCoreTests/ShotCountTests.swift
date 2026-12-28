import Foundation
import Testing
@testable import ShotMetricsCore

/// The user has said how many shots there were.
struct ShotCountTests {
    private func position(_ seconds: Double) -> AudioPosition {
        AudioPosition(sampleIndex: Int64((seconds * 48_000).rounded()), sampleRate: 48_000)
    }

    /// The lower the sharpness, the less it is like a shot.
    private func analysis(_ sounds: [(seconds: Double, sharpness: Float)], beep: Double? = nil) -> SoundAnalysis {
        SoundAnalysis(
            timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0),
            shotCandidates: sounds.map {
                ShotCandidate(
                    position: position($0.seconds), sharpness: $0.sharpness, brightness: 0, ringing: 20, ringingLevel: -10,
                    echo: [Float](repeating: 0, count: 10), boom: 10, boomRise: 20
                )
            },
            beepCandidates: beep.map {
                [BeepCandidate(position: position($0), durationSeconds: 0.4, frequency: 2_000, confidence: 1)]
            } ?? []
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

    /// A weak noise just before a shot must not push it out when more shots are asked for.
    @Test func aHigherCountKeepsTheShotsOfALowerOne() {
        var track = MarkerTrack()
        let sounds = analysis([(1, 30), (1.95, 6), (2.05, 7), (3, 30)])
        #expect(detect(3, in: sounds, &track) == [1, 2.05, 3])
        #expect(detect(4, in: sounds, &track) == [1, 2.05, 3])
        var before: Set<Double> = []
        for count in 1...9 {
            let found = Set(detect(count, in: run, &track))
            #expect(found.isSuperset(of: before))
            before = found
        }
    }

    /// It has a time, so it is one of those the user has counted, although nothing is searched for there.
    @Test func ownShotsCountFromTheStartOfTheBeep() {
        let sounds = analysis([(2, 30), (3, 30), (4, 30), (5, 30)], beep: 1)
        var track = MarkerTrack()
        #expect(detect(4, in: sounds, &track) == [2, 3, 4, 5])
        _ = track.addShot(at: position(1.3))
        #expect(detect(4, in: sounds, &track) == [1.3, 2, 3, 4])
        #expect(RunTiming(track)?.shots.count == 4)
        // Before the beep it has no time.
        _ = track.addShot(at: position(0.5))
        #expect(detect(4, in: sounds, &track) == [0.5, 1.3, 2, 3, 4])
        #expect(RunTiming(track)?.shots.count == 4)
    }

    /// Two quick shots, where the second one was only offered. Accepting it doesn't cost the first.
    @Test func anAcceptedShotKeepsTheOneCloseToIt() throws {
        let sounds = analysis([(1, 30), (2, 30), (2.1, 30), (3, 30), (4, 7)])
        var track = MarkerTrack()
        #expect(detect(3, in: sounds, &track) == [1, 2, 3])
        track.acceptSuggestion(try #require(track.suggestions.first { $0.position == position(2.1) }).id)
        #expect(detect(4, in: sounds, &track) == [1, 2, 2.1, 3])
    }

    /// The sound it was found at is used up, so another one takes its place.
    @Test func aShotMovedBeforeTheBeepIsReplaced() throws {
        let sounds = analysis([(2, 30), (3, 30), (4, 30), (5, 30), (6, 8)], beep: 1)
        var track = MarkerTrack()
        #expect(detect(4, in: sounds, &track) == [2, 3, 4, 5])
        track.move(.shot(try #require(track.shots.first).id), to: position(0.5))
        #expect(detect(4, in: sounds, &track) == [0.5, 3, 4, 5, 6])
    }

    /// Saying the number that was already found changes nothing.
    @Test func theSameCountGivesTheSameShots() {
        for (first, second) in [(7.6, 8.9), (7.6, 9.4), (9.0, 30), (7.1, 7.3), (6, 8)] as [(Float, Float)] {
            let sounds = analysis([(1, 30), (2, first), (2.1, second), (3, 30), (4, 7.3)])
            var track = MarkerTrack()
            let usual = detect(nil, in: sounds, &track)
            #expect(detect(usual.count, in: sounds, &track) == usual)
        }
    }

    /// A sound right beside a shot that was placed by hand is that shot, or a noise it caused.
    @Test func aSoundBesideAnAddedShotDoesNotFillTheCount() {
        let sounds = analysis([(1, 30), (2, 6), (3, 30)])
        var track = MarkerTrack()
        _ = detect(nil, in: sounds, &track)
        _ = track.addShot(at: position(2.05))
        #expect(detect(4, in: sounds, &track) == [1, 2.05, 3])
        // Something else that is nothing like a shot makes no difference.
        let more = analysis([(1, 30), (2, 6), (2.06, 4), (3, 30)])
        #expect(detect(4, in: more, &track) == [1, 2.05, 3])
    }

    /// Scoring a quiet shot must not make a shot of the noise after it.
    @Test func theNoiseAfterAScoredShotDoesNotFillTheCount() throws {
        let sounds = analysis([(1, 30), (2, 6), (2.1, 6), (3, 30)])
        var track = MarkerTrack()
        #expect(detect(4, in: sounds, &track) == [1, 2, 3])
        track.setScore(.alpha, for: try #require(track.shots.first { $0.marker.position == position(2) }).id)
        #expect(detect(4, in: sounds, &track) == [1, 2, 3])
    }

    /// Two close sounds stand or fall together, by the one that is most like a shot.
    @Test func aPairIsAsLikelyAsTheClearestOfThem() {
        let sounds = analysis([(1, 30), (2, 7.3), (2.1, 8.7), (3, 30), (4, 7.6)])
        var track = MarkerTrack()
        #expect(detect(4, in: sounds, &track) == [1, 2, 3, 4])
        #expect(detect(3, in: sounds, &track) == [1, 2, 3])
    }

    /// Two quiet shots, neither of them found at first.
    @Test func anAcceptedQuietShotKeepsTheOneCloseToIt() throws {
        let sounds = analysis([(1, 30), (2, 6), (2.1, 6), (3, 30)])
        var track = MarkerTrack()
        #expect(detect(3, in: sounds, &track) == [1, 2, 3])
        track.acceptSuggestion(try #require(track.suggestions.first { $0.position == position(2.1) }).id)
        #expect(detect(4, in: sounds, &track) == [1, 2, 2.1, 3])
    }

    /// The accepted one is already counted, so it says nothing more about its neighbour.
    @Test func anAcceptedShotDoesNotSpeakForItsNeighbour() throws {
        let sounds = analysis([(1, 30), (2, 7.3), (2.1, 8.7), (3, 30), (4, 7.6)])
        var track = MarkerTrack()
        #expect(detect(4, in: sounds, &track) == [1, 2, 3, 4])
        track.acceptSuggestion(try #require(track.suggestions.first { $0.position == position(2.1) }).id)
        #expect(detect(4, in: sounds, &track) == [1, 2.1, 3, 4])
    }

    /// Whatever the slider was at before the count was turned on.
    @Test(arguments: [0, 0.25, 0.5, 0.75, 1])
    func theNumberThatWasFoundChangesNothing(sensitivity: Double) {
        for sounds in [run, analysis([(1, 30), (2, 30), (3, 30), (4, 4.4)]), analysis([(1, 30), (2, 4.4), (2.1, 5.8), (3, 30)])] {
            func found(_ count: Int?) -> [AudioPosition] {
                SignalShotDetector().pickMarkers(
                    from: sounds, settings: DetectionSettings(sensitivity: sensitivity, shotCount: count), startingAt: nil,
                    ignoring: [], keeping: []
                ).shots.map(\.position)
            }
            #expect(found(found(nil).count) == found(nil))
        }
    }

    @Test func oldSettingsHaveNoCount() throws {
        let old = Data(#"{"sensitivity":0.5,"echoFilter":0.5}"#.utf8)
        #expect(try JSONDecoder().decode(DetectionSettings.self, from: old) == DetectionSettings())
    }
}
