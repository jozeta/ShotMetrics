import Foundation
import SyntheticAudio
import Testing
@testable import ShotMetricsCore

struct WaveformPeaksTests {
    /// Silence with one full-strength sample at 0.5 s and a weak one at 0.75 s.
    private let peaks: WaveformPeaks = {
        var samples = [Float](repeating: 0, count: 48_000)
        samples[24_000] = -1
        samples[36_000] = 0.25
        return WaveformPeaks(MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0.1)))
    }()

    @Test(arguments: [10, 100, 1_000, 3_000])
    func aSingleSampleShowsAtEveryZoomLevel(columns: Int) {
        let heights = peaks.heights(from: 0.1, to: 1.1, columns: columns)
        #expect(heights.count == columns)
        let top = heights.max() ?? 0
        #expect(top > 0.5)
        #expect(abs(heights.firstIndex(of: top)! - columns / 2) <= 1)
        #expect(heights[columns / 4] == 0)
    }

    @Test func showsMillisecondsApart() throws {
        let heights = peaks.heights(from: 0.595, to: 0.605, columns: 10)
        #expect(heights[5] == heights.max() && heights[..<5].allSatisfy { $0 == 0 })
    }

    /// Quiet sounds are drawn taller than they are, or only the shots would be visible.
    @Test func quietSoundsAreVisible() {
        let quiet = peaks.heights(from: 0.8, to: 0.9, columns: 10).max() ?? 0
        let loud = peaks.heights(from: 0.55, to: 0.65, columns: 10).max() ?? 0
        #expect(abs(quiet / loud - 0.5) < 0.01)
    }

    @Test func thereIsNothingOutsideTheRecording() {
        #expect(peaks.heights(from: -5, to: 0, columns: 4) == [0, 0, 0, 0])
        #expect(peaks.heights(from: 2, to: 1e300, columns: 4) == [0, 0, 0, 0])
        #expect(peaks.heights(from: 0, to: 0, columns: 4) == [0, 0, 0, 0])
        #expect(peaks.heights(from: 0, to: 1, columns: 0).isEmpty)
        #expect(peaks.heights(from: .nan, to: 1, columns: 2) == [0, 0])
    }

    /// Damaged files can hold numbers that aren't numbers.
    @Test(arguments: [Float.nan, .infinity, -.infinity, .greatestFiniteMagnitude])
    func survivesDamagedSound(value: Float) {
        var samples = [Float](repeating: 0, count: 48_000)
        samples[10_000] = value
        samples[24_000] = 0.5
        let peaks = WaveformPeaks(MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)))
        // What comes after it is still right.
        #expect(peaks.heights(from: 0.45, to: 0.55, columns: 100).firstIndex { $0 > 0.4 } == 50)
    }

    @Test func survivesBeingSaved() throws {
        let copy = try PropertyListDecoder().decode(WaveformPeaks.self, from: PropertyListEncoder().encode(peaks))
        #expect(copy == peaks)
    }
}

/// As an action camera records a range: it turns the volume down after every shot, so that the background is almost
/// as loud as the shots.
struct LevelledWaveformTests {
    private static let shots = [1.0, 1.25, 2.0, 2.4, 3.1]

    private let peaks: WaveformPeaks = {
        var random = SeededRandom(seed: 7)
        var rumble: Float = 0
        // Mostly low tones, as wind and rooms are.
        var samples = (0..<192_000).map { _ in
            rumble += 0.08 * (Float.random(in: -1...1, using: &random) - rumble)
            return min(max(rumble * 4.5, -0.85), 0.85)
        }
        for shot in shots {
            for index in 0..<4_800 {
                let crack = Float.random(in: -1...1, using: &random) * exp(-Float(index) / 900)
                samples[Int(shot * 48_000) + index] = min(max(samples[Int(shot * 48_000) + index] * 0.4 + crack, -1), 1)
            }
        }
        return WaveformPeaks(MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)))
    }()

    /// - Returns: the tops of the shots, and everything that isn't close to one.
    private func parts(from start: Double, to end: Double, areMarked: Bool = true) -> (shots: [Float], rest: [Float]) {
        let heights = peaks.drawnHeights(from: start, to: end, columns: 390, shots: areMarked ? Self.shots : [])
        let times = heights.indices.map { start + (Double($0) + 0.5) * (end - start) / 390 }
        func isNear(_ time: Double, _ shot: Double) -> Bool { time > shot - 0.012 && time < shot + 0.1 }
        let tops = Self.shots.filter { $0 > start && $0 < end }.map { shot in
            zip(times, heights).filter { isNear($0.0, shot) }.map(\.1).max() ?? 0
        }
        return (tops, zip(times, heights).filter { time, _ in !Self.shots.contains { isNear(time, $0) } }.map(\.1))
    }

    @Test(arguments: [(0.5, 3.5), (0.9, 1.9), (1.9, 2.2)])
    func shotsStandOutFromALoudBackground(from: Double, upTo: Double) {
        let (shots, rest) = parts(from: from, to: upTo)
        #expect(shots.allSatisfy { $0 > 0.8 })
        #expect((rest.max() ?? 1) < 0.3)
        // Also when they haven't been found, so that they can be added by hand.
        let unmarked = parts(from: from, to: upTo, areMarked: false)
        #expect((unmarked.shots.min() ?? 0) > (unmarked.rest.max() ?? 1) + 0.25)
    }

    /// Others on the range may be closer to the microphone. The marked shots are the ones the user looks for.
    @Test func theMarkedShotsSetTheScale() throws {
        var random = SeededRandom(seed: 3)
        var samples = (0..<192_000).map { _ in Float.random(in: -0.002...0.002, using: &random) }
        for (start, level) in [(48_000, Float(0.05)), (96_000, 0.03), (144_000, 1)] {
            for index in 0..<2_400 { samples[start + index] = level * Float.random(in: -1...1, using: &random) * exp(-Float(index) / 600) }
        }
        let peaks = WaveformPeaks(MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)))
        func tops(_ marked: [Double]) -> [Float] {
            let heights = peaks.drawnHeights(from: 0, to: 4, columns: 400, shots: marked)
            return [heights[98..<106], heights[198..<206], heights[298..<306], heights[140..<190]].map { $0.max() ?? 0 }
        }
        #expect(tops([])[0] < 0.3)
        let marked = tops([1, 2])
        #expect(marked[0] > 0.9 && marked[1] > 0.9 && marked[2] == 1 && marked[3] < 0.2)
        // Marks where there is no sound don't blow up the noise.
        #expect(tops([1.5, 1.7])[3] < 0.3 && tops([.nan, 99])[0] < 0.3)
    }

    /// The user has to see that there is sound, also where nothing happens.
    @Test func theBackgroundIsStillThere() {
        #expect(parts(from: 0.5, to: 3.5).rest.allSatisfy { $0 > 0 })
    }

    /// The line of its marker would cover a shot that is a single column wide.
    @Test func aShotCanBeSeenBesideItsMarker() throws {
        var samples = [Float](repeating: 0, count: 288_000)
        for index in 0..<200 { samples[144_000 + index] = index.isMultiple(of: 2) ? 0.8 : -0.8 }
        let click = WaveformPeaks(MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)))
        let heights = click.drawnHeights(from: 0, to: 6, columns: 390)
        let top = try #require(heights.firstIndex { $0 > 0.9 })
        #expect(heights[top - 1] < 0.01 && heights[top + 2] > 0.25 && heights[top + 10] < 0.02)
        #expect(zip(heights[top...], heights[(top + 1)...]).allSatisfy { $0 >= $1 })
    }

    /// Markers are placed by looking at the picture.
    @Test func aShotStartsWhereItStarts() throws {
        let heights = peaks.drawnHeights(from: 1.97, to: 2.03, columns: 200)
        let first = try #require(heights.firstIndex { $0 > 0.4 })
        #expect(abs(first - 100) <= 3)
    }
}

