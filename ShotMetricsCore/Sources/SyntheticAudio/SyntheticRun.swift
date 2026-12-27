import Foundation
import ShotMetricsCore

/// A made-up recording of a run, where the exact time of every sound is known.
///
/// It imitates the shape of real shots (a hard broadband start, a boom and a ringing tail), but it is not a real
/// range. Good results here do not prove that detection works on real recordings.
public struct SyntheticRun: Sendable {
    public struct Conditions: Sendable {
        /// Loudness of the steady background, 0 to 1.
        public var backgroundNoise = 0.001
        /// Low rumbling wind, 0 to 1.
        public var wind = 0.0
        /// How loud the first echo is compared with the shot. 0 means no echo.
        public var echo = 0.0
        /// Pushes shots past full scale, as real shots do in a phone microphone.
        public var overload = 1.0
        /// Quieter, duller shots from the bay next door.
        public var neighbourShots = 0
        /// Sharp clicks from gear and reloads.
        public var clicks = 0
        /// Loud, sharp noises close to the microphone, such as a magazine going in. Unlike shots they have no echo.
        public var gearNoises = 0

        public init() {}

        public static let clean = Conditions()

        public static func noisy(using random: inout SeededRandom) -> Conditions {
            var conditions = Conditions()
            conditions.backgroundNoise = .random(in: 0.002...0.01, using: &random)
            conditions.wind = .random(in: 0...0.15, using: &random)
            conditions.echo = .random(in: 0.05...0.25, using: &random)
            conditions.overload = .random(in: 1...6, using: &random)
            conditions.neighbourShots = .random(in: 0...4, using: &random)
            conditions.clicks = .random(in: 0...4, using: &random)
            return conditions
        }
    }

    public let audio: MonoAudio
    public let beepSeconds: Double?
    public let shotSeconds: [Double]

    /// - Parameter shotSeconds: counted from the start of the recording.
    public init(
        seed: UInt64,
        sampleRate: Int = 48_000,
        beepSeconds: Double? = 1,
        beepFrequency: Double = 2_300,
        shotSeconds: [Double],
        conditions: Conditions = .clean
    ) {
        var random = SeededRandom(seed: seed)
        let rate = Double(sampleRate)
        let duration = max(shotSeconds.last ?? 0, beepSeconds ?? 0) + 1.5
        var mix = [Double](repeating: 0, count: Int(duration * rate))

        Self.addNoise(conditions.backgroundNoise, to: &mix, using: &random)
        Self.addWind(conditions.wind, to: &mix, rate: rate, using: &random)
        if let beepSeconds {
            Self.addBeep(at: beepSeconds, frequency: beepFrequency, to: &mix, rate: rate)
        }
        for time in shotSeconds {
            Self.addShot(at: time, sound: ShotSound(level: 0.9 * conditions.overload, dullness: 0), to: &mix, rate: rate, using: &random)
            if conditions.echo > 0 {
                let delay = Double.random(in: 0.04...0.09, using: &random)
                let level = 0.9 * conditions.echo
                Self.addShot(at: time + delay, sound: ShotSound(level: level, dullness: 0.8), to: &mix, rate: rate, using: &random)
            }
        }

        // Disturbances keep their distance from real shots, so that each one has a clear right answer.
        let firstDisturbance = (beepSeconds ?? 0) + 0.8
        func quietMoment(using random: inout SeededRandom) -> Double? {
            guard firstDisturbance < duration - 0.4 else { return nil }
            let candidates = (0..<40).map { _ in Double.random(in: firstDisturbance...(duration - 0.4), using: &random) }
            return candidates.first { time in shotSeconds.allSatisfy { abs($0 - time) > 0.25 } }
        }
        for _ in 0..<conditions.neighbourShots {
            guard let time = quietMoment(using: &random) else { continue }
            Self.addShot(at: time, sound: ShotSound(level: 0.04, dullness: 0.9), to: &mix, rate: rate, using: &random)
        }
        for _ in 0..<conditions.clicks {
            guard let time = quietMoment(using: &random) else { continue }
            Self.addClick(at: time, level: 0.2, to: &mix, rate: rate, using: &random)
        }
        for _ in 0..<conditions.gearNoises {
            guard let time = quietMoment(using: &random) else { continue }
            Self.addGearNoise(at: time, to: &mix, rate: rate, using: &random)
        }

        audio = MonoAudio(
            samples: mix.map { Float(min(max($0, -1), 1)) },
            timeline: AudioTimeline(sampleRate: sampleRate, trackStartSeconds: 0)
        )
        self.beepSeconds = beepSeconds
        self.shotSeconds = shotSeconds
    }

