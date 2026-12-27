import Foundation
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
        #expect(heights.max() == 1)
        #expect(abs(heights.firstIndex(of: 1)! - columns / 2) <= 1)
        #expect(heights[columns / 4] == 0)
    }

    @Test func showsMillisecondsApart() throws {
        let heights = peaks.heights(from: 0.595, to: 0.605, columns: 10)
        #expect(heights.filter { $0 == 1 }.count == 1)
        #expect(heights[5] == 1)
    }

    /// Quiet sounds are drawn taller than they are, or only the shots would be visible.
    @Test func quietSoundsAreVisible() {
        let heights = peaks.heights(from: 0.8, to: 0.9, columns: 10)
        #expect(abs((heights.max() ?? 0) - 0.5) < 0.01)
    }

    @Test func thereIsNothingOutsideTheRecording() {
        #expect(peaks.heights(from: -5, to: 0, columns: 4) == [0, 0, 0, 0])
        #expect(peaks.heights(from: 2, to: 1e300, columns: 4) == [0, 0, 0, 0])
        #expect(peaks.heights(from: 0, to: 0, columns: 4) == [0, 0, 0, 0])
        #expect(peaks.heights(from: 0, to: 1, columns: 0).isEmpty)
        #expect(peaks.heights(from: .nan, to: 1, columns: 2) == [0, 0])
    }

    @Test func survivesBeingSaved() throws {
        let copy = try PropertyListDecoder().decode(WaveformPeaks.self, from: PropertyListEncoder().encode(peaks))
        #expect(copy == peaks)
    }
}

struct EditHistoryTests {
    @Test func stepsBackAndForth() {
        var history = EditHistory(1)
        #expect(!history.canUndo && !history.canRedo)
        history.record(2)
        history.record(3)
        history.undo()
        #expect(history.current == 2)
        history.undo()
        #expect(history.current == 1 && !history.canUndo)
        history.undo()
        #expect(history.current == 1)
        history.redo()
        #expect(history.current == 2 && history.canRedo)
    }

    @Test func aNewEditReplacesWhatWasUndone() {
        var history = EditHistory(1)
        history.record(2)
        history.undo()
        history.record(9)
        #expect(!history.canRedo)
        history.undo()
        #expect(history.current == 1)
    }

    @Test func doingNothingIsNotAStep() {
        var history = EditHistory(1)
        history.record(1)
        #expect(!history.canUndo)
    }

    @Test func forgetsTheOldestStepsInTheEnd() {
        var history = EditHistory(0, limit: 3)
        for step in 1...10 { history.record(step) }
        for _ in 0..<10 { history.undo() }
        #expect(history.current == 7)
    }
}

struct TimelineViewportTests {
    private let view = TimelineViewport(duration: 10, center: 5, visibleSeconds: 4)

    @Test func placesTimesAroundTheMiddle() {
        #expect(view.offset(of: 5, width: 400) == 200)
        #expect(view.offset(of: 3, width: 400) == 0)
        #expect(view.seconds(atOffset: 300, width: 400) == 6)
    }

    @Test func zoomsFromTheWholeClipDownToMilliseconds() {
        var view = view
        view.zoom(by: 0.0001)
        #expect(view.visibleSeconds == 10)
        view.zoom(by: 1e9)
        #expect(view.visibleSeconds == TimelineViewport.shortest)
        #expect(view.center == 5)
        view.zoom(by: 0)
        view.zoom(by: .nan)
        #expect(view.visibleSeconds == TimelineViewport.shortest)
    }

    @Test func staysInsideTheClip() {
        var view = view
        view.center = -3
        #expect(view.center == 0)
        view.center = 99
        #expect(view.center == 10)
        view.center = .nan
        #expect(view.center == 10)
    }

    @Test func aVeryShortClipWorks() {
        let view = TimelineViewport(duration: 0, center: 0, visibleSeconds: 4)
        #expect(view.offset(of: 0, width: 100) == 50)
        #expect(view.seconds(atOffset: 50, width: 0).isFinite)
    }

