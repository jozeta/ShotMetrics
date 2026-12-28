import Foundation
import Testing
@testable import ShotMetricsCore

/// The made-up run ends at 12.2 s in the video.
struct DisqualifiedTests {
    private func item(_ element: OverlayElement, at seconds: Double, in run: OverlayRun = makeRun()) -> OverlayScene.Item? {
        OverlayScene(at: seconds, run: run, template: OverlayTemplate(name: "", elements: [element]), aspect: .tall).items.first
    }

    @Test func comesHardAfterTheLastShotAndDarkensTheVideo() throws {
        var element = OverlayElement.new(.disqualified)
        element.endDelay = 1
        #expect(element.animation == .slam && item(element, at: 13.1) == nil)
        let coming = try #require(item(element, at: 13.25)), there = try #require(item(element, at: 14))
        #expect(coming.scale > 1.05 && coming.shade > 0 && coming.shade < 1)
        #expect(there.scale == 1 && there.opacity == 1 && there.shade == 1 && there.content == .disqualified("Disqualified"))
        #expect(item(element, at: 60) != nil)
    }

    @Test func canTellWhyAndLeaveTheVideoAsItIs() throws {
        var element = OverlayElement.new(.disqualified)
        #expect(element.darkensVideo)
        element.darkensVideo = false
        element.text = "  Finger on the trigger\n"
        let shown = try #require(item(element, at: 20))
        #expect(shown.shade == 0 && shown.content == .disqualified("Finger on the trigger"))
        #expect(element.duplicated().darkensVideo == false && element.duplicated().text == element.text)
        #expect(try JSONDecoder().decode(OverlayElement.self, from: JSONEncoder().encode(element)) == element)
        // Nothing more than DQ.
        element.text = " "
        #expect(item(element, at: 20)?.content == .disqualified(""))
    }

    /// It can happen before the first shot.
    @Test func alsoShowsInARunWithoutShots() {
        var document = SessionDocument()
        let empty = OverlayRun(document: document, names: .init(), division: nil, decimalSeparator: ".")
        #expect(item(.new(.disqualified), at: 5, in: empty) != nil)
        let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        document.audio = timeline
        document.markers.setBeep(at: timeline.position(atAssetSeconds: 3))
        let run = OverlayRun(document: document, names: .init(), division: nil, decimalSeparator: ".")
        #expect(item(.new(.disqualified), at: 2.9, in: run) == nil && item(.new(.disqualified), at: 5, in: run) != nil)
    }

    /// Without a beep no shot has a time, but it is still known where they are.
    @Test func waitsForTheLastShotAlsoWithoutABeep() {
        let run = makeRun(beep: false)
        #expect(item(.new(.disqualified), at: 12, in: run) == nil && item(.new(.disqualified), at: 13, in: run) != nil)
        var empty = OverlayRun(document: SessionDocument(), names: .init(), division: nil, decimalSeparator: ".")
        empty.endSeconds = 20
        #expect(item(.new(.disqualified), at: 10, in: empty) == nil && item(.new(.disqualified), at: 18, in: empty) != nil)
    }

    /// A bang from the next bay before the beep is no shot in this run.
    @Test func neverComesBeforeTheBeep() {
        let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        var document = SessionDocument()
        document.audio = timeline
        document.markers.addShot(at: timeline.position(atAssetSeconds: 3))
        document.markers.setBeep(at: timeline.position(atAssetSeconds: 10))
        let run = OverlayRun(document: document, names: .init(), division: nil, decimalSeparator: ".")
        #expect(item(.new(.disqualified), at: 9, in: run) == nil && item(.new(.disqualified), at: 11, in: run) != nil)
    }

    /// Something heavy doesn't grow when it is taken away.
    @Test func aSlamOnlyComes() throws {
        var split = OverlayElement(kind: .split, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        split.animation = .slam
        split.showing = .afterShot(seconds: 1)
        #expect(try #require(item(split, at: 12.22)).scale > 1.5)
        for seconds in [13.0, 13.1, 13.19] { #expect(try #require(item(split, at: seconds)).scale == 1) }
        #expect(try #require(item(split, at: 13.18)).opacity < 0.5)
    }

    /// The other run has done nothing wrong.
    @Test func otherElementsNeverDarkenTheVideo() {
        #expect(item(.new(.summary), at: 20)?.shade == 0)
    }
}
