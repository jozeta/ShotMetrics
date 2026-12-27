import Testing
@testable import ShotMetricsCore

struct PlayAroundTests {
    private let around = PlayAround(before: 3, after: 2, repeats: false)

    @Test func loopsASecondOnEachSideUnlessTheUserChoosesOtherwise() {
        #expect(PlayAround.standard == PlayAround(before: 1, after: 1, repeats: true))
        #expect(PlayAround(before: .nan, after: 2, repeats: true).before == 1)
    }

    @Test func startsBeforeAndEndsAfter() {
        #expect(around.range(around: 10, in: 0...60) == 7...12)
    }

    @Test func staysInsideTheVideo() {
        #expect(around.range(around: 1, in: 0...60) == 0...3)
        #expect(around.range(around: 59, in: 0...60) == 56...60)
    }

    @Test func thereIsNothingToPlayOutsideTheVideo() {
        #expect(around.range(around: 70, in: 0...60) == nil && around.range(around: .nan, in: 0...60) == nil)
        #expect(PlayAround(before: 0, after: 0, repeats: true).range(around: 5, in: 0...60) == nil)
    }

    /// Settings can hold anything.
    @Test func unusableNumbersAreCorrected() {
        let around = PlayAround(before: -4, after: .infinity, repeats: true)
        #expect(around.before == 0 && around.after == PlayAround.standard.after)
        #expect(PlayAround(before: 999, after: 2, repeats: true).before == PlayAround.seconds.upperBound)
    }
}