    /// Enough room for the labels, and steps that are easy to read.
    @Test func theRulerHasRoundSteps() {
        #expect(view.rulerStep(width: 400) == 1)
        #expect(TimelineViewport(duration: 1_200, center: 0, visibleSeconds: 1_200).rulerStep(width: 400) == 300)
        #expect(TimelineViewport(duration: 10, center: 0, visibleSeconds: 0.02).rulerStep(width: 400) == 0.005)
    }
}

struct MarkerEditingTests {
    private let timeline = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
    private func at(_ seconds: Double) -> AudioPosition { timeline.position(atAssetSeconds: seconds) }

    private var document: SessionDocument {
        var document = SessionDocument()
        document.audio = timeline
        document.markers = MarkerTrack(
            beep: Marker(position: at(1), origin: .detected),
            shots: [2, 3, 4].map { Shot(marker: Marker(position: at($0), confidence: 0.9, origin: .detected)) }
        )
        return document
    }

    @Test func nudgesByExactMilliseconds() {
        #expect(at(2).moved(byMilliseconds: 10) == at(2.01))
        #expect(at(2).moved(byMilliseconds: -1) == at(1.999))
        #expect(at(0.005).moved(byMilliseconds: -10) == at(0))
    }

    /// 1 ms isn't a whole number of samples at 44.1 kHz, so the error must not grow with every tap.
    @Test func manySmallNudgesAddUp() {
        var position = AudioPosition(sampleIndex: 0, sampleRate: 44_100)
        for _ in 0..<100 { position = position.moved(byMilliseconds: 1) }
        #expect(DisplayTime(from: AudioPosition(sampleIndex: 0, sampleRate: 44_100), to: position).hundredths == 10)
    }

    @Test func movesTheChosenMarker() throws {
        var document = document
        let shot = document.markers.shots[0].id
        document.markers.move(.shot(shot), to: at(3.5))
        #expect(document.timing?.shots.map(\.time.hundredths) == [200, 250, 300])
        #expect(document.markers.position(of: .shot(shot)) == at(3.5))
        document.markers.move(.beep, to: at(1.5))
        #expect(document.timing?.total?.hundredths == 250)
    }

    /// Moving a sound that was only a suggestion means that the user counts it.
    @Test func movingASuggestionMakesItAShot() throws {
        var track = document.markers
        let suggestion = Marker(position: at(2.5), confidence: 0.3, origin: .detected)
        track.suggestions = [suggestion]
        track.move(.suggestion(suggestion.id), to: at(2.6))
        #expect(track.suggestions.isEmpty)
        #expect(track.shots.map(\.marker.position) == [2, 2.6, 3, 4].map(at))
        #expect(track.position(of: .shot(suggestion.id)) == at(2.6))
    }

    /// Otherwise the same sound could be counted twice.
    @Test func aShotPutOnAnUncertainSoundReplacesIt() {
        for moves in [true, false] {
            var track = document.markers
            track.suggestions = [2.5, 3.5].map { Marker(position: at($0), confidence: 0.3, origin: .detected) }
            if moves { track.move(.shot(track.shots[0].id), to: at(2.51)) } else { track.addShot(at: at(2.51)) }
            #expect(track.suggestions.map(\.position) == [at(3.5)])
        }
    }

    @Test func stepsBetweenTheBeepAndTheShots() {
        let track = document.markers
        #expect(track.marker(after: at(0)) == .beep)
        #expect(track.marker(after: at(1)) == .shot(track.shots[0].id))
        #expect(track.marker(before: at(3)) == .shot(track.shots[0].id))
        #expect(track.marker(after: at(4)) == nil)
        #expect(track.marker(before: at(1)) == nil)
    }

    @Test func findsTheMarkerUnderAFinger() {
        let track = document.markers
        #expect(track.nearestMarker(to: at(2.1), within: 0.2, preferring: nil) == .shot(track.shots[0].id))
        #expect(track.nearestMarker(to: at(2.5), within: 0.2, preferring: nil) == nil)
        // About equally close, the selected one wins, so that it can be moved. Otherwise the one under the finger does.
        let second = MarkerReference.shot(track.shots[1].id)
        #expect(track.nearestMarker(to: at(2.45), within: 1, preferring: second) == second)
        #expect(track.nearestMarker(to: at(2.1), within: 1, preferring: second) == .shot(track.shots[0].id))
    }

