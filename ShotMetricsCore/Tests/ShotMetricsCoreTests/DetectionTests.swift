import Foundation
import SyntheticAudio
import Testing
@testable import ShotMetricsCore

private func seconds(_ position: AudioPosition) -> Double {
    Double(position.sampleIndex) / Double(position.sampleRate)
}

/// Counts every split that can be heard, because these tests are about what the detector can tell apart.
private func detect(_ run: SyntheticRun, _ settings: DetectionSettings = .init()) -> DetectionResult {
    let detector = SignalShotDetector(fastestSplit: 0)
    return detector.pickMarkers(from: detector.analyse(run.audio), settings: settings)
}

struct SyntheticDetectionTests {
    /// The agreed target for clean synthetic sound: everything found, nothing extra, within 5 ms.
    @Test(arguments: [44_100, 48_000, 96_000])
    func findsEverythingInCleanRecordings(sampleRate: Int) throws {
        for seed in UInt64(1)...12 {
            let run = SyntheticRun.random(seed: seed * 100, noisy: false, sampleRate: sampleRate)
            let result = detect(run)
            var report = DetectionReport()
            report.add(detected: result.shots.map { seconds($0.position) }, correct: run.shotSeconds, tolerance: 0.005)
            #expect(report.missedShots == 0, "seed \(seed)")
            #expect(report.falseShots == 0, "seed \(seed)")
            let beep = try #require(result.beep)
            #expect(abs(seconds(beep.position) - run.beepSeconds!) < 0.005, "seed \(seed)")
        }
    }

    @Test func aTenthOfASecondIsTwoShotsEvenWithEchoes() {
        var conditions = SyntheticRun.Conditions()
        conditions.echo = 0.15
        let run = SyntheticRun(seed: 5, shotSeconds: [2, 2.10, 2.9, 3.0, 3.10], conditions: conditions)
        #expect(detect(run).shots.count == 5)
    }

    @Test func clicksAndNeighboursAreNotCountedAsShots() {
        var conditions = SyntheticRun.Conditions()
        conditions.neighbourShots = 3
        conditions.clicks = 3
        let run = SyntheticRun(seed: 11, shotSeconds: [2, 2.3, 4, 4.4, 6, 6.2, 8], conditions: conditions)
        let shots = detect(run).shots.map { seconds($0.position) }
        #expect(shots.count == 7)
    }

    /// As loud and sharp as a shot. Only the missing echo gives them away.
    @Test func gearNoisesAreNotCountedAsShots() {
        var conditions = SyntheticRun.Conditions()
        conditions.gearNoises = 3
        conditions.backgroundNoise = 0.005
        let run = SyntheticRun(seed: 12, shotSeconds: [2, 2.3, 4, 4.4, 6, 6.2, 8], conditions: conditions)
        #expect(detect(run).shots.count == 7)
    }

    @Test func overloadedShotsAreFound() {
        var conditions = SyntheticRun.Conditions()
        conditions.overload = 8
        let run = SyntheticRun(seed: 21, shotSeconds: [2, 2.18, 3, 3.2], conditions: conditions)
        #expect(detect(run).shots.count == 4)
    }

    /// A clipped microphone leaves little room for the second shot to rise above the first one's ringing.
    @Test func quickOverloadedPairsAreTwoShots() {
        var conditions = SyntheticRun.Conditions()
        conditions.overload = 5
        let run = SyntheticRun(seed: 22, shotSeconds: [2, 2.12, 3, 3.13, 4, 4.15], conditions: conditions)
        #expect(detect(run).shots.count == 6)
    }

    /// Nobody shoots splits under 0.08 s. Sounds that close belong together, such as a shot and its echo.
    @Test func candidatesAreNeverCloserThanTwoShotsCanBe() {
        for seed in UInt64(1)...10 {
            let run = SyntheticRun.random(seed: seed * 1_000, noisy: true)
            let times = SignalShotDetector().analyse(run.audio).shotCandidates.map { seconds($0.position) }
            // The exact start may be a few milliseconds from where the sound was measured.
            #expect(zip(times, times.dropFirst()).allSatisfy { $1 - $0 > 0.065 }, "seed \(seed)")
        }
    }

    /// Splits this fast are nearly always a shot and another noise, so the user decides.
    @Test func veryFastSplitsAreOfferedAsUncertain() {
        let run = SyntheticRun(seed: 24, shotSeconds: [2, 2.11, 3, 3.16, 4, 4.1, 4.2])
        let detector = SignalShotDetector()
        let result = detector.pickMarkers(from: detector.analyse(run.audio), settings: .init())
        func times(_ sounds: [DetectedSound]) -> [Int] { sounds.map { Int((seconds($0.position) * 100).rounded()) } }
        // The third of the quick ones is far enough from the last one that counted.
        #expect(times(result.shots) == [200, 300, 316, 400, 420])
        #expect(times(result.uncertainShots) == [211, 410])
    }

