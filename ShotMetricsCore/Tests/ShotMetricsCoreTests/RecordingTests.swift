import Foundation
import SyntheticAudio
import Testing
@testable import ShotMetricsCore

struct CaptureSettingsTests {
    private let phone = CaptureCapabilities(modes: [
        .init(lens: .wide, resolution: .fullHD, framesPerSecond: 30), .init(lens: .wide, resolution: .fullHD, framesPerSecond: 60),
        .init(lens: .wide, resolution: .fullHD, framesPerSecond: 120), .init(lens: .wide, resolution: .ultraHD, framesPerSecond: 30),
        .init(lens: .wide, resolution: .ultraHD, framesPerSecond: 60), .init(lens: .ultraWide, resolution: .fullHD, framesPerSecond: 30)
    ])

    @Test func theStandardIsFullHDAt60() {
        #expect(CaptureSettings.standard == CaptureSettings(lens: .wide, resolution: .fullHD, framesPerSecond: 60))
    }

    @Test func keepsWhatThePhoneSupports() {
        let wanted = CaptureSettings(lens: .wide, resolution: .ultraHD, framesPerSecond: 60)
        #expect(phone.closest(to: wanted) == wanted)
    }

    /// The lens and the resolution are what the user sees, so the frame rate gives way first.
    @Test func lowersTheFrameRateBeforeAnythingElse() {
        #expect(phone.closest(to: .init(lens: .wide, resolution: .ultraHD, framesPerSecond: 120))
            == .init(lens: .wide, resolution: .ultraHD, framesPerSecond: 60))
        #expect(phone.closest(to: .init(lens: .ultraWide, resolution: .ultraHD, framesPerSecond: 60))
            == .init(lens: .ultraWide, resolution: .fullHD, framesPerSecond: 30))
        #expect(phone.closest(to: .init(lens: .telephoto, resolution: .fullHD, framesPerSecond: 60)) == .standard)
    }

    @Test func aPhoneWithoutACameraHasNoSettings() {
        #expect(CaptureCapabilities(modes: []).closest(to: .standard) == nil)
    }

    @Test func listsTheChoicesForTheMenus() {
        #expect(phone.lenses == [.ultraWide, .wide])
        #expect(phone.resolutions(for: .ultraWide) == [.fullHD])
        #expect(phone.frameRates(for: .wide, .fullHD) == [30, 60, 120])
    }

    /// A wish that is made before the camera is known, such as in the simulator.
    @Test func everythingIncludesTheStandard() {
        let all = CaptureCapabilities.everything
        #expect(all.lenses == CaptureSettings.Lens.allCases && all.resolutions(for: .wide) == [.fullHD, .ultraHD])
        #expect(all.frameRates(for: .wide, .ultraHD) == [30, 60, 120] && all.closest(to: .standard) == .standard)
    }
}

struct StorageLimitTests {
    @Test func estimatesTheTimeLeft() {
        let limit = StorageLimit(settings: .standard)
        #expect(limit.secondsLeft(freeBytes: 0) == 0)
        #expect(limit.secondsLeft(freeBytes: 10_000_000_000) > 30 * 60)
        #expect(StorageLimit(settings: .init(lens: .wide, resolution: .ultraHD, framesPerSecond: 60))
            .secondsLeft(freeBytes: 10_000_000_000) < limit.secondsLeft(freeBytes: 10_000_000_000))
    }

    @Test func startsOnlyWithRoomForARunAndStopsBeforeThePhoneIsFull() {
        let limit = StorageLimit(settings: .standard)
        #expect(!limit.canStart(freeBytes: 300_000_000))
        #expect(limit.canStart(freeBytes: 2_000_000_000))
        #expect(!limit.mustStop(freeBytes: 2_000_000_000))
        #expect(limit.mustStop(freeBytes: 100_000_000))
    }
}

struct LiveDetectorTests {
    /// Feeds the sound in the small pieces a microphone delivers.
    private func listen(to run: SyntheticRun, pieces: Int = 1_024) -> [LiveRun] {
        var detector = LiveDetector(sampleRate: run.audio.timeline.sampleRate)
        var updates: [LiveRun] = []
        for start in stride(from: 0, to: run.audio.samples.count, by: pieces) {
            let end = min(start + pieces, run.audio.samples.count)
            if let update = detector.append(Array(run.audio.samples[start..<end])) { updates.append(update) }
        }
        return updates
    }

