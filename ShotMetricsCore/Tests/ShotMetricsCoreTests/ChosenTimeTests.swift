import Foundation
import Testing
@testable import ShotMetricsCore

/// Elements that come when the user has said, in videos where parts are left out and in comparisons.
struct ChosenTimeTests {
    private func element(_ kind: OverlayElement.Kind = .disqualified, start: Double?, shown: Double? = nil) -> OverlayElement {
        var element = OverlayElement.new(kind)
        element.startSeconds = start
        element.shownSeconds = shown
        return element
    }

    private func item(_ element: OverlayElement, at seconds: Double, keeping parts: [ClosedRange<Double>]) -> OverlayScene.Item? {
        var run = makeRun(scores: [.alpha, .charlie, .alpha])
        run.follow(parts)
        return OverlayScene(at: seconds, run: run, template: OverlayTemplate(name: "", elements: [element]), aspect: .tall).items.first
    }

    @Test func aPlaceThatIsLeftOutBecomesTheNextThatIsShown() {
        let parts = [3.5...5.5, 10...13.0]
        #expect(item(element(start: 6), at: 5.4, keeping: parts) == nil && item(element(start: 6), at: 10.5, keeping: parts)?.opacity == 1)
        // Before the video starts.
        #expect(item(element(start: 1, shown: 2), at: 4.5, keeping: parts)?.opacity == 1)
        #expect(item(element(start: 1, shown: 2), at: 10.6, keeping: parts) == nil)
    }

    /// What is left out isn't a part of how long it is shown.
    @Test func theLengthIsCountedInWhatIsShown() {
        let parts = [3.5...5.5, 10...13.0], sign = element(start: 5, shown: 2)
        #expect(item(sign, at: 5.45, keeping: parts) != nil && item(sign, at: 11.4, keeping: parts) != nil)
        #expect(item(sign, at: 11.6, keeping: parts) == nil)
    }

    /// The hit factor is always right before it goes.
    @Test func theCountEndsAlsoWhenSomethingIsLeftOut() {
        var factor = element(.hitFactor, start: 5, shown: 2)
        factor.resultLook = OverlayResultLook(countsUp: true)
        guard case .text(let lines)? = item(factor, at: 11.3, keeping: [3.5...5.5, 10...13.0])?.content else {
            Issue.record("not shown")
            return
        }
        #expect(lines.contains { $0.pieces.map(\.text).joined().contains("1,1607") })
    }

    /// The end of the video, or a design whose video was made shorter afterwards.
    @Test(arguments: [13, 40.0]) func itIsNeverTooLateToBeSeen(start: Double) {
        #expect(item(element(start: start), at: 12.95, keeping: [0...13.0])?.opacity == 1)
        #expect(item(element(start: start), at: 12.4, keeping: [0...13.0]) == nil)
    }

    // MARK: Two runs

    /// The first starts 1 s into the comparison, and has a shot after the part that is used.
    private let runs = ComparedRuns(
        first: comparedRun(comparedDocument([1.5, 5]), label: "Kim"),
        second: comparedRun(comparedDocument([1.6, 1.95], beepAt: 5), label: "Robin"),
        timeline: ComparisonTimeline(clips: .init(first: 0...2.6, second: 3...9), sync: .init(first: 1, second: 5), offset: 0),
        gaps: ShotGaps()
    )

    private func item(_ element: OverlayElement, _ side: RunSide, at seconds: Double, in other: ComparedRuns? = nil) -> OverlayScene.Item? {
        var element = element
        element.side = side
        let template = OverlayTemplate(name: "", elements: [element])
        return OverlayScene(at: seconds, runs: other ?? runs, template: template, aspect: .wide).items.first
    }

    /// Also when it changes run, before the run's picture moves, and after it has stopped.
    @Test(arguments: RunSide.allCases, [0.5, 2, 4.5]) func aComparisonHasATimeOfItsOwn(side: RunSide, start: Double) {
        let sign = element(start: start, shown: 1)
        #expect(item(sign, side, at: start - 0.05) == nil && item(sign, side, at: start + 1.05) == nil)
        let there = item(sign, side, at: start + 0.5)
        #expect(there?.opacity == 1 && there?.scale == 1)
    }

    /// The runs come with the trim of their own recordings, but the video is the comparison.
    @Test func afterTheLastShotIsTimedInTheComparison() {
        var one = comparedRun(comparedDocument([1.5, 5]), label: "Kim")
        var other = comparedRun(comparedDocument([1.6, 9], beepAt: 1), label: "Robin")
        one.follow([0...6.0])
        other.follow([0...12.0])
        let both = ComparedRuns(
            first: one, second: other,
            timeline: ComparisonTimeline(clips: .init(first: 0...6, second: 0...12), sync: .init(first: 1, second: 1), offset: 0),
            gaps: ShotGaps()
        )
        #expect(both.first.shownLength(from: 7, to: 12) == 5 && both.first.endSeconds == 12)
        // 2 s after the last shot is left out, so it comes in the next part.
        let short = both.showing([4...6.0, 9...11.0]), sign = element(start: nil, shown: 1.5)
        #expect(item(sign, .first, at: 5.9, in: short) == nil && item(sign, .first, at: 9.8, in: short)?.opacity == 1)
    }

    @Test func aComparisonLeavesOutPartsToo() {
        let short = runs.showing([0...1, 3...5.0]), sign = element(start: 2, shown: 1)
        #expect(item(sign, .first, at: 0.9, in: short) == nil && item(sign, .second, at: 0.9, in: short) == nil)
        #expect(item(sign, .first, at: 3.5, in: short)?.opacity == 1 && item(sign, .second, at: 4.1, in: short) == nil)
    }
}