/// Background noise at 0.04, a shot of 0.5 at 1 s and a weaker one of 0.3 at 3 s, in a recording that isn't loud.
struct DrawnWaveformTests {
    private let peaks: WaveformPeaks = {
        var samples = (0..<192_000).map { $0.isMultiple(of: 2) ? Float(0.04) : -0.04 }
        for (start, level) in [(48_000, Float(0.5)), (144_000, 0.3)] {
            for index in 0..<4_800 { samples[start + index] *= level / 0.04 * (1 - Float(index) / 4_800) }
        }
        return WaveformPeaks(MonoAudio(samples: samples, timeline: AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)))
    }()

    @Test(arguments: [(0.0, 4.0), (0.8, 1.3), (0.99, 1.02)])
    func theLoudestSoundUsesTheWholeHeight(from: Double, upTo: Double) throws {
        #expect(try #require(peaks.drawnHeights(from: from, to: upTo, columns: 390).max()) > 0.98)
    }

    @Test func aWeakerShotIsLower() {
        let height = peaks.drawnHeights(from: 0, to: 4, columns: 400)[300..<305].max() ?? 0
        #expect(height > 0.3 && height < 0.8)
    }

    @Test func theBackgroundStaysLowBesideAShot() {
        let heights = peaks.drawnHeights(from: 0.8, to: 1.3, columns: 390)
        #expect(heights[..<140].allSatisfy { $0 < 0.05 })
    }

    /// As in the strip for trimming. What lies outside the recording says nothing about how quiet it is.
    @Test func theBackgroundStaysLowWithAllOfTheRecordingInView() {
        let heights = peaks.drawnHeights(from: 0, to: 4, columns: 400)
        #expect(heights[10..<90].allSatisfy { $0 < 0.02 })
    }

    /// Otherwise the noise between two shots would look like shots.
    @Test func noiseOnItsOwnIsNotBlownUp() throws {
        #expect(try #require(peaks.drawnHeights(from: 1.9, to: 2.1, columns: 390).max()) < 0.35)
    }

    /// The user compares heights while scrolling, so they never depend on what else is in view.
    @Test(arguments: [[], [1.0], [1.0, 3.0]])
    func scrollingNeverChangesAHeight(shots: [Double]) {
        // Whole columns apart, so that each one covers the same moment.
        let column = 0.01, all = peaks.drawnHeights(from: 0, to: 4, columns: 400, shots: shots)
        for start in stride(from: 0, through: 300, by: 7) {
            let part = peaks.drawnHeights(from: Double(start) * column, to: Double(start + 100) * column, columns: 100, shots: shots)
            #expect(zip(part, all[start...]).allSatisfy { abs($0 - $1) < 0.02 }, "from column \(start)")
        }
    }

    @Test func silenceIsFlat() {
        let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        let silent = WaveformPeaks(MonoAudio(samples: .init(repeating: 0, count: 9_600), timeline: timeline))
        #expect(silent.drawnHeights(from: 0, to: 0.2, columns: 50).allSatisfy { $0 == 0 })
        #expect(peaks.drawnHeights(from: .nan, to: 1, columns: 3) == [0, 0, 0] && peaks.drawnHeights(from: 0, to: 1, columns: 0).isEmpty)
    }
}