    @Test func snapsToTheNearestSound() {
        let sounds = [1.0, 2.0, 2.03].map(at)
        #expect(at(2.02).snapped(to: sounds, within: 0.05) == at(2.03))
        #expect(at(1.5).snapped(to: sounds, within: 0.05) == at(1.5))
    }

    @Test func trimsWithoutTouchingTheTimes() {
        var document = document
        let before = document.timing
        document.trimStart(at: 0.5, duration: 10)
        #expect(document.trim == 0.5...10)
        document.trimEnd(at: 6, duration: 10)
        #expect(document.trim == 0.5...6)
        #expect(document.timing == before)
    }

    /// A dragged handle stops at the other one, instead of pushing it away.
    @Test func aTrimHandleStopsAtTheOtherOne() {
        var document = document
        #expect(document.trimRange(moving: .start, to: 2, duration: 10) == 2...10)
        document.setTrim(2...6, duration: 10)
        #expect(document.trimRange(moving: .start, to: 9, duration: 10) == 5.5...6)
        #expect(document.trimRange(moving: .end, to: 1, duration: 10) == 2...2.5)
        #expect(document.trimRange(moving: .start, to: -4, duration: 10) == 0...6)
        #expect(document.trimRange(moving: .end, to: 40, duration: 10) == 2...10)
        #expect(document.trimRange(moving: .end, to: .nan, duration: 10) == 2...6)
        #expect(SessionDocument().trimRange(moving: .start, to: 0.2, duration: 0.3) == 0...0.3)
        document.setTrim(0...10, duration: 10)
        #expect(document.trim == nil)
    }

    /// Half a second added to a dragged start is sometimes a hair less than half a second.
    @Test func theShortestTrimIsAlwaysAccepted() {
        for step in 0..<2000 {
            var document = document
            let start = Double(step) * 0.00137
            document.setTrim(start...9, duration: 10)
            let shortest = document.trimRange(moving: .end, to: 0, duration: 10)
            document.setTrim(shortest, duration: 10)
            #expect(document.trim == shortest)
        }
    }

    @Test func fitsTheTrimToTheRun() {
        var document = document
        // The beep is at 1 s and the last shot at 4 s.
        #expect(document.runRange(duration: 10) == 0...6)
        document.markers.setBeep(at: at(1.5))
        document.markers.move(.beep, to: at(3.5))
        #expect(document.runRange(duration: 10) == 1.5...6)
        #expect(document.runRange(duration: 5) == 1.5...5)
        #expect(SessionDocument().runRange(duration: 10) == nil)
    }

    @Test func aTrimAlwaysLeavesSomethingToSee() throws {
        var document = document
        document.trimEnd(at: 6, duration: 10)
        document.trimStart(at: 5.9, duration: 10)
        // Past the old end, the chosen place counts and the other end gives way.
        #expect(document.trim == 5.9...10)
        document.trimEnd(at: 3, duration: 10)
        #expect(document.trim == 0...3)
        document.trimStart(at: 9.9, duration: 10)
        let trim = try #require(document.trim)
        #expect(trim == 9.5...10)
        document.trimStart(at: .nan, duration: 10)
        #expect(document.trim == trim)
        document.trimStart(at: 0, duration: 10)
        document.trimEnd(at: 10, duration: 10)
        #expect(document.trim == nil)
        // Too short to trim at all.
        document.trimStart(at: 0.1, duration: 0.3)
        #expect(document.trim == nil)
    }

    @Test(arguments: [("5.87", 587), ("5,87", 587), ("12", 1_200), (" 5.8 ", 580), ("0.05", 5), ("5.879", nil), ("", nil),
                      ("-1", nil), ("5.8.7", nil), (".", nil), (".5", 50), ("99999999999999999999", nil), ("٣", nil)] as [(String, Int?)])
    func readsATypedTime(text: String, hundredths: Int?) {
        #expect(DisplayTime(text: text)?.hundredths == hundredths)
    }
}
