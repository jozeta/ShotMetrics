import Foundation

/// How much the sound of a recording jumps over time, at several levels of detail, so that the waveform draws fast at any zoom.
public struct WaveformPeaks: Hashable, Sendable, Codable {
    /// Samples per value at the finest level: a third of a millisecond at 48 kHz.
    private static let finest = 16
    /// How many values become one at the next level.
    private static let step = 4

    private let timeline: AudioTimeline
    /// The largest jump in each piece, finest level first. One byte each, 3.6 MB for the longest recording.
    private let levels: [Data]
    /// The level that is passed most of the time, 0 to 1.
    private let background: Float

    public init(_ audio: MonoAudio) {
        timeline = audio.timeline
        // The square root lifts quiet sounds, which would otherwise vanish next to the shots.
        var level = Data(SuddenSound.levels(of: audio, samplesPerPiece: Self.finest).map { UInt8(($0.squareRoot() * 255).rounded()) })
        var levels = [level]
        while level.count > 1_024 {
            level = Data(stride(from: 0, to: level.count, by: Self.step).map { start in
                level[start..<min(start + Self.step, level.count)].max() ?? 0
            })
            levels.append(level)
        }
        self.levels = levels
        // Pieces of about 5 ms, as when all of a run is in view.
        let pieces = levels[min(2, levels.count - 1)].sorted()
        background = pieces.isEmpty ? 0 : Float(pieces[pieces.count / 4]) / 255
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

    // MARK: Drawing

    /// Marks where there is next to no sound don't blow up the noise. Shots can still be far weaker than those of others
    /// on the range.
    private static let leastMarkedReference: Float = 0.08
    /// Above 1, loud sounds stand out more from quiet ones.
    private static let contrast: Float = 2.2

    /// The columns stretched so that the shots use the whole height, and the background almost none. The scale is the same in
    /// all of the recording, so that nothing changes its height when the user scrolls.
    /// - Parameter shots: where the shots are marked, in seconds. They decide what is loud, rather than somebody else's shots.
    public func drawnHeights(from start: Double, to end: Double, columns: Int, shots: [Double] = []) -> [Float] {
        let reference = markedReference(shots) ?? loudest
        guard reference > 0 else { return Array(repeating: 0, count: max(columns, 0)) }
        let quiet = min(background, reference * 0.45)
        return heights(from: start, to: end, columns: columns).map { height in
            // The thinnest line there is where it is quiet, so that the middle is never broken.
            height > 0 ? min(max(pow(max(height - quiet, 0) / (reference - quiet), Self.contrast), 0.002), 1) : 0
        }
    }

    private var loudest: Float { Float(levels.last?.max() ?? 0) / 255 }

    /// Most of the marked shots are at least this loud, so they reach all the way up. `nil` without any.
    private func markedReference(_ shots: [Double]) -> Float? {
        // The loudest moment can come a little after the start.
        let tops = shots.map { heights(from: $0 - 0.02, to: $0 + 0.07, columns: 1).first ?? 0 }.filter { $0 > 0 }.sorted()
        guard !tops.isEmpty else { return nil }
        return max(tops[tops.count / 4], loudest * Self.leastMarkedReference)
    }
}
