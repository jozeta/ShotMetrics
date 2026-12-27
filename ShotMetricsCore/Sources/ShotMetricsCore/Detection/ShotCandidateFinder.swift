import Accelerate

/// Finds sudden sounds and measures them.
///
/// It looks for change, not volume. Action cameras and phones turn the volume down after a loud shot, so in many
/// recordings everything is about equally loud. A shot still shows as a jump in the high tones.
struct ShotCandidateFinder {
    private let audio: MonoAudio
    private let analyser: SpectrumAnalyser
    /// Samples between two measurements, 2 ms apart.
    private let step: Int

    /// Edges of the bands of high tones, in hertz. Speech and rumble are mostly below them.
    private static let bandEdges: [Double] = [1_500, 2_200, 3_200, 4_500, 6_300, 9_000, 12_500]
    /// Edges of the bands the echo is measured in. The low ones matter here, because echoes lose their high tones.
    private static let echoBandEdges: [Double] = [150, 300, 600, 1_000] + bandEdges
    /// Bands that count. Compressed sound often lacks the highest ones, so the weakest bands are left out.
    private static let countedBands = 4
    /// Prevents digital silence from becoming minus infinity decibels.
    private static let quietestPower: Float = 1e-7
    /// Anything less sudden can't become a shot at any sensitivity.
    private static let leastSharpness: Float = 7
    /// 80 ms. The shortest time between two candidates, a little less than the fastest split that must be found.
    private static let closestDistance = 40

    init(audio: MonoAudio) {
        self.audio = audio
        analyser = SpectrumAnalyser(seconds: 0.0107, sampleRate: audio.timeline.sampleRate)
        step = max(1, audio.timeline.sampleRate / 500)
    }

    func candidates() -> [ShotCandidate] {
        let levels = measureLevels()
        guard !levels.bands.isEmpty else { return [] }
        let sharpness = (0..<levels.count).map { levels.sharpness(at: $0) }
        return peaks(in: sharpness).map { frame in
            ShotCandidate(
                position: audio.position(exactStart(near: frame)),
                sharpness: sharpness[frame],
                brightness: levels.brightness(at: frame),
                ringing: levels.ringing(at: frame),
                ringingLevel: levels.ringingLevel(at: frame),
                echo: levels.echo.map { $0.mean(frame + 30, frame + 50) },
                boom: levels.low.mean(frame + 15, frame + 40),
                boomRise: levels.low.mean(frame + 15, frame + 40) - levels.low.mean(frame - 15, frame - 3)
            )
        }
    }

    // MARK: Levels over time

    /// A level over time that gives the mean of any stretch at once, from running totals.
    private struct LevelTrack {
        private var totals: [Double] = [0]
        var count: Int { totals.count - 1 }

        mutating func append(_ level: Float) {
            totals.append((totals.last ?? 0) + Double(level))
        }

        /// The mean from `start` up to `end`, kept inside the recording.
        func mean(_ start: Int, _ end: Int) -> Float {
            let first = min(max(start, 0), max(count - 1, 0))
            let last = min(max(end, first + 1), count)
            guard last > first else { return 0 }
            return Float((totals[last] - totals[first]) / Double(last - first))
        }
    }

    private struct Levels {
        var bands: [LevelTrack]
        var echo: [LevelTrack]
        var low = LevelTrack()
        var count: Int { low.count }

        /// The jump from 6 to 26 ms before a moment, to 2 to 10 ms after it.
        func sharpness(at frame: Int) -> Float {
            strongestBands { max(0, $0.mean(frame + 1, frame + 5) - $0.mean(frame - 13, frame - 3)) }
        }

        func ringing(at frame: Int) -> Float {
            strongestBands { $0.mean(frame + 30, frame + 50) - $0.mean(frame - 13, frame - 3) }
        }

        func ringingLevel(at frame: Int) -> Float {
            strongestBands { $0.mean(frame + 30, frame + 50) }
        }

        func brightness(at frame: Int) -> Float {
            strongestBands { $0.mean(frame + 1, frame + 5) }
        }

        private func strongestBands(_ measure: (LevelTrack) -> Float) -> Float {
            let strongest = bands.map(measure).sorted(by: >).prefix(ShotCandidateFinder.countedBands)
            return strongest.reduce(0, +) / Float(strongest.count)
        }
    }

    private func measureLevels() -> Levels {
        let bandBins = bins(between: Self.bandEdges)
        let echoBins = bins(between: Self.echoBandEdges)
        guard let lowBins = analyser.bins(from: 150, to: 1_500), !audio.samples.isEmpty else {
            return Levels(bands: [], echo: [])
        }
        var levels = Levels(bands: bandBins.map { _ in LevelTrack() }, echo: echoBins.map { _ in LevelTrack() })
        var powers = [Float](repeating: 0, count: analyser.windowLength / 2)
        for center in stride(from: 0, to: audio.samples.count, by: step) {
            analyser.powers(of: audio.samples, from: center - analyser.windowLength / 2, into: &powers)
            for (index, bins) in bandBins.enumerated() {
                levels.bands[index].append(Self.decibels(powers, in: bins))
            }
            for (index, bins) in echoBins.enumerated() {
                levels.echo[index].append(Self.decibels(powers, in: bins))
            }
            levels.low.append(Self.decibels(powers, in: lowBins))
        }
        return levels
    }

    /// Bands that the recording can't contain are left out.
    private func bins(between edges: [Double]) -> [Range<Int>] {
        zip(edges, edges.dropFirst()).compactMap { analyser.bins(from: $0, to: $1) }
    }

    private static func decibels(_ powers: [Float], in bins: Range<Int>) -> Float {
        10 * log10(vDSP.mean(powers[bins]) + quietestPower)
    }

    // MARK: Peaks

    private func peaks(in sharpness: [Float]) -> [Int] {
        // The recording starting is itself a jump from silence, so the first moments don't count.
        let firstFrame = 30
        guard sharpness.count > firstFrame else { return [] }
        let tops = (firstFrame..<sharpness.count).filter { frame in
            sharpness[frame] >= Self.leastSharpness
                && sharpness[frame] >= sharpness[frame - 1]
                && (frame + 1 == sharpness.count || sharpness[frame] > sharpness[frame + 1])
        }
        // The sharpest are kept first, then anything too close to them is dropped.
        var isTaken = [Bool](repeating: false, count: sharpness.count)
        var kept: [Int] = []
        for frame in tops.sorted(by: { sharpness[$0] > sharpness[$1] }) where !isTaken[frame] {
            kept.append(frame)
            let neighbours = max(0, frame - Self.closestDistance + 1)..<min(isTaken.count, frame + Self.closestDistance)
            for neighbour in neighbours {
                isTaken[neighbour] = true
            }
        }
        return kept.sorted()
    }

    /// The first sample of the sound, looked up in the original sound around a measurement.
    private func exactStart(near frame: Int) -> Int {
        let center = frame * step
        let reach = step * 6
        let search = max(1, center - reach)..<min(audio.samples.count, center + reach)
        let before = max(1, center - reach * 3)..<max(1, center - reach)
        guard !search.isEmpty else { return center }

        // The difference between neighbouring samples brings out the crack and hides the rumble.
        func change(_ index: Int) -> Float {
            abs(audio.samples[index] - audio.samples[index - 1])
        }
        let background = before.lazy.map(change).max() ?? 0
        let peak = search.lazy.map(change).max() ?? 0
        guard peak > background else { return center }
        let threshold = background + 0.25 * (peak - background)
        return search.first { change($0) >= threshold } ?? center
    }
}
