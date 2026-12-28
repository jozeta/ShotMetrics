import Foundation
import Testing
@testable import ShotMetricsCore

/// A beep at 1 s and shots 1.50, 1.75 and 11.20 s after it, scored A, C and unscored.
func makeRun(
    scores: [ShotScore?] = [.alpha, .charlie, nil], beep: Bool = true, decimalSeparator: String = ","
) -> OverlayRun {
    let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
    var document = SessionDocument()
    document.audio = timeline
    var track = MarkerTrack()
    if beep { track.setBeep(at: timeline.position(atAssetSeconds: 1)) }
    for (seconds, score) in zip([2.5, 2.75, 12.2], scores) {
        let id = track.addShot(at: timeline.position(atAssetSeconds: seconds))
        track.setScore(score, for: id)
    }
    document.markers = track
    return OverlayRun(
        document: document, names: .init(shooter: "Kim", drill: "El Presidente", date: "2026-12-27"),
        division: .production, decimalSeparator: decimalSeparator
    )
}

/// Scoring is off until it is turned on.
func scored(_ elements: [OverlayElement]) -> OverlayTemplate {
    OverlayTemplate(name: "", elements: elements.map { element in
        var element = element
        element.hasScore = true
        return element
    })
}

private func text(
    _ kind: OverlayElement.Kind, at seconds: Double, in run: OverlayRun = makeRun(), showsScores: Bool = true
) -> String? {
    var element = OverlayElement(kind: kind, placement: .init(x: 0.5, y: 0.5, size: 0.1))
    element.text = "Hello"
    element.hasScore = showsScores
    let template = OverlayTemplate(name: "", elements: [element])
    let scene = OverlayScene(at: seconds, run: run, template: template, aspect: .tall)
    guard case .text(let lines)? = scene.items.first?.content else { return nil }
    // What only takes up room is written as underscores.
    return lines.map { line in
        line.pieces.map { $0.isHidden ? String(repeating: "_", count: $0.text.count) : $0.text }.joined()
    }.joined(separator: "\n")
}

struct OverlaySceneTests {
    @Test(arguments: [(0.0, "_0,00"), (1.0, "_0,00"), (2.0, "_1,00"), (2.5, "_1,50"), (12.2, "11,20"), (99, "11,20")])
    func theClockRunsFromTheBeepToTheLastShot(seconds: Double, expected: String) {
        #expect(text(.clock, at: seconds) == expected)
    }

    @Test func numbersFollowTheShots() {
        #expect(text(.shotNumber, at: 2.4) == nil)
        #expect(text(.shotNumber, at: 2.5) == "1")
        #expect(text(.shotNumber, at: 3) == "2")
        #expect(text(.split, at: 2.6) == "1,50  A")
        #expect(text(.split, at: 2.75) == "0,25  C")
        #expect(text(.split, at: 20) == "9,45")
        #expect(text(.firstShot, at: 2.4) == nil)
        #expect(text(.firstShot, at: 20) == "1,50")
    }

    /// The list keeps its size from the start, so that it doesn't jump around.
    @Test func theSplitListFillsUp() {
        #expect(text(.splitList, at: 0) == "__________\n__________\n__________")
        #expect(text(.splitList, at: 2.8) == "1  1,50  A\n2  0,25  C\n__________")
        #expect(text(.splitList, at: 20) == "1  1,50  A\n2  0,25  C\n3  9,45  _")
    }