    @Test func soundsBeforeTheBeepAreNotShots() {
        let run = SyntheticRun(seed: 31, beepSeconds: 3, shotSeconds: [1, 4.5, 4.8])
        #expect(detect(run).shots.map { seconds($0.position).rounded() } == [5, 5])
    }

    @Test func withoutABeepTheShotsAreStillFound() {
        let result = detect(SyntheticRun(seed: 41, beepSeconds: nil, shotSeconds: [1, 1.5, 2.5]))
        #expect(result.beep == nil)
        #expect(result.shots.count == 3)
    }

    @Test func silenceNoiseAndNothingGiveNothing() {
        let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        var random = SeededRandom(seed: 1)
        let noise = (0..<96_000).map { _ in Float.random(in: -0.1...0.1, using: &random) }
        for samples in [[], [0.5], [Float](repeating: 0, count: 96_000), noise] {
            let detector = SignalShotDetector()
            let analysis = detector.analyse(MonoAudio(samples: samples, timeline: timeline))
            let result = detector.pickMarkers(from: analysis, settings: DetectionSettings(sensitivity: 1))
            #expect(result.beep == nil)
            #expect(result.shots.isEmpty)
        }
    }

    @Test func damagedSamplesDoNotCrash() {
        var samples = SyntheticRun(seed: 51, shotSeconds: [2, 3]).audio.samples
        samples[50_000] = .nan
        samples[60_000] = .infinity
        let audio = MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0))
        #expect(SignalShotDetector().analyse(audio).shotCandidates.contains { abs(seconds($0.position) - 2) < 0.01 })
    }

    @Test func theLoudestSteadiestToneIsTheBeepAndOthersAreOffered() {
        var samples = SyntheticRun(seed: 61, beepSeconds: 3, shotSeconds: [5, 5.5]).audio.samples
        // A shorter, quieter tone earlier on, such as a phone notification.
        for offset in 0..<7_000 {
            samples[48_000 + offset] += 0.02 * Float(sin(2 * Double.pi * 1_800 * Double(offset) / 48_000))
        }
        let detector = SignalShotDetector()
        let audio = MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0))
        let result = detector.pickMarkers(from: detector.analyse(audio), settings: .init())
        #expect(result.beep.map { seconds($0.position).rounded() } == 3)
        #expect(result.otherBeeps.map { seconds($0.position).rounded() } == [1])
    }

    /// A timer with a par time gives the same signal again at the end of the run.
    @Test func theFirstOfTwoEqualBeepsStartsTheRun() {
        var samples = SyntheticRun(seed: 62, beepSeconds: 1, shotSeconds: [2.5, 3, 5]).audio.samples
        var random = SeededRandom(seed: 63)
        for offset in 0..<19_200 {
            // The first signal has a little more noise around it, so the second one is slightly purer.
            samples[48_000 + offset] += .random(in: -0.03...0.03, using: &random)
            samples[192_000 + offset] += 0.15 * Float(sin(2 * Double.pi * 2_300 * Double(offset) / 48_000))
        }
        let detector = SignalShotDetector()
        let audio = MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0))
        let result = detector.pickMarkers(from: detector.analyse(audio), settings: .init())
        #expect(result.beep.map { seconds($0.position).rounded() } == 1)
        #expect(result.otherBeeps.map { seconds($0.position).rounded() } == [4])
    }

    @Test func findsTheBeepInLowQualitySound() throws {
        let run = SyntheticRun(seed: 64, sampleRate: 8_000, beepSeconds: 1, shotSeconds: [2.5, 3])
        let beep = try #require(detect(run).beep)
        #expect(abs(seconds(beep.position) - 1) < 0.01)
    }

    @Test func choosingAnotherBeepChangesWhichShotsCount() throws {
        let run = SyntheticRun(seed: 71, beepSeconds: 3, shotSeconds: [1.5, 4.5, 4.8])
        let detector = SignalShotDetector()
        let analysis = detector.analyse(run.audio)
        let early = AudioPosition(sampleIndex: 24_000, sampleRate: 48_000)
        #expect(detector.pickMarkers(from: analysis, settings: .init(), startingAt: early).shots.count == 3)
    }

    @Test func aChosenBeepIsNotCountedAsAShotWhenItEnds() throws {
        let run = SyntheticRun(seed: 72, beepSeconds: 1, shotSeconds: [3, 3.5])
        let detector = SignalShotDetector()
        let analysis = detector.analyse(run.audio)
        let beep = try #require(analysis.beepCandidates.first).position
        let settings = DetectionSettings(sensitivity: 1, echoFilter: 0)
        let automatic = detector.pickMarkers(from: analysis, settings: settings)
        #expect(detector.pickMarkers(from: analysis, settings: settings, startingAt: beep) == automatic)
    }

    @Test func higherSensitivityNeverFindsFewerShots() {
        for seed in UInt64(1)...6 {
            let run = SyntheticRun.random(seed: seed, noisy: true)
            let detector = SignalShotDetector()
            let analysis = detector.analyse(run.audio)
            let counts = [0, 0.25, 0.5, 0.75, 1].map {
                detector.pickMarkers(from: analysis, settings: DetectionSettings(sensitivity: $0)).shots.count
            }
            #expect(counts == counts.sorted(), "seed \(seed)")
        }
    }

    @Test func theAnalysisSurvivesBeingCached() throws {
        let analysis = SignalShotDetector().analyse(SyntheticRun(seed: 81, shotSeconds: [2, 3]).audio)
        #expect(try JSONDecoder().decode(SoundAnalysis.self, from: JSONEncoder().encode(analysis)) == analysis)
    }
}

