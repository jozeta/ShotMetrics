import Foundation

/// How loud a recording is over time, at several levels of detail, so that the waveform draws fast at any zoom.
public struct WaveformPeaks: Hashable, Sendable, Codable {
    /// Samples per value at the finest level: a third of a millisecond at 48 kHz.
    private static let finest = 16
    /// How many values become one at the next level.
    private static let step = 4

    private let timeline: AudioTimeline
    /// The loudest sample in each piece, finest level first. One byte each, 3.6 MB for the longest recording.
    private let levels: [Data]

    public init(_ audio: MonoAudio) {
        timeline = audio.timeline
        var level = Data(capacity: audio.samples.count / Self.finest + 1)
        audio.samples.withUnsafeBufferPointer { samples in
            for start in stride(from: 0, to: samples.count, by: Self.finest) {
                var loudest: Float = 0
                for index in start..<min(start + Self.finest, samples.count) {
                    loudest = max(loudest, abs(samples[index]))
                }
                // The square root lifts quiet sounds, which would otherwise vanish next to the shots.
                level.append(UInt8((min(loudest, 1).squareRoot() * 255).rounded()))
            }
        }
        var levels = [level]
        while level.count > 1_024 {
            level = Data(stride(from: 0, to: level.count, by: Self.step).map { start in
                level[start..<min(start + Self.step, level.count)].max() ?? 0
            })
            levels.append(level)
        }
        self.levels = levels
    }

    /// The height of each column of a drawing, 0 to 1.
    ///
    /// - Parameters:
    ///   - start: seconds on the asset timeline. May lie outside the recording.
    public func heights(from start: Double, to end: Double, columns: Int) -> [Float] {
        guard columns > 0 else { return [] }
        guard start.isFinite, end.isFinite, start < end else { return Array(repeating: 0, count: columns) }
        let valuesPerSecond = Double(timeline.sampleRate) / Double(Self.finest)
        let first = (start - timeline.trackStartSeconds) * valuesPerSecond
        let perColumn = (end - start) * valuesPerSecond / Double(columns)

        // The coarsest level that still has at least one value per column.
        var level = 0, scale = 1.0
        while level + 1 < levels.count, scale * Double(Self.step) <= perColumn {
            level += 1
            scale *= Double(Self.step)
        }
        let values = levels[level]
        return (0..<columns).map { column in
            let from = (first + Double(column) * perColumn) / scale
            let upTo = (first + Double(column + 1) * perColumn) / scale
            // Compared before converting, because a huge number would crash the conversion.
            guard upTo > 0, from < Double(values.count) else { return 0 }
            let low = Int(max(from, 0))
            let high = min(max(Int(min(upTo, Double(values.count)).rounded(.up)), low + 1), values.count)
            var loudest: UInt8 = 0
            for index in low..<high { loudest = max(loudest, values[index]) }
            return Float(loudest) / 255
        }
    }
}
