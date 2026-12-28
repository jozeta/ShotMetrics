import Foundation
import Testing
@testable import ShotMetricsCore

/// The made-up run ends 11.20 s after its beep, at 12.2 s in the video. Two A and a C are 13 points as Minor.
struct HitFactorOverlayTests {
    private let run = makeRun(scores: [.alpha, .charlie, .alpha])

    private func element(_ look: OverlayResultLook = OverlayResultLook(), delay: Double = 0) -> OverlayElement {
        var element = OverlayElement(kind: .hitFactor, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.resultLook = look
        element.endDelay = delay
        return element
    }

    private func item(_ element: OverlayElement, at seconds: Double, in other: OverlayRun? = nil) -> OverlayScene.Item? {
        OverlayScene(at: seconds, run: other ?? run, template: OverlayTemplate(name: "", elements: [element]), aspect: .tall).items.first
    }

    /// What only takes up room is written as underscores.
    private func rows(_ item: OverlayScene.Item?) -> [String] {
        guard case .text(let lines)? = item?.content else { return [] }
        return lines.map { $0.pieces.map { $0.isHidden ? String(repeating: "_", count: $0.text.count) : $0.text }.joined() }
    }

    /// Designs from before there was anything to choose.
    @Test func looksAsBeforeUntilSomethingIsChosen() throws {
        let old = OverlayElement(kind: .hitFactor, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        #expect(item(old, at: 12.19) == nil && rows(item(old, at: 12.2)) == ["HF 1,1607"])
        #expect(item(old, at: 12.2)?.opacity == 1 && item(old, at: 12.2)?.scale == 1)
        let saved = try #require(String(bytes: JSONEncoder().encode(old), encoding: .utf8))
        #expect(!saved.contains("esultLook") && !saved.contains("elay"))
    }

    @Test func tellsWhatIsChosen() {
        #expect(rows(item(element(.init(label: .none)), at: 13)) == ["1,1607"])
        #expect(rows(item(element(.init(label: .above, hasTwoDecimals: true)), at: 13)) == ["Hit factor", "1,16"])
        let all = item(element(.init(label: .above, hasPoints: true, hasHits: true)), at: 13)
        #expect(rows(all) == ["Hit factor", "1,1607", "13 points in 11,20 s", "A 2  C 1  D 0  M 0"])
        guard case .text(let lines)? = all?.content else { Issue.record("no text"); return }
        // The number is what the eye should find.
        #expect(lines[1].size == 1 && [0, 2, 3].allSatisfy { lines[$0].size < 0.5 })
    }

    @Test func comesWhenItIsToldTo() {
        #expect(item(element(delay: 1.5), at: 13.69) == nil && item(element(delay: 1.5), at: 13.71) != nil)
        var fading = element(delay: 1.5)
        fading.animation = .fade
        #expect((item(fading, at: 13.75)?.opacity ?? 1) < 0.5 && item(fading, at: 14)?.opacity == 1)
        // It has a time of its own.
        fading.showing = .untilBeep
        #expect(item(fading, at: 14) != nil)
        // From a damaged file.
        #expect(element(delay: -4).endDelay == 0 && element(delay: 1e9).endDelay == OverlayElement.endDelays.upperBound)
    }

    @Test func countsUpToExactlyTheResult() {
        let counting = element(.init(countsUp: true), delay: 1)
        #expect(rows(item(counting, at: 13.2)) == ["HF 0,0000"])
        let values = stride(from: 13.2, through: 14.3, by: 0.1).compactMap {
            rows(item(counting, at: $0)).first.flatMap { Double($0.dropFirst(3).replacing(",", with: ".")) }
        }
        #expect(values.count >= 11 && values == values.sorted() && values.last == 1.1607 && values[4] < 1.16)
        #expect(rows(item(counting, at: 60)) == ["HF 1,1607"])
    }

    /// A video must never end on a number that is still on its way.
    @Test func theResultIsReachedBeforeTheVideoEnds() {
        for (end, delay) in [(13.2, 0.5), (12.9, 0.5), (13.8, 1), (12.3, 0)] {
            var short = run
            short.endSeconds = end
            let counting = element(.init(countsUp: true), delay: delay)
            #expect(rows(item(counting, at: end - 0.05, in: short)) == ["HF 1,1607"], "\(end)")
            #expect(rows(item(counting, at: max(end - 0.4, 12.2 + delay), in: short)) == ["HF 1,1607"], "\(end)")
        }
        var long = run
        long.endSeconds = 20
        #expect(rows(item(element(.init(countsUp: true)), at: 12.2, in: long)) == ["HF 0,0000"])
    }

    /// Chosen before the hit factor had a time of its own.
    @Test func aSavedBriefOneIsStillBrief() {
        var old = element()
        old.showing = .afterShot(seconds: 1.5)
        #expect(rows(item(old, at: 13.6)) == ["HF 1,1607"] && item(old, at: 13.8) == nil)
        // And has counted all the way before it goes.
        for seconds in [0.5, 1, 1.2] {
            old.showing = .afterShot(seconds: seconds)
            old.resultLook.countsUp = true
            old.endDelay = 2
            #expect(rows(item(old, at: 12.2 + seconds - 0.05)) == ["HF 1,1607"], "\(seconds)")
        }
    }

    /// The animation belongs to when it comes, not to the shot before.
    @Test(arguments: [OverlayElement.Kind.summary, .hitFactor])
    func whatWaitsIsAnimatedWhenItComes(kind: OverlayElement.Kind) {
        var waiting = OverlayElement.new(kind)
        waiting.animation = .pop
        waiting.runsWithEveryShot = true
        waiting.endDelay = 1
        #expect((item(waiting, at: 13.21)?.scale ?? 0) > 1.2)
    }

    @Test func aPictureOfADesignHasWhatWaits() {
        let design = OverlayTemplate(name: "", elements: [.new(.hitFactor), .new(.disqualified), .new(.summary)]).withoutWaiting
        let scene = OverlayScene(at: 12.25, run: run, template: design, aspect: .tall)
        #expect(scene.items.count == 3 && scene.items.allSatisfy { $0.scale == 1 && $0.opacity == 1 })
        #expect(rows(scene.items.first).contains("1,1607"))
    }

    @Test func aRunWithoutAllScoresHasNone() {
        #expect(item(element(.init(label: .above, hasPoints: true)), at: 13, in: makeRun()) == nil)
    }

    @Test func aNewOneIsAResultToShow() throws {
        let new = OverlayElement.new(.hitFactor)
        #expect(new.resultLook.label == .above && new.resultLook.hasPoints && new.resultLook.countsUp && new.animation != .none)
        #expect(new.duplicated().resultLook == new.resultLook && new.duplicated().endDelay == new.endDelay)
        #expect(try JSONDecoder().decode(OverlayElement.self, from: JSONEncoder().encode(new)) == new)
    }

    @Test(arguments: [OverlayElement.Kind.hitFactor, .disqualified])
    func comesTwoSecondsAfterTheLastShotUnlessTheVideoEnds(kind: OverlayElement.Kind) {
        let new = OverlayElement.new(kind)
        #expect(new.endDelay == 2 && item(new, at: 14.1) == nil && item(new, at: 14.3) != nil)
        // Fitted to the run, the video ends 2 s after the last shot. Highlights can end sooner.
        for end in [14.2, 13.2, 12.5] {
            var short = run
            short.endSeconds = end
            #expect(item(new, at: 12.15, in: short) == nil && item(new, at: 12.25, in: short) != nil, "\(end)")
        }
        var longer = run
        longer.endSeconds = 15.2
        #expect(item(new, at: 13.1, in: longer) == nil && item(new, at: 13.3, in: longer) != nil)
    }

    /// The scores are known all the time, so it can be told before the run is over.
    @Test func canBeShownAtAChosenTimeForAWhile() {
        var chosen = element(.init(hasHits: true, countsUp: true))
        chosen.startSeconds = 5
        chosen.shownSeconds = 2
        #expect(item(chosen, at: 4.9) == nil && item(chosen, at: 7.1) == nil)
        #expect(rows(item(chosen, at: 5)) == ["HF 0,0000", "A 2  C 1  D 0  M 0"])
        #expect(rows(item(chosen, at: 6.6)).first == "HF 1,1607")
        chosen.shownSeconds = 1
        #expect(rows(item(chosen, at: 5.95)).first == "HF 1,1607")
        chosen.startSeconds = nil
        #expect(item(chosen, at: 13) != nil && item(chosen, at: 13.3) == nil)
    }

    @Test func theSummaryCanWaitToo() {
        var summary = OverlayElement.new(.summary)
        summary.endDelay = 2
        #expect(item(summary, at: 14.1) == nil && item(summary, at: 14.3) != nil)
    }
}
