import Foundation
import SyntheticAudio
import Testing
@testable import ShotMetricsCore

struct StartSignalTests {
    @Test func theAppIsTheTimerUntilTheUserChoosesTheirOwn() {
        let signal = StartSignal()
        #expect(signal.isOn && signal.delayRange == 2...5 && signal.parTenths == nil && signal.stopSeconds == nil)
    }

    @Test func theDelayCanBeChosenFreely() {
        var signal = StartSignal(delay: .custom)
        signal.shortestDelay = 1.5
        signal.longestDelay = 6
        #expect(signal.delayRange == 1.5...6)
        // One pushes the other, so that they never cross.
        signal.shortestDelay = 8
        #expect(signal.delayRange == 8...8)
        signal.longestDelay = 3
        #expect(signal.delayRange == 3...3)
        signal.longestDelay = .nan
        signal.shortestDelay = -5
        #expect(signal.delayRange == 0.5...3)
        signal.delay = .short
        #expect(signal.delayRange == 1...3)
    }

    @Test func theParTimeIsKeptWithinWhatMakesSense() {
        var signal = StartSignal(parTenths: 0)
        #expect(signal.parSeconds == 1)
        signal.parTenths = 9_999
        #expect(signal.parSeconds == 60)
        signal.parTenths = nil
        #expect(signal.parSeconds == nil)
    }

    @Test func survivesSavingAndUnknownValues() throws {
        var signal = StartSignal(isOn: false, delay: .custom, parTenths: 55, stopSeconds: 10)
        signal.longestDelay = 9
        #expect(try JSONDecoder().decode(StartSignal.self, from: JSONEncoder().encode(signal)) == signal)
        let odd = Data(#"{"isOn":true,"delay":"weekly","parTenths":-4,"shortest":1e300,"stopSeconds":1}"#.utf8)
        let kept = try JSONDecoder().decode(StartSignal.self, from: odd)
        #expect(kept == StartSignal(isOn: true, parTenths: 10, stopSeconds: 3, shortest: 15, longest: 15))
        #expect(try JSONDecoder().decode(StartSignal.self, from: Data("{}".utf8)) == StartSignal())
    }
}

/// The signals as our own detector hears them. The sound is made up, so this doesn't prove how a phone's
/// loudspeaker sounds in its own microphone.
struct SignalSoundTests {
    struct Place: Sendable, CustomTestStringConvertible {
        var sampleRate = 48_000
        var level: Float = 0.3
        /// A small loudspeaker at full volume bends the wave, which adds overtones.
        var drive: Float = 1
        /// How loud the sound comes back from the walls.
        var echo: Float = 0
        var isNoisy = false
        /// Listening live measures everything many times over, so only the most difficult places are heard that way.
        var isDifficult: Bool { drive > 1 }
        var testDescription: String { "\(sampleRate) Hz, level \(level), drive \(drive), echo \(echo), noisy \(isNoisy)" }
    }

    static let places = [
        Place(), Place(sampleRate: 44_100), Place(level: 0.05), Place(level: 0.9, drive: 6), Place(echo: 0.5),
        Place(level: 0.15, drive: 3, echo: 0.3, isNoisy: true)
    ]

    private func sound(shots: [Double], start: Double?, par: Double?, in place: Place) -> MonoAudio {
        var conditions = SyntheticRun.Conditions()
        if place.isNoisy {
            conditions.backgroundNoise = 0.006
            conditions.wind = 0.1
            conditions.echo = 0.15
            conditions.overload = 3
        }
        let run = SyntheticRun(seed: 7, sampleRate: place.sampleRate, beepSeconds: nil, shotSeconds: shots, conditions: conditions)
        let end = max(shots.last ?? 0, start ?? 0, par ?? 0) + 1.5
        var samples = run.audio.samples
        samples += [Float](repeating: 0, count: max(0, Int(end * Double(place.sampleRate)) - samples.count))
        // The added part is not digital silence either.
        for index in run.audio.samples.count..<samples.count { samples[index] = run.audio.samples[index % (place.sampleRate / 4)] }
        func add(_ signal: [Float], at seconds: Double) {
            let first = Int((seconds * Double(place.sampleRate)).rounded())
            for (delay, strength) in [(0.0, Float(1)), (0.023, place.echo), (0.061, place.echo * 0.6), (0.11, place.echo * 0.4)] {
                let offset = first + Int(delay * Double(place.sampleRate))
                for (index, sample) in signal.enumerated() where offset + index < samples.count {
                    samples[offset + index] += tanh(sample * place.drive) * place.level * strength
                }
            }
        }
        if let start { add(SignalSound.start(sampleRate: place.sampleRate), at: start) }
        if let par { add(SignalSound.par(sampleRate: place.sampleRate), at: par - SignalSound.swellSeconds) }
        return MonoAudio(samples: samples.map { min(max($0, -1), 1) }, timeline: run.audio.timeline)
    }

