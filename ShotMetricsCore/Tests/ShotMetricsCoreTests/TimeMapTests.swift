import SyntheticAudio
import Testing
@testable import ShotMetricsCore

struct TimeMapTests {
    private func close(_ value: Double?, _ expected: Double) -> Bool {
        value.map { abs($0 - expected) < 1e-9 } ?? false
    }

    @Test func aTrimOnlyShiftsTime() throws {
        let map = try TimeMap(trimmedTo: 2...10)
        #expect(map.outputDuration == 8)
        #expect(map.sourceTime(atOutput: 0) == 2)
        #expect(map.sourceTime(atOutput: 3) == 5)
        #expect(map.outputTime(atSource: 5) == 3)
    }

    @Test func slowMotionStretchesOnlyItsOwnRange() throws {
        // 2 s of source at quarter speed takes 8 s to play.
        let map = try TimeMap(trimmedTo: 0...10, slowRanges: [.init(source: 4...6, speed: 0.25)])
        #expect(close(map.outputDuration, 16))
        #expect(close(map.sourceTime(atOutput: 4), 4))
        #expect(close(map.sourceTime(atOutput: 8), 5))
        #expect(close(map.sourceTime(atOutput: 12), 6))
        #expect(close(map.sourceTime(atOutput: 13), 7))
        #expect(close(map.outputTime(atSource: 5), 8))
        #expect(close(map.outputTime(atSource: 7), 13))
    }

    @Test func cutPartsHaveNoOutputTime() throws {
        let map = try TimeMap(segments: [.init(source: 1...2, speed: 1), .init(source: 5...7, speed: 1)])
        #expect(map.outputDuration == 3)
        #expect(map.sourceTime(atOutput: 0.5) == 1.5)
        #expect(map.sourceTime(atOutput: 1) == 5)
        #expect(map.outputTime(atSource: 3) == nil)
        #expect(map.outputTime(atSource: 6) == 2)
    }

    @Test func timesOutsideTheResultStopAtItsEnds() throws {
        let map = try TimeMap(trimmedTo: 2...10)
        #expect(map.sourceTime(atOutput: -1) == 2)
        #expect(map.sourceTime(atOutput: 99) == 10)
        #expect(map.sourceTime(atOutput: .nan) == 2)
        #expect(map.outputTime(atSource: 1) == nil)
        #expect(map.outputTime(atSource: 11) == nil)
    }

    @Test func slowRangesAreClippedToTheTrim() throws {
        let map = try TimeMap(trimmedTo: 5...10, slowRanges: [
            .init(source: 0...1, speed: 0.5), .init(source: 4...6, speed: 0.5)
        ])
        #expect(close(map.outputDuration, 6))
    }

    @Test func rejectsRangesThatCannotBePlayed() {
        #expect(throws: TimeMap.InvalidSegments.self) { try TimeMap(segments: []) }
        #expect(throws: TimeMap.InvalidSegments.self) { try TimeMap(trimmedTo: 3...3) }
        #expect(throws: TimeMap.InvalidSegments.self) {
            try TimeMap(segments: [.init(source: 0...1, speed: 0)])
        }
        #expect(throws: TimeMap.InvalidSegments.self) {
            try TimeMap(segments: [.init(source: 0...1, speed: .infinity)])
        }
        #expect(throws: TimeMap.InvalidSegments.self) {
            try TimeMap(trimmedTo: 0...10, slowRanges: [
                .init(source: 1...4, speed: 0.5), .init(source: 3...5, speed: 0.25)
            ])
        }
    }

    @Test func goingThereAndBackGivesTheSameTime() throws {
        var random = SeededRandom(seed: 7)
        let map = try TimeMap(trimmedTo: 1...30, slowRanges: [
            .init(source: 20...25, speed: 0.5), .init(source: 3...4, speed: 0.25)
        ])
        for _ in 0..<1_000 {
            let source = Double.random(in: 1...30, using: &random)
            let output = try #require(map.outputTime(atSource: source))
            #expect(close(map.sourceTime(atOutput: output), source))
        }
    }
}