    /// A run with believable splits, some of them very fast.
    public static func random(seed: UInt64, noisy: Bool, sampleRate: Int = 48_000) -> SyntheticRun {
        var random = SeededRandom(seed: seed)
        let beep = Double.random(in: 0.5...2.5, using: &random)
        var time = beep + .random(in: 0.8...2, using: &random)
        var shots = [time]
        for _ in 1..<Int.random(in: 4...16, using: &random) {
            time += Bool.random(using: &random)
                ? .random(in: 0.10...0.30, using: &random) : .random(in: 0.3...2, using: &random)
            shots.append(time)
        }
        return SyntheticRun(
            seed: seed &+ 1, sampleRate: sampleRate, beepSeconds: beep,
            beepFrequency: .random(in: 1_600...4_200, using: &random), shotSeconds: shots,
            conditions: noisy ? .noisy(using: &random) : .clean
        )
    }

    // MARK: Sounds

    private static func addNoise(_ level: Double, to mix: inout [Double], using random: inout SeededRandom) {
        for index in mix.indices {
            mix[index] += level * .random(in: -1...1, using: &random)
        }
    }

    private static func addWind(_ level: Double, to mix: inout [Double], rate: Double, using random: inout SeededRandom) {
        guard level > 0 else { return }
        // Two low-pass filters in a row leave only the rumble below about 100 Hz.
        let smoothing = 2 * Double.pi * 100 / rate
        var first = 0.0, second = 0.0
        for index in mix.indices {
            first += smoothing * (.random(in: -1...1, using: &random) - first)
            second += smoothing * (first - second)
            mix[index] += level * second * 12
        }
    }

    private static func addBeep(at time: Double, frequency: Double, to mix: inout [Double], rate: Double) {
        let start = Int((time * rate).rounded())
        for offset in 0..<Int(0.4 * rate) where start + offset < mix.count {
            let phase = 2 * Double.pi * frequency * Double(offset) / rate
            // A timer's buzzer has overtones.
            mix[start + offset] += 0.15 * sin(phase) + 0.03 * sin(3 * phase)
        }
    }

    private struct ShotSound {
        let level: Double
        /// 0 is a close, crisp shot. Towards 1 the high tones disappear, as over a distance.
        let dullness: Double
    }

    private static func addShot(
        at time: Double, sound: ShotSound, to mix: inout [Double], rate: Double,
        using random: inout SeededRandom
    ) {
        let start = Int((time * rate).rounded())
        let boomSmoothing = 2 * Double.pi * 500 / rate
        var boom = 0.0, dulled = 0.0
        for offset in 0..<Int(0.6 * rate) where start + offset < mix.count {
            let seconds = Double(offset) / rate
            let noise = Double.random(in: -1...1, using: &random)
            boom += boomSmoothing * (noise - boom)
            let crack = noise * exp(-seconds / 0.004)
            let ringing = noise * 0.12 * exp(-seconds / 0.12)
            let body = boom * 3 * exp(-seconds / 0.08)
            let shot = crack + ringing + body
            dulled += (1 - sound.dullness) * (shot - dulled)
            mix[start + offset] += sound.level * dulled
        }
    }

    private static func addGearNoise(
        at time: Double, to mix: inout [Double], rate: Double, using random: inout SeededRandom
    ) {
        let start = Int((time * rate).rounded())
        for offset in 0..<Int(0.3 * rate) where start + offset < mix.count {
            let seconds = Double(offset) / rate
            mix[start + offset] += 0.9 * .random(in: -1...1, using: &random) * exp(-seconds / 0.02)
        }
    }

    private static func addClick(
        at time: Double, level: Double, to mix: inout [Double], rate: Double, using random: inout SeededRandom
    ) {
        let start = Int((time * rate).rounded())
        for offset in 0..<Int(0.02 * rate) where start + offset < mix.count {
            mix[start + offset] += level * .random(in: -1...1, using: &random) * exp(-Double(offset) / rate / 0.002)
        }
    }
}