struct DetectionMergeTests {
    private func at(_ milliseconds: Int64) -> AudioPosition {
        AudioPosition(sampleIndex: milliseconds * 48, sampleRate: 48_000)
    }

    private func result(beep: Int64?, shots: [Int64], uncertain: [Int64] = []) -> DetectionResult {
        DetectionResult(
            beep: beep.map { DetectedSound(position: at($0), confidence: 0.9) }, otherBeeps: [],
            shots: shots.map { DetectedSound(position: at($0), confidence: 0.9) },
            uncertainShots: uncertain.map { DetectedSound(position: at($0), confidence: 0.3) }
        )
    }

    @Test func fillsAnEmptyTrack() {
        var track = MarkerTrack()
        track.apply(result(beep: 500, shots: [2_000, 2_500], uncertain: [3_000]))
        #expect(track.beep?.position == at(500))
        #expect(track.shots.map(\.marker.position) == [at(2_000), at(2_500)])
        #expect(track.shots.allSatisfy { $0.marker.origin == .detected })
        #expect(track.suggestions.map(\.position) == [at(3_000)])
    }

    @Test func aNewDetectionReplacesOnlyUntouchedMarkers() {
        var track = MarkerTrack()
        track.apply(result(beep: 500, shots: [2_000, 2_500, 3_000]))
        track.moveShot(track.shots[0].id, to: at(2_010))
        track.setScore(.alpha, for: track.shots[1].id)
        track.addShot(at: at(4_000))
        track.setBeep(at: at(490))
        track.apply(result(beep: 700, shots: [2_000, 5_000]))
        // Moved, scored and added shots stay. The untouched shot at 3.0 s is gone, and 2.0 s isn't doubled.
        #expect(track.shots.map(\.marker.position) == [at(2_010), at(2_500), at(4_000), at(5_000)])
        #expect(track.shots[1].score == .alpha)
        #expect(track.beep?.position == at(490))
    }

    /// The list on screen would flicker if every slider change made all shots new.
    @Test func shotsFoundAgainKeepTheirIdentity() {
        var track = MarkerTrack()
        track.apply(result(beep: 500, shots: [2_000, 2_500], uncertain: [3_000]))
        let shots = track.shots.map(\.id), suggestions = track.suggestions.map(\.id)
        track.apply(result(beep: 500, shots: [2_000, 2_500, 3_000]))
        #expect(track.shots.map(\.id) == shots + suggestions)
    }

    @Test func deletedShotsDoNotComeBack() {
        var track = MarkerTrack()
        track.apply(result(beep: 500, shots: [2_000, 2_500]))
        track.removeShot(track.shots[0].id)
        track.apply(result(beep: 500, shots: [2_001, 2_500], uncertain: [1_999]))
        #expect(track.shots.map(\.marker.position) == [at(2_500)])
        #expect(track.suggestions.isEmpty)
    }

    @Test func acceptingASuggestionMakesItAShotThatStays() throws {
        var track = MarkerTrack()
        track.apply(result(beep: 500, shots: [2_000], uncertain: [3_000]))
        track.acceptSuggestion(try #require(track.suggestions.first).id)
        #expect(track.suggestions.isEmpty)
        #expect(track.shots.count == 2)
        track.apply(result(beep: 500, shots: [2_000]))
        #expect(track.shots.map(\.marker.position) == [at(2_000), at(3_000)])
    }

    @Test func dismissingASuggestionIsRemembered() throws {
        var track = MarkerTrack()
        track.apply(result(beep: 500, shots: [], uncertain: [3_000]))
        track.dismissSuggestion(try #require(track.suggestions.first).id)
        track.apply(result(beep: 500, shots: [3_002]))
        #expect(track.shots.isEmpty)
    }
}
