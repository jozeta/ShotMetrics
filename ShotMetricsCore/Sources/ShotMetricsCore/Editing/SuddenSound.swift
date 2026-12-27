import Accelerate
import Foundation

/// How much the sound jumps at every moment, for the waveform.
///
/// Action cameras and phones turn the volume down after a loud shot, so the plain sound is about equally loud all the
/// way through. A shot still jumps out of what was heard just before it, and most clearly in the high tones.
enum SuddenSound {
    /// Only tones above this count, in hertz. Wind, voices and rumble are mostly below it.
    private static let lowestTone = 3_500.0
    /// What was heard just before, in seconds back from the moment.
    private static let before = (from: 0.026, upTo: 0.003)
    /// Steady noise peaks at about this many times its average level.
    private static let noisePeak: Float = 3
    /// How much is left of a sound that doesn't jump. Shows that there is sound without hiding the shots.
    private static let trace: Float = 0.1
    /// A jump fades out over this many seconds, so that it can be seen beside the line of its marker.
    private static let fade = 0.03

    /// - Returns: the largest jump in each piece of this many samples, 0 to 1.
    static func levels(of audio: MonoAudio, samplesPerPiece length: Int) -> [Float] {
        let high = highTones(of: usable(audio.samples), sampleRate: Double(audio.timeline.sampleRate))
        let piecesPerSecond = Double(audio.timeline.sampleRate) / Double(length)
        let farthest = max(2, Int(before.from * piecesPerSecond)), closest = max(1, Int(before.upTo * piecesPerSecond))

        // Running totals give the mean power of any stretch at once.
        var totals = [0.0]
        totals.reserveCapacity(audio.samples.count / length + 2)
        var levels: [Float] = [], fading: Float = 0
        let kept = Float(exp(-1 / (fade * piecesPerSecond)))
        levels.reserveCapacity(audio.samples.count / length + 1)
        high.withUnsafeBufferPointer { high in
            for (index, start) in stride(from: 0, to: high.count, by: length).enumerated() {
                let piece = high[start..<min(start + length, high.count)]
                let sound = vDSP.maximumMagnitude(piece)
                totals.append((totals.last ?? 0) + Double(vDSP.meanSquare(piece)))
                var level = trace * sound
                // The recording starting is itself a jump from silence, so the first moments don't count.
                if index >= farthest {
                    let power = (totals[index - closest] - totals[index - farthest]) / Double(farthest - closest)
                    level = max(level, sound - noisePeak * Float(max(power, 0).squareRoot()))
                }
                fading = max(min(level, 1), fading * kept)
                levels.append(fading)
            }
        }
        return levels
    }

    /// Damaged files can hold numbers that aren't numbers, and one of them would spoil everything after it in the filter.
    private static func usable(_ samples: [Float]) -> [Float] {
        let isWhole = samples.isEmpty || vDSP.maximumMagnitude(samples) <= 2 && vDSP.sum(samples).isFinite
        return isWhole ? samples : samples.map { $0.isFinite ? min(max($0, -1), 1) : 0 }
    }

    /// Two gentle filters after each other, which together leave next to nothing of the low tones.
    private static func highTones(of samples: [Float], sampleRate: Double) -> [Float] {
        // A slow recording has no tones as high as that.
        let angle = 2 * Double.pi * min(lowestTone, sampleRate * 0.2) / sampleRate
        let width = sin(angle) / 2.0.squareRoot(), scale = 1 + width
        let section = [
            (1 + cos(angle)) / 2 / scale, -(1 + cos(angle)) / scale, (1 + cos(angle)) / 2 / scale,
            -2 * cos(angle) / scale, (1 - width) / scale
        ]
        guard !samples.isEmpty, var filter = vDSP.Biquad(
            coefficients: section + section, channelCount: 1, sectionCount: 2, ofType: Float.self
        ) else { return samples }
        return filter.apply(input: samples)
    }
}