    private func check(_ audio: MonoAudio, beep: Double?, shots: [Double], live isLive: Bool = true, _ comment: Comment) {
        let detector = SignalShotDetector()
        let result = detector.pickMarkers(from: detector.analyse(audio), settings: DetectionSettings())
        var live = LiveDetector(sampleRate: audio.timeline.sampleRate), run: LiveRun?
        for first in stride(from: 0, to: audio.samples.count, by: 1_024) where isLive {
            let piece = Array(audio.samples[first..<min(first + 1_024, audio.samples.count)])
            if let update = live.append(piece) {
                run = update
                // Not even for a moment while filming.
                #expect(update.shots.count <= shots.count, comment)
            }
        }
        let rate = Double(audio.timeline.sampleRate)
        for (name, found, counted) in [
            ("afterwards", result.beep?.position, result.shots.map(\.position)), ("live", run?.beep, run?.shots ?? [])
        ] where isLive || name == "afterwards" {
            let seconds = found.map { Double($0.sampleIndex) / rate }
            #expect((seconds == nil) == (beep == nil), "\(comment) \(name)")
            if let seconds, let beep { #expect(abs(seconds - beep) < 0.006, "\(comment) \(name): \(seconds)") }
            let times = counted.map { Double($0.sampleIndex) / rate }
            #expect(times.count == shots.count, "\(comment) \(name): \(times)")
            for (time, shot) in zip(times, shots) { #expect(abs(time - shot) < 0.01, "\(comment) \(name)") }
        }
        #expect(result.otherBeeps.isEmpty, comment)
    }

    @Test(arguments: places)
    func theStartSignalIsTheBeepAndTheParSignalIsNothing(place: Place) {
        let shots = [3.6, 3.85, 4.6, 4.9]
        check(sound(shots: shots, start: 2, par: 4.4, in: place), beep: 2, shots: shots, live: place.isDifficult, "par between")
    }

    @Test func theParSignalIsNothingBeforeOrRightAfterAShotEither() {
        let shots = [3.6, 3.85, 4.6, 4.9], place = Place(level: 0.15, drive: 3, echo: 0.3, isNoisy: true)
        for par in [3.0, 5.0] {
            check(sound(shots: shots, start: 2, par: par, in: place), beep: 2, shots: shots, live: false, "par at \(par)")
        }
    }

    /// Dry fire: nothing in the sound looks like a shot, so there is nothing to compare the par signal with.
    @Test(arguments: places)
    func withoutShotsTheParSignalIsStillNoShot(place: Place) {
        check(sound(shots: [], start: 1, par: 2.5, in: place), beep: 1, shots: [], live: place.isDifficult, "dry")
        check(sound(shots: [], start: nil, par: 2.5, in: place), beep: nil, shots: [], live: false, "par alone")
    }

    @Test func aLongParTimeIsNoSecondStart() {
        check(sound(shots: [2.5], start: 0.5, par: 11, in: Place()), beep: 0.5, shots: [2.5], live: false, "long")
    }

    @Test func theSoundsStayWithinFullScaleAndEndInSilence() {
        for signal in [SignalSound.start(sampleRate: 48_000), SignalSound.par(sampleRate: 48_000)] {
            #expect(signal.allSatisfy { abs($0) <= 1 })
            #expect((signal.map(abs).max() ?? 0) > 0.8)
            #expect(abs(signal.first ?? 1) < 0.01 && abs(signal.last ?? 1) < 0.01)
        }
    }
}
