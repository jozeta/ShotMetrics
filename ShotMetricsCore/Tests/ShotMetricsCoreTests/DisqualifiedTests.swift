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

    @Test func comesAndGoesWhenItIsToldTo() throws {
        var element = OverlayElement.new(.disqualified)
        // In the middle of the run, whatever the delay after the last shot is.
        element.startSeconds = 4
        element.endDelay = 3
        #expect(item(element, at: 3.9) == nil && item(element, at: 5) != nil && item(element, at: 60) != nil)
        element.shownSeconds = 2
        let there = try #require(item(element, at: 5)), going = try #require(item(element, at: 5.9))
        #expect(there.shade == 1 && going.shade > 0 && going.shade < 0.5 && going.scale == 1)
        #expect(item(element, at: 6.01) == nil)
        // After the last shot, for a while.
        element.startSeconds = nil
        #expect(item(element, at: 5) == nil && item(element, at: 15.3) != nil && item(element, at: 17.3) == nil)
        #expect(element.duplicated().shownSeconds == 2)
        #expect(try JSONDecoder().decode(OverlayElement.self, from: JSONEncoder().encode(element)) == element)
        // From a damaged file.
        element.shownSeconds = -5
        #expect(element.shownSeconds == OverlayElement.shownLengths.lowerBound)
    }

    /// The moment belongs to one video, but how long it is shown belongs to the design.
    @Test func aTemplateDoesNotKeepTheMoment() {
        var element = OverlayElement.new(.disqualified)
        element.startSeconds = 4
        element.shownSeconds = 2
        let template = OverlayTemplate(name: "", elements: [element])
        #expect(template.withoutMoments.elements[0].startSeconds == nil && template.withoutMoments.elements[0].shownSeconds == 2)
        #expect(template.withoutWaiting.elements[0].startSeconds == nil && template.withoutWaiting.elements[0].shownSeconds == nil)
    }

    @Test func tellsTheMomentFromTheBeep() {
        #expect(makeRun().secondsFromBeep(4) == 3 && makeRun(beep: false).secondsFromBeep(4) == nil)
    }

    /// Without a beep no shot has a time, but it is still known where they are.
    @Test func waitsForTheLastShotAlsoWithoutABeep() {
        let run = makeRun(beep: false)
        #expect(item(.new(.disqualified), at: 12, in: run) == nil && item(.new(.disqualified), at: 14.5, in: run) != nil)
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
        #expect(item(.new(.disqualified), at: 9, in: run) == nil && item(.new(.disqualified), at: 12.5, in: run) != nil)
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