    @Test func aLongSplitListShowsTheLatest() throws {
        var element = OverlayElement(kind: .splitList, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.maximumLines = 2
        let scene = OverlayScene(
            at: 20, run: makeRun(), template: scored([element]), aspect: .tall
        )
        guard case .text(let lines)? = scene.items.first?.content else { throw CancellationError() }
        #expect(lines.map { $0.pieces.filter { !$0.isHidden }.map(\.text).joined() } == ["2  0,25  C", "3  9,45  "])
    }

    @Test func scoresFollowTheShots() {
        #expect(text(.lastScore, at: 2.6) == "A")
        #expect(text(.lastScore, at: 20) == nil)
        #expect(text(.points, at: 2.6) == "5 p")
        #expect(text(.points, at: 3) == "8 p")
        #expect(text(.hitCounts, at: 3) == "A 1  C 1  D 0  M 0")
        // Not before the run is over, and never for an unfinished score.
        #expect(text(.hitFactor, at: 20) == nil)
        let scored = makeRun(scores: [.alpha, .charlie, .miss])
        #expect(text(.hitFactor, at: 3, in: scored) == nil)
        #expect(text(.hitFactor, at: 12.2, in: scored) == "HF 0,0000")
        #expect(text(.hitCounts, at: 20, in: scored) == "A 1  C 1  D 0  M 1")
        #expect(text(.points, at: 3, in: makeRun(scores: [nil, nil, nil])) == nil)
    }

    @Test(arguments: zip(ShotScore.allCases.filter { $0 != .retry }, ["A", "C", "D", "ST", "M", "NS", "+"]))
    func everyScoreIsWrittenBesideItsSplit(score: ShotScore, letters: String) {
        let run = makeRun(scores: [score, nil, nil])
        #expect(text(.split, at: 2.6, in: run) == "1,50  \(letters)")
        #expect(text(.splitList, at: 2.6, in: run)?.hasPrefix("1  1,50  \(letters)\n") == true)
    }

    /// The next shot hit the same target, so this one is left blank instead of getting a sign of its own.
    @Test func aShotThatWasTakenAgainIsBlank() {
        let run = makeRun(scores: [.retry, .steel, .alpha])
        #expect(text(.split, at: 2.6, in: run) == "1,50" && text(.split, at: 2.8, in: run) == "0,25  ST")
        // Its place is kept, so that the scores below stand in line.
        #expect(text(.splitList, at: 20, in: run) == "1  1,50  _\n2  0,25  ST\n3  9,45  A")
        #expect(text(.lastScore, at: 2.6, in: run) == nil && text(.lastScore, at: 2.8, in: run) == "ST")
        #expect(text(.points, at: 20, in: run) == "10 p" && text(.hitCounts, at: 20, in: run) == "A 1  C 0  D 0  M 0")
        // It is scored, so the hit factor is known.
        #expect(text(.hitFactor, at: 20, in: run) == "HF 0,8929")
    }

    /// In a match the hits are counted on the targets, and no shot has a score of its own.
    @Test func hitsCountedOnTheTargetsShowWhenTheRunIsOver() {
        var document = comparedDocument([1, 2, 4])
        document.scoreCard = ScoreCard(alpha: 7, charlie: 1, misses: 1)
        let run = OverlayRun(document: document, names: .init(), division: nil, decimalSeparator: ".")
        #expect(text(.points, at: 100, in: run) == "28 p" && text(.hitCounts, at: 100, in: run) == "A 7  C 1  D 0  M 1")
        #expect(text(.points, at: 0, in: run) == nil && text(.hitCounts, at: 0, in: run) == nil)
    }

    @Test func scoresCanBeTurnedOff() {
        #expect(text(.split, at: 2.6, showsScores: false) == "1,50")
        // Nor is there any room left for them.
        #expect(text(.splitList, at: 0, showsScores: false) == "_______\n_______\n_______")
        #expect(text(.splitList, at: 20, showsScores: false) == "1  1,50\n2  0,25\n3  9,45")
        // What is nothing but scoring is hidden or removed like any other element.
        let scored = makeRun(scores: [.alpha, .charlie, .miss])
        for kind in [OverlayElement.Kind.lastScore, .points, .hitCounts, .hitFactor] {
            #expect(text(kind, at: 20, in: scored, showsScores: false) != nil)
        }
    }

    @Test func unscoredShotsShowNothingExtra() {
        let run = makeRun(scores: [nil, nil, nil])
        #expect(text(.split, at: 2.6, in: run) == "1,50")
        #expect(text(.splitList, at: 20, in: run) == "1  1,50\n2  0,25\n3  9,45")
    }

    /// A green A on a green box can't be read, so it gets the colour of the text there.
    @Test func scoresAreReadableOnTheirBox() {
        func scoreColour(on background: OverlayColour) -> OverlayColour? {
            var element = OverlayElement(kind: .split, placement: .init(x: 0.5, y: 0.5, size: 0.1))
            element.style.background = background
            let scene = OverlayScene(
                at: 2.6, run: makeRun(), template: scored([element]), aspect: .tall
            )
            guard case .text(let lines)? = scene.items.first?.content else { return nil }
            return lines.first?.pieces.last?.colour
        }
        #expect(scoreColour(on: OverlayStyle().background) == OverlayTemplate.ScoreColours().alpha)
        #expect(scoreColour(on: .clear) == OverlayTemplate.ScoreColours().alpha)
        #expect(scoreColour(on: .lime) == nil)
        #expect(scoreColour(on: .white) == nil)
    }

    @Test func namesAreShownWhenThereAreAny() {
        #expect(text(.shooter, at: 0) == "Kim")
        #expect(text(.drill, at: 0) == "El Presidente")
        #expect(text(.date, at: 0) == "2026-12-27")
        #expect(text(.division, at: 0) == "Production")
        #expect(text(.powerFactor, at: 0) == "Minor")
        #expect(text(.text, at: 0) == "Hello")
        #expect(text(.shooter, at: 0, in: OverlayRun(document: .init(), names: .init(), division: nil, decimalSeparator: ".")) == nil)
    }

    @Test func withoutABeepThereAreNoTimes() {
        for kind in [OverlayElement.Kind.clock, .split, .splitList, .shotNumber, .firstShot] {
            #expect(text(kind, at: 5, in: makeRun(beep: false)) == nil)
        }
    }

    private func item(_ showing: OverlayElement.Showing, _ animation: OverlayElement.Animation, at seconds: Double) -> OverlayScene.Item? {
        var element = OverlayElement(kind: .text, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.text = "x"
        element.showing = showing
        element.animation = animation
        return OverlayScene(
            at: seconds, run: makeRun(), template: OverlayTemplate(name: "", elements: [element]), aspect: .tall
        ).items.first
    }

    @Test func elementsShowWhenTheyShould() {
        #expect(item(.always, .none, at: 0)?.opacity == 1)
        #expect(item(.fromBeep, .none, at: 0.99) == nil)
        #expect(item(.fromBeep, .none, at: 1)?.opacity == 1)
        #expect(item(.afterShot(seconds: 1), .none, at: 2.4) == nil)
        #expect(item(.afterShot(seconds: 1), .none, at: 3.7)?.opacity == 1)
        #expect(item(.afterShot(seconds: 1), .none, at: 3.8) == nil)
    }

    @Test func animationsStartAndEndGently() throws {
        #expect(try #require(item(.fromBeep, .fade, at: 1.05)).opacity < 0.5)
        #expect(item(.fromBeep, .fade, at: 1.5)?.opacity == 1)
        #expect(try #require(item(.afterShot(seconds: 1), .fade, at: 3.7)).opacity < 0.5)
        #expect(try #require(item(.afterShot(seconds: 1), .pop, at: 2.52)).scale > 1.1)
        #expect(item(.afterShot(seconds: 1), .pop, at: 2.74)?.scale == 1)
        // A pop is for something that happens, and nothing happens to a fixed text.
        #expect(item(.always, .pop, at: 2.5)?.scale == 1)
    }

    @Test func thereAreMoreMomentsToShowAt() {
        // The beep is at 1 s and the last shot at 12.2 s.
        #expect(item(.untilBeep, .none, at: 0.99)?.opacity == 1 && item(.untilBeep, .none, at: 1) == nil)
        #expect(item(.afterLastShot, .none, at: 12.19) == nil && item(.afterLastShot, .none, at: 12.2)?.opacity == 1)
        #expect((item(.untilBeep, .fade, at: 0.95)?.opacity ?? 1) < 0.5)
    }

    @Test func growingAndPushingEndInPlace() throws {
        #expect(try #require(item(.fromBeep, .grow, at: 1.02)).scale < 0.6)
        #expect(item(.fromBeep, .grow, at: 1.5)?.scale == 1)
        let slide = try #require(item(.fromBeep, .pushLeft, at: 1.02)?.slide)
        #expect(slide.edge == .left && slide.amount > 0.5)
        #expect(item(.fromBeep, .pushLeft, at: 1.5)?.slide == nil)
        // It leaves the same way.
        #expect((item(.afterShot(seconds: 1), .pushTop, at: 3.74)?.slide?.amount ?? 0) > 0.5)
    }

    /// Which is what gives something that is always there any movement.
    @Test func anAnimationCanRunWithEveryShot() {
        func opacity(repeats: Bool, at seconds: Double) -> Double? {
            var element = OverlayElement(kind: .clock, placement: .init(x: 0.5, y: 0.5, size: 0.1))
            element.animation = .fade
            element.runsWithEveryShot = repeats
            let template = OverlayTemplate(name: "", elements: [element])
            return OverlayScene(at: seconds, run: makeRun(), template: template, aspect: .tall).items.first?.opacity
        }
        #expect(opacity(repeats: false, at: 2.76) == 1)
        #expect((opacity(repeats: true, at: 2.76) ?? 1) < 0.5 && opacity(repeats: true, at: 3.2) == 1)
        // Before the first shot nothing has happened.
        #expect(opacity(repeats: true, at: 1.5) == 1)
        // A pop did so before it could be chosen.
        var split = OverlayElement(kind: .split, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        #expect(!split.runsWithEveryShot)
        split.animation = .pop
        #expect(split.runsWithEveryShot)
    }

    /// Two shots 0.25 s apart, so that the element is still there when the second comes.
    @Test func aPopThatIsStillThereOnlyRepeatsWhenAsked() {
        func scale(_ kind: OverlayElement.Kind, repeats: Bool?) -> Double? {
            var element = OverlayElement(kind: kind, placement: .init(x: 0.5, y: 0.5, size: 0.1))
            element.text = "Run 1"
            element.animation = .pop
            element.showing = .afterShot(seconds: 1.5)
            if let repeats { element.runsWithEveryShot = repeats }
            let template = OverlayTemplate(name: "", elements: [element])
            return OverlayScene(at: 2.76, run: makeRun(), template: template, aspect: .tall).items.first?.scale
        }
        for kind in [OverlayElement.Kind.split, .tag] {
            #expect(scale(kind, repeats: false) == 1)
            #expect((scale(kind, repeats: true) ?? 0) > 1.1)
            // As it was before there was a choice.
            #expect((scale(kind, repeats: nil) ?? 0) > 1.1)
        }
    }

    /// Fast shots would otherwise hide the split just when it changes.
    @Test func whatIsAlreadyShownDoesNotFadeInAgain() {
        // The shots are at 2.5 and 2.75 s.
        #expect(item(.afterShot(seconds: 1), .fade, at: 2.76)?.opacity == 1)
        // Here the first one had already gone.
        #expect((item(.afterShot(seconds: 0.2), .fade, at: 2.76)?.opacity ?? 1) < 0.5)
    }

    @Test func aTextCanHaveSeveralLines() {
        var element = OverlayElement(kind: .text, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        func lines(_ text: String) -> [String]? {
            element.text = text
            let scene = OverlayScene(
                at: 0, run: makeRun(), template: OverlayTemplate(name: "", elements: [element]), aspect: .tall
            )
            guard case .text(let lines)? = scene.items.first?.content else { return nil }
            return lines.map { $0.pieces.map(\.text).joined() }
        }
        #expect(lines("Club match\nStage 4") == ["Club match", "Stage 4"])
        #expect(lines("A\r\n\nB\n") == ["A", " ", "B"])
        #expect(lines(" \n ") == nil)
    }

    @Test func hiddenElementsAreLeftOutAndTheRestKeepTheirOrder() {
        var first = OverlayElement(kind: .clock, placement: .init(x: 0.1, y: 0.1, size: 0.1))
        let second = OverlayElement(kind: .shooter, placement: .init(x: 0.2, y: 0.2, size: 0.1))
        func ids() -> [UUID] {
            OverlayScene(at: 3, run: makeRun(), template: .init(name: "", elements: [first, second]), aspect: .tall).items.map(\.elementID)
        }
        #expect(ids() == [first.id, second.id])
        first.isHidden = true
        #expect(ids() == [second.id])
    }

    @Test func aShapeCanHaveItsOwnLayout() {
        var element = OverlayElement(kind: .clock, placement: .init(x: 0.5, y: 0.1, size: 0.1))
        element.setPlacement(.init(x: 0.9, y: 0.9, size: 0.2, rotation: 90), for: .wide)
        #expect(element.placement(for: .wide).x == 0.9)
        #expect(element.placement(for: .tall).x == 0.5)
        #expect(OverlayAspect.nearest(width: 1_920, height: 1_080) == .wide)
        #expect(OverlayAspect.nearest(width: 1_080, height: 1_920) == .tall)
        #expect(OverlayAspect.nearest(width: 0, height: 0) == .tall)
    }

    @Test(arguments: BuiltInTemplate.allCases)
    func theTemplatesAreUsable(template: BuiltInTemplate) throws {
        let made = template.template
        #expect(made == template.template)
        #expect(Set(made.elements.map(\.id)).count == made.elements.count)
        for aspect in OverlayAspect.allCases {
            let scene = OverlayScene(at: 3, run: makeRun(), template: made, aspect: aspect)
            #expect(!scene.items.isEmpty || template == .result)
            let places = made.elements.map { $0.placement(for: aspect) }
            #expect(places.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
        }
    }

    @Test func snapsToTheMiddleAndToOthers() {
        let snapped = OverlaySnapping.snap(x: 0.51, y: 0.29, to: [.init(x: 0.2, y: 0.3)], within: 0.02)
        #expect(snapped == .init(x: 0.5, y: 0.3, verticalGuide: 0.5, horizontalGuide: 0.3))
        let free = OverlaySnapping.snap(x: 0.4, y: 1.7, to: [], within: 0.02)
        #expect(free == .init(x: 0.4, y: 1, verticalGuide: nil, horizontalGuide: nil))
        #expect(OverlaySnapping.angle(88) == 90)
        #expect(OverlaySnapping.angle(-2) == 0)
        #expect(OverlaySnapping.angle(370) == 10)
        #expect(OverlaySnapping.angle(45) == 45)
    }
}

extension OverlaySceneTests {
    @Test func templatesForSocialAppsStayClearOfTheirButtons() {
        let area = SafeArea(for: .tall)
        for element in BuiltInTemplate.socialVertical.template.elements {
            let place = element.placement(for: .tall)
            #expect(place.x > area.leading && place.x < 1 - area.trailing)
            #expect(place.y > area.top && place.y < 1 - area.bottom)
        }
    }

    /// Also when the oldest steps have been forgotten.
    @Test func thePlaceInTheHistoryIsKnown() {
        var history = EditHistory(0, limit: 3)
        for value in 1...10 { history.record(value) }
        #expect(history.position == 10)
        history.undo()
        #expect(history.position == 9)
        history.redo()
        history.redo()
        #expect(history.position == 10)
    }

    @Test func theDesignIsSavedWithTheSession() throws {
        var document = SessionDocument()
        document.overlay = BuiltInTemplate.broadcast.template
        #expect(document.overlay?.showsScores == false)
        document.overlay?.elements[0].hasScore = true
        document.export = ExportSettings(preset: .social)
        #expect(try SessionDocument(data: document.encoded()) == document)
    }
}
