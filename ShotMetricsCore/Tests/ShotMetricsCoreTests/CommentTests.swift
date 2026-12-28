import Foundation
import ShotMetricsCore
import Testing

struct SketchTests {
    private func sketch(_ shape: Sketch.Shape, _ points: [(Double, Double)]) -> Sketch {
        var sketch = Sketch(shape: shape, colour: .lime, start: 2)
        for (x, y) in points { sketch.add(Sketch.Point(x: x, y: y)) }
        return sketch
    }

    @Test func isShownFromWhereItWasDrawnForAsLongAsChosen() {
        var sketch = sketch(.line, [(0.1, 0.1), (0.5, 0.5)])
        // The picture that is shown at a time can be a little older than the time.
        #expect(!sketch.isShown(at: 1.94) && sketch.isShown(at: 1.96) && sketch.isShown(at: 3.99) && !sketch.isShown(at: 4))
        sketch.length = 5
        #expect(sketch.isShown(at: 6.9) && !sketch.isShown(at: 7))
    }

    /// A finger held still sends many points in the same place.
    @Test func aLineOnlyKeepsPointsThatLeadSomewhere() {
        #expect(sketch(.line, [(0.1, 0.1), (0.1001, 0.1), (0.2, 0.1), (0.2, 0.1)]).points.count == 2)
        var long = Sketch(shape: .line, colour: .lime, start: 0)
        for step in 0..<10_000 { long.add(Sketch.Point(x: step.isMultiple(of: 2) ? 0 : 1, y: 0.5)) }
        #expect(long.points.count == Sketch.mostPoints)
    }

    /// Arrows and circles go from where the finger came down to where it is.
    @Test func otherShapesHaveTwoEnds() {
        for shape in [Sketch.Shape.arrow, .circle] {
            let points = sketch(shape, [(0.1, 0.1), (0.3, 0.2), (0.6, 0.7)]).points
            #expect(points == [Sketch.Point(x: 0.1, y: 0.1), Sketch.Point(x: 0.6, y: 0.7)])
        }
    }

    @Test func aTapIsNoDrawingAndNothingIsOutsideThePicture() {
        #expect(!sketch(.line, [(0.5, 0.5)]).isDrawable && !sketch(.arrow, [(0.5, 0.5), (0.502, 0.5)]).isDrawable)
        let wide = sketch(.arrow, [(0.5, 0.5), (1.4, -0.2)])
        #expect(wide.isDrawable && wide.points.last == Sketch.Point(x: 1, y: 0))
        #expect(sketch(.line, [(0.5, 0.5), (.nan, 0.2), (0.7, 0.7)]).points.count == 2)
    }

    @Test func aTextIsWrittenInOnePlace() throws {
        var text = try #require(Sketch(text: "  Good\n grip ", colour: .white, start: 2, at: Sketch.Point(x: 0.5, y: 1.5)))
        #expect(text.shape == .text && text.text == "Good grip" && text.isDrawable && text.points == [Sketch.Point(x: 0.5, y: 1)])
        // There is time to read it.
        #expect(text.length == 3)
        text.move(to: Sketch.Point(x: 0.2, y: 0.3))
        text.move(to: Sketch.Point(x: .nan, y: 0.3))
        #expect(text.points == [Sketch.Point(x: 0.2, y: 0.3)])
        #expect(text.write("Better") && text.text == "Better")
        #expect(!text.write(" \n") && text.text == "Better")
        #expect(Sketch(text: " ", colour: .white, start: 2, at: Sketch.Point(x: 0.5, y: 0.5)) == nil)
    }

    @Test func aTextHasALimit() throws {
        let place = Sketch.Point(x: 0.5, y: 0.5)
        let long = try #require(Sketch(text: String(repeating: "a", count: 5_000), colour: .white, start: 0, at: place))
        #expect(long.text?.count == Sketch.longestText)
        // One letter can have any number of accents.
        let tall = try #require(Sketch(text: "a" + String(repeating: "\u{301}", count: 5_000), colour: .white, start: 0, at: place))
        #expect(try #require(tall.text).unicodeScalars.count <= Sketch.longestText * 10)
    }

    @Test func aDocumentKeepsItsComments() throws {
        var document = SessionDocument()
        let text = try #require(Sketch(text: "Reload 👍", colour: .lime, start: 1, at: Sketch.Point(x: 0.4, y: 0.4)))
        document.sketches = [sketch(.circle, [(0.1, 0.1), (0.5, 0.5)]), text]
        document.voice = [VoiceClip(id: UUID(), start: 1.5, length: 2)]
        #expect(try SessionDocument(data: document.encoded()) == document)
    }
}

struct VoiceClipTests {
    private func clip(_ start: Double, _ length: Double) -> VoiceClip { VoiceClip(id: UUID(), start: start, length: length) }

    @Test func startsWhereItsMomentIsShown() throws {
        // Slow between 2 and 3, so what comes after it is 3 seconds later.
        let map = try TimeMap(trimmedTo: 1...10, slowRanges: [.init(source: 2...3, speed: 0.25)])
        let clips = [clip(4, 1), clip(2.5, 1)]
        let placed = VoiceClip.placed(clips, in: map)
        #expect(placed.map(\.clip) == [clips[1], clips[0]])
        // It is spoken at its usual speed.
        #expect(placed.map(\.start) == [3, 6] && placed.map(\.length) == [1, 1])
    }

    @Test func isLeftOutWithItsMoment() throws {
        let map = try TimeMap(segments: [.init(source: 1...2, speed: 1), .init(source: 5...6, speed: 1)])
        #expect(VoiceClip.placed([clip(0.5, 3), clip(3, 1), clip(5.5, 0.2)], in: map).map(\.start) == [1.5])
    }

    /// Two voices at once can't be understood, and nothing is heard after the video.
    @Test func stopsAtTheNextOneAndAtTheEnd() throws {
        let map = try TimeMap(segments: [.init(source: 1...2, speed: 1), .init(source: 5...6, speed: 1)])
        let placed = VoiceClip.placed([clip(1.5, 3), clip(5.25, 4)], in: map)
        #expect(placed.map(\.start) == [0.5, 1.25] && placed.map(\.length) == [0.75, 0.75])
    }

    /// Like a tape: what is spoken now replaces what began in the same place.
    @Test func aNewOneReplacesThoseThatBeganInIt() {
        let before = [clip(1, 1), clip(2.5, 1), clip(6, 1)], new = clip(2, 2)
        #expect(VoiceClip.adding(new, to: before) == [before[0], new, before[2]])
    }

    @Test func damagedNumbersAreLeftOut() throws {
        let map = try TimeMap(segments: [.init(source: 0...10, speed: 1)])
        #expect(VoiceClip.placed([clip(.nan, 1), clip(1, .infinity), clip(2, -1)], in: map).isEmpty)
    }
}
