import Foundation
import Testing
@testable import ShotMetricsCore

/// A beep at 1 s and shots 1.50, 1.75 and 11.20 s after it, scored A, C and unscored.
private func makeRun(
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

private func text(
    _ kind: OverlayElement.Kind, at seconds: Double, in run: OverlayRun = makeRun(), showsScores: Bool = true
) -> String? {
    var element = OverlayElement(kind: kind, placement: .init(x: 0.5, y: 0.5, size: 0.1))
    element.text = "Hello"
    var template = OverlayTemplate(name: "", elements: [element])
    template.showsScores = showsScores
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
        #expect(text(.splitList, at: 0) == "__________\n__________\n_______")
        #expect(text(.splitList, at: 2.8) == "1  1,50  A\n2  0,25  C\n_______")
        #expect(text(.splitList, at: 20) == "1  1,50  A\n2  0,25  C\n3  9,45")
    }

    @Test func aLongSplitListShowsTheLatest() throws {
        var element = OverlayElement(kind: .splitList, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.maximumLines = 2
        let scene = OverlayScene(
            at: 20, run: makeRun(), template: OverlayTemplate(name: "", elements: [element]), aspect: .tall
        )
        guard case .text(let lines)? = scene.items.first?.content else { throw CancellationError() }
        #expect(lines.map { $0.pieces.map(\.text).joined() } == ["2  0,25  C", "3  9,45"])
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

    @Test(arguments: zip(ShotScore.allCases, ["A", "C", "D", "ST", "M", "NS", "+"]))
    func everyScoreIsWrittenBesideItsSplit(score: ShotScore, letters: String) {
        let run = makeRun(scores: [score, nil, nil])
        #expect(text(.split, at: 2.6, in: run) == "1,50  \(letters)")
        #expect(text(.splitList, at: 2.6, in: run)?.hasPrefix("1  1,50  \(letters)\n") == true)
    }

    @Test func scoresCanBeTurnedOff() {
        #expect(text(.split, at: 2.6, showsScores: false) == "1,50")
        // Nor is there any room left for them.
        #expect(text(.splitList, at: 0, showsScores: false) == "_______\n_______\n_______")
        #expect(text(.splitList, at: 20, showsScores: false) == "1  1,50\n2  0,25\n3  9,45")
        #expect(text(.lastScore, at: 2.6, showsScores: false) == nil)
        // Totals are not the score of a shot, and are hidden one by one.
        #expect(text(.points, at: 2.6, showsScores: false) == "5 p")
        #expect(text(.hitCounts, at: 3, showsScores: false) == "A 1  C 1  D 0  M 0")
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
                at: 2.6, run: makeRun(), template: OverlayTemplate(name: "", elements: [element]), aspect: .tall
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
            #expect(scene.items.count >= 2)
            let places = made.elements.map { $0.placement(for: aspect) }
            #expect(places.allSatisfy { (0...1).contains($0.x) && (0...1).contains($0.y) })
        }
        // Splits in the video are what the app is for.
        #expect(made.elements.contains { $0.kind == .split || $0.kind == .splitList })
        #expect(try JSONDecoder().decode(OverlayTemplate.self, from: JSONEncoder().encode(made)) == made)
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

    @Test func theNumberOfUndoStepsIsKnown() {
        var history = EditHistory(0)
        history.record(1)
        history.record(2)
        history.undo()
        #expect(history.undoCount == 1)
    }

    @Test func theDesignIsSavedWithTheSession() throws {
        var document = SessionDocument()
        document.overlay = BuiltInTemplate.broadcast.template
        #expect(document.overlay?.showsScores == true)
        document.overlay?.showsScores = false
        document.export = ExportSettings(preset: .social)
        #expect(try SessionDocument(data: document.encoded()) == document)
    }
}

struct ExportNameTests {
    @Test(arguments: [
        (["El Presidente", "Kim"], "El Presidente Kim"), (["", " "], "ShotMetrics"), (["../a/b:c\\d", ""], "a b c d"),
        (["one\ntwo\u{0}"], "one two"), ([".hidden"], "hidden")
    ])
    func isSafeAsAFileName(parts: [String], name: String) {
        #expect(ExportName.make(from: parts) == name)
    }

    @Test func isNeverTooLong() {
        #expect(ExportName.make(from: [String(repeating: "å", count: 500)]).utf8.count <= 200)
    }
}

struct FrameLayoutTests {
    private func layout(_ width: Double, _ height: Double, _ aspect: ExportSettings.Aspect, fills: Bool = true,
                        position: Double = 0.5, shortSide: Int = 1_080) -> FrameLayout {
        FrameLayout(sourceWidth: width, sourceHeight: height, aspect: aspect, fills: fills, position: position, shortSide: shortSide)
    }

    @Test func keepsTheOriginalShape() {
        let same = layout(1_920, 1_080, .original)
        #expect(same.width == 1_920 && same.height == 1_080 && !same.isLimited)
        #expect(same.picture == .init(x: 0, y: 0, width: 1_920, height: 1_080))
    }

    @Test func fillingCropsAtTheChosenPlace() {
        let middle = layout(3_840, 2_160, .tall)
        #expect(middle.width == 1_080 && middle.height == 1_920)
        #expect(middle.picture.height == 1_920)
        #expect(abs(middle.picture.x + (middle.picture.width - 1_080) / 2) < 0.01)
        #expect(layout(3_840, 2_160, .tall, position: 0).picture.x == 0)
        let end = layout(3_840, 2_160, .tall, position: 1).picture
        #expect(abs(end.x + end.width - 1_080) < 0.01)
    }

    @Test func fittingShowsEverything() {
        let whole = layout(1_920, 1_080, .tall, fills: false)
        #expect(whole.width == 1_080 && whole.height == 1_920)
        #expect(whole.picture.x == 0 && whole.picture.width == 1_080)
        #expect(abs(whole.picture.y - (1_920 - whole.picture.height) / 2) < 0.01)
    }

    /// Enlarging adds nothing but size, so the user is told instead.
    @Test func neverEnlarges() {
        let cropped = layout(1_920, 1_080, .tall)
        #expect(cropped.isLimited)
        #expect(cropped.height == 1_080 && cropped.width == 608)
        #expect(cropped.picture.width <= 1_921)
        #expect(layout(1_280, 720, .original, shortSide: 2_160).width == 1_280)
    }

    @Test func sizesAreEvenAndNeverZero() {
        for aspect in ExportSettings.Aspect.allCases {
            for (width, height) in [(1_917.0, 1_079.0), (3, 5), (0, 0), (100_000, 10)] {
                let made = layout(width, height, aspect)
                #expect(made.width >= 2 && made.height >= 2 && made.width.isMultiple(of: 2) && made.height.isMultiple(of: 2))
            }
        }
    }

    @Test func presetsGiveSensibleFiles() {
        let social = ExportSettings(preset: .social), messaging = ExportSettings(preset: .messaging)
        #expect(social.aspect == .tall && social.resolution == .fullHD && social.codec == .h264)
        #expect(ExportSettings(preset: .youTube).resolution == .ultraHD)
        // Half a minute has to be small enough to send.
        let layout = layout(1_920, 1_080, .original, shortSide: messaging.resolution.shortSide)
        let bytes = messaging.estimatedBytes(seconds: 30, layout: layout, framesPerSecond: 60)
        #expect((5_000_000...25_000_000).contains(bytes))
        #expect(messaging.framesPerSecond(source: 120) == 30)
        #expect(social.framesPerSecond(source: 120) == 60)
        #expect(social.framesPerSecond(source: 25) == 25)
    }
}

struct ShotTableTests {
    /// Spreadsheets in countries with a decimal comma expect semicolons between the cells.
    @Test func followsTheDecimalSign() {
        #expect(ShotTable.csv(for: makeRun(decimalSeparator: ",")) == """
        \u{FEFF}"Shooter";"Stage or drill";"Date";"Division";"Shot";"Time";"Split";"Score"\r
        "Kim";"El Presidente";"2026-12-27";"Production";1;1,50;1,50;"A"\r
        "Kim";"El Presidente";"2026-12-27";"Production";2;1,75;0,25;"C"\r
        "Kim";"El Presidente";"2026-12-27";"Production";3;11,20;9,45;""\r

        """)
        #expect(ShotTable.csv(for: makeRun(decimalSeparator: ".")) == """
        \u{FEFF}"Shooter","Stage or drill","Date","Division","Shot","Time","Split","Score"\r
        "Kim","El Presidente","2026-12-27","Production",1,1.50,1.50,"A"\r
        "Kim","El Presidente","2026-12-27","Production",2,1.75,0.25,"C"\r
        "Kim","El Presidente","2026-12-27","Production",3,11.20,9.45,""\r

        """)
    }

    /// A spreadsheet runs a cell that starts like a formula.
    @Test(arguments: [
        ("=1+1", "\"'=1+1\""), ("+46", "\"'+46\""), ("-2", "\"'-2\""), ("@x", "\"'@x\""),
        ("a,b", "\"a,b\""), ("a\"b", "\"a\"\"b\""), ("  =1", "\"  '=1\""), ("a\nb", "\"a\nb\""), ("Kim", "\"Kim\""), ("", "\"\"")
    ])
    func escapesWhatTheUserTyped(text: String, cell: String) {
        #expect(scalars(ShotTable.cell(text)) == scalars(cell))
    }

    /// Swift counts a sign and a combining mark after it as one character, but a spreadsheet doesn't.
    @Test(arguments: [
        ("=\u{301}1", "\"'=\u{301}1\""), ("+\u{301}1", "\"'+\u{301}1\""), ("-\u{301}1", "\"'-\u{301}1\""), ("@\u{301}x", "\"'@\u{301}x\""),
        ("a\"\u{301}b", "\"a\"\"\u{301}b\""), ("a,\u{301}b", "\"a,\u{301}b\""), ("a\n\u{301}b", "\"a\n\u{301}b\""),
        ("a\r\n\u{301}b", "\"a\r\n\u{301}b\"")
    ])
    func combiningMarksHideNothing(text: String, cell: String) {
        #expect(scalars(ShotTable.cell(text)) == scalars(cell))
    }

    @Test(arguments: ["\u{200B}", "\u{FEFF}", "\t", "\r\n", "\u{0}", "\u{A0}", "\u{202E}", " \u{200B}\t"])
    func invisibleCharactersHideNoFormula(prefix: String) {
        #expect(scalars(ShotTable.cell(prefix + "=1")) == scalars("\"" + prefix + "'=1\""))
    }

    /// A spreadsheet that splits on another sign than the file uses would start a new cell in the middle of a text.
    @Test(arguments: [";", "\t", ",", "\r", "\n", "\r\n", "\u{2028}"], ["", " ", "\u{200B}", "\u{0}", " \u{FEFF}\t", "\"", "\u{301}"])
    func aDelimiterStartsNoFormula(delimiter: String, between: String) {
        // A combining mark is something to see, so what follows it doesn't start the cell.
        let isStart = between != "\u{301}"
        for sign in ["=", "+", "-", "@"] {
            let safe = "\"x" + delimiter + between.replacing("\"", with: "\"\"") + (isStart ? "'" : "") + sign + "1+1;\""
            #expect(scalars(ShotTable.cell("x" + delimiter + between + sign + "1+1;")) == scalars(safe))
        }
    }

    @Test(arguments: ["A-B", "a+b", "x = 1", "kim@home", "5, 6 - 7", "Bay 3; 25 m"])
    func ordinaryTextIsLeftAlone(text: String) {
        #expect(ShotTable.cell(text) == "\"\(text)\"")
    }

    /// Compared piece by piece, because equal strings can be written with different pieces.
    private func scalars(_ text: String) -> [Unicode.Scalar] {
        Array(text.unicodeScalars)
    }
}
