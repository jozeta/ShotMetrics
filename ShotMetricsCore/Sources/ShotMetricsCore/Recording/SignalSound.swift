import Foundation

/// The sounds of the app's own start and par signals.
///
/// The recording hears them too, so they are made for our own detector: the start signal is what it takes for a beep,
/// and the par signal is neither a beep nor a shot to it.
public enum SignalSound {
    /// How long the par signal swells before it is at its loudest. It starts this much early, so that it is loud on time.
    public static let swellSeconds = 0.3

    /// A steady tone of half a second, which is the clearest beep there is to the detector. It starts at once, because
    /// all times are counted from there.
    public static func start(sampleRate: Int) -> [Float] {
        sound(seconds: 0.5, sampleRate: sampleRate) { _ in 2_600 } strength: { time, left in
            min(1, time / 0.003, left / 0.02)
        }
    }

    /// A warble that swells. A beep stays on its tone and a shot starts suddenly, so this is neither.
    public static func par(sampleRate: Int) -> [Float] {
        sound(seconds: swellSeconds + 0.7, sampleRate: sampleRate) { time in
            // Up and down well inside one of the bands the shots are measured in. Crossing into another is a jump there.
            2_700 - 120 * cos(2 * Double.pi * time / 0.2)
        } strength: { time, left in
            // Equally much louder every moment, 60 decibels in all. An even rise would be a jump when measured.
            let swell = min(1, time / swellSeconds)
            return (pow(1_000, swell - 1) - 0.001) / 0.999 * min(1, left / 0.05)
        }
    }

    /// - Parameters:
    ///   - frequency: at a time from the start, in hertz.
    ///   - strength: 0 to 1, from the time since the start and until the end.
    private static func sound(
        seconds: Double, sampleRate: Int, frequency: (Double) -> Double, strength: (_ time: Double, _ left: Double) -> Double
    ) -> [Float] {
        let rate = Double(sampleRate)
        var phase = 0.0
        return (0..<Int(seconds * rate)).map { index in
            let time = Double(index) / rate
            defer { phase += 2 * Double.pi * frequency(time) / rate }
            return Float(0.95 * sin(phase) * strength(time, seconds - time))
        }
    }
}