    @Test func endsUpWithTheSameResultAsTheFullAnalysis() throws {
        for seed in UInt64(1)...8 {
            let run = SyntheticRun.random(seed: seed * 50, noisy: false)
            let detector = SignalShotDetector()
            let full = detector.pickMarkers(from: detector.analyse(run.audio), settings: .init())
            let live = try #require(listen(to: run).last)
            #expect(live.shots.count == full.shots.count, "seed \(seed)")
            let beep = try #require(live.beep), fullBeep = try #require(full.beep).position
            #expect(DisplayTime(from: fullBeep, to: beep).hundredths == 0)
        }
    }

    @Test func showsAShotSoonAfterItWasFired() throws {
        let run = SyntheticRun(seed: 9, beepSeconds: 1, shotSeconds: [2.5, 3.2])
        var detector = LiveDetector(sampleRate: 48_000)
        var latest: LiveRun?
        // Stops 0.6 s after the first shot.
        for start in stride(from: 0, to: Int(3.1 * 48_000), by: 1_024) {
            latest = detector.append(Array(run.audio.samples[start..<start + 1_024])) ?? latest
        }
        #expect(latest?.shots.count == 1)
        #expect(latest?.lastSplit?.hundredths == 150)
    }

    @Test func theLastSplitIsBetweenTheTwoLastShots() throws {
        let run = SyntheticRun(seed: 10, beepSeconds: 1, shotSeconds: [2.5, 2.75, 3.5])
        #expect(try #require(listen(to: run).last).lastSplit?.hundredths == 75)
    }

    @Test func aLongWaitDoesNotFillTheMemory() {
        var detector = LiveDetector(sampleRate: 48_000)
        for _ in 0..<60 { _ = detector.append([Float](repeating: 0, count: 48_000)) }
        #expect(detector.bufferedSamples < 10 * 48_000)
    }

    /// The numbers while filming follow the same settings as the finished recording.
    @Test func followsTheDetectionSettings() {
        let audio = SyntheticRun(seed: 11, shotSeconds: [2, 2.5, 3.2]).audio, rate = Double(audio.timeline.sampleRate)
        var samples = audio.samples
        // The second shot is so quiet that only a high sensitivity counts it.
        for index in Int(2.49 * rate)..<Int(3.1 * rate) { samples[index] *= 0.4 }
        let shots = [0.5, 1].map { sensitivity in
            var live = LiveDetector(sampleRate: audio.timeline.sampleRate, settings: DetectionSettings(sensitivity: sensitivity))
            return live.append(samples)?.shots.count
        }
        #expect(shots == [2, 3])
    }

    /// A low sensitivity must not end the filming while somebody is still shooting.
    @Test func aLowSensitivityStillHearsThatTheRunGoesOn() throws {
        let audio = SyntheticRun(seed: 11, shotSeconds: [2, 2.5]).audio, start = Int(2.49 * Double(audio.timeline.sampleRate))
        var samples = audio.samples
        for index in start..<samples.count { samples[index] *= 0.6 }
        var live = LiveDetector(sampleRate: audio.timeline.sampleRate, settings: DetectionSettings(sensitivity: 0))
        let heard = live.append(samples), run = try #require(heard)
        #expect(run.shots.count == 1 && Int(run.lastSign?.sampleIndex ?? 0) >= start)
        let before = LiveRun(beep: run.beep, shots: run.shots)
        #expect(run.hasNewShot(since: before) && !run.hasNewShot(since: run))
    }
}

struct LiveRunTests {
    private func at(_ seconds: Double) -> AudioPosition { AudioPosition(sampleIndex: Int64(seconds * 48_000), sampleRate: 48_000) }

    /// Filming ends a while after the last shot, also when another beep is heard before that.
    @Test func onlyAShotIsANewShot() {
        let before = LiveRun(beep: at(1), shots: [at(2), at(3)])
        #expect(before.hasNewShot(since: nil))
        #expect(LiveRun(beep: at(1), shots: [at(2), at(3), at(4)]).hasNewShot(since: before))
        #expect(!before.hasNewShot(since: before))
        // A neighbour's timer, louder than the shooter's own.
        #expect(!LiveRun(beep: at(7), shots: []).hasNewShot(since: before))
        #expect(!LiveRun(beep: at(1.5), shots: [at(2), at(3)]).hasNewShot(since: before))
        // Without a beep there is no run.
        #expect(!LiveRun(beep: nil, shots: [at(2)]).hasNewShot(since: nil))
    }
}
