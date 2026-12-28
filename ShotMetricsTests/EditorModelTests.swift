import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Edits the made-up recording with a beep at 1 s and shots at 1.50, 1.75, 2.60 and 2.85 s after it.
@MainActor
final class EditorModelTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "EditorModelTests-\(UUID())")
    private let store: SessionStore
    private let analyser: RecordingAnalyser

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func opened() async throws -> (Session, EditorModel) {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let copy = root.appending(path: "\(UUID()).mov")
        try FileManager.default.copyItem(at: repository.appending(path: "Fixtures/Synthetic/sample.mov"), to: copy)
        let session = try store.addVideo(copy, filmedAt: nil)
        let model = EditorModel(session: session, store: store, analyser: analyser)
        await model.load()
        return (session, model)
    }

    func times(_ model: EditorModel) -> [Int] {
        model.document.timing?.shots.map(\.time.hundredths) ?? []
    }

    private func shot(_ index: Int, of model: EditorModel) -> MarkerReference {
        .shot(model.document.markers.shots[index].id)
    }

    @Test func aNudgeMovesTheSelectedShotAndIsSaved() async throws {
        let (session, model) = try await opened()
        #expect(model.duration > 4)
        #expect(model.peaks?.heights(from: 0, to: model.duration, columns: 100).max() ?? 0 > 0.5)
        model.select(shot(1, of: model))
        model.nudge(byMilliseconds: 10)
        #expect(times(model) == [150, 176, 260, 285])
        #expect(try store.document(of: session) == model.document)
    }

    @Test func everyKindOfEditCanBeUndoneAndRedone() async throws {
        let (session, model) = try await opened()
        #expect(!model.canUndo)
        var versions = [model.document]
        func edited() { versions.append(model.document) }

        model.select(shot(0, of: model))
        model.nudge(byMilliseconds: 10); edited()
        model.score(.alpha); edited()
        model.addShot(atSeconds: 3.2); edited()
        model.removeSelected(); edited()
        model.setBeep(atSeconds: 1.2); edited()
        model.trimStart(atSeconds: 0.5); edited()
        model.settings.sensitivity = 0.9
        model.saveSettings(); edited()
        var details = RunDetails(document: model.document, division: nil)
        details.division = .open
        details.procedurals = 1
        model.apply(details); edited()
        #expect(session.division == .open)

        for version in versions.dropLast().reversed() {
            model.undo()
            #expect(model.document == version)
        }
        #expect(!model.canUndo)
        #expect(session.division == nil)
        #expect(model.settings == DetectionSettings())
        #expect(try store.document(of: session) == versions[0])
        for version in versions.dropFirst() {
            model.redo()
            #expect(model.document == version)
        }
        #expect(session.division == .open)
        #expect(model.settings.sensitivity == 0.9)
    }

    @Test func scoringStepsToTheNextShot() async throws {
        let (_, model) = try await opened()
        model.select(shot(0, of: model))
        for score in [ShotScore.alpha, .charlie, .alpha, .miss] { model.score(score) }
        #expect(model.document.markers.shots.map(\.score) == [.alpha, .charlie, .alpha, .miss])
        #expect(model.selection == shot(3, of: model))
        #expect(model.scoreSummary.isComplete)
        // The same score again takes it away.
        model.score(.miss)
        #expect(model.document.markers.shots[3].score == nil)
        #expect(model.selection == shot(3, of: model))
    }

    @Test func theSelectionNeverPointsAtSomethingThatIsGone() async throws {
        let (_, model) = try await opened()
        model.addShot(atSeconds: 3.2)
        #expect(model.selection == shot(2, of: model))
        #expect(times(model) == [150, 175, 220, 260, 285])
        model.undo()
        #expect(model.selection == nil)
        model.removeSelected()
        model.nudge(byMilliseconds: 1)
        #expect(!model.canUndo)
    }

    @Test func snapsToASoundOnlyWhenAsked() async throws {
        let (_, model) = try await opened()
        let marker = shot(1, of: model)
        let start = try #require(model.document.markers.position(of: marker))
        let near = start.moved(byMilliseconds: 8)
        #expect(model.target(for: marker, near: near, within: 0.02) == start)
        model.snaps = false
        #expect(model.target(for: marker, near: near, within: 0.02) == near)
    }

    /// The video has to go back to the marker, also when it is the selected one already.
    @Test func selectingTheSameMarkerAgainIsNoticed() async throws {
        let (_, model) = try await opened()
        model.select(.beep)
        let before = model.focusRequests
        model.select(.beep)
        #expect(model.focusRequests != before)
    }

    /// Or the next score would land on the wrong shot.
    @Test func undoGoesBackToTheShotThatWasScored() async throws {
        let (_, model) = try await opened()
        model.select(shot(0, of: model))
        model.score(.charlie)
        #expect(model.selection == shot(1, of: model))
        model.undo()
        #expect(model.selection == shot(0, of: model))
        model.redo()
        #expect(model.selection == shot(1, of: model))
        model.undo()
        model.score(.alpha)
        #expect(model.document.markers.shots.map(\.score) == [.alpha, nil, nil, nil])
    }

    @Test func trimmingIsOneStepToUndoAndIsSaved() async throws {
        let (session, model) = try await opened()
        let timesBefore = times(model)
        model.setTrim(0.5...3)
        #expect(model.document.trim == 0.5...3)
        #expect(try store.document(of: session).trim == 0.5...3)
        // The beep is at 1 s and the last shot 2.85 s later, so all of this short video is near the run.
        model.trimToRun()
        #expect(model.document.trim == nil)
        model.undo()
        #expect(model.document.trim == 0.5...3)
        model.undo()
        #expect(model.document.trim == nil && !model.canUndo)
        #expect(times(model) == timesBefore)
    }

    /// Opened from the number in the list, and gone when there is nothing left to score.
    @Test func theScoreStripFollowsTheShots() async throws {
        let (_, model) = try await opened()
        let ids = model.document.markers.shots.map(\.id)
        model.select(.shot(ids[0]))
        #expect(!model.isScoring)
        model.startScoring(ids[2])
        #expect(model.isScoring && model.selection == .shot(ids[2]))
        model.score(.steel)
        #expect(model.isScoring && model.selection == .shot(ids[3]))
        #expect(model.scoredShots == 1)
        model.score(.alpha)
        #expect(!model.isScoring && model.scoredShots == 2)
        // Taking a score away keeps it open, to choose another one.
        model.startScoring(ids[3])
        model.score(.alpha)
        #expect(model.isScoring && model.scoredShots == 1)
    }

    /// A shot before the beep has no number, and is not part of what the heading counts.
    @Test func countsOnlyTimedShotsAsScored() async throws {
        let (_, model) = try await opened()
        let shots = model.document.markers.shots
        // One that was moved by hand stays, also when the beep is put after it.
        model.select(.shot(shots[0].id))
        model.nudge(byMilliseconds: 1)
        model.setBeep(atSeconds: model.seconds(of: shots[1].marker.position) + 0.2)
        let early = try #require(model.shotsWithoutTime.first)
        model.startScoring(early.id)
        #expect(model.isScoring)
        model.score(.alpha)
        #expect(model.scoredShots == 0)
        model.startScoring(shots[2].id)
        model.score(.alpha)
        #expect(model.scoredShots == 1)
    }

    @Test func theScoreStripClosesWhenSomethingElseIsDone() async throws {
        let (_, model) = try await opened()
        let first = try #require(model.document.markers.shots.first?.id)
        model.startScoring(first)
        model.select(.beep)
        #expect(!model.isScoring)
        model.startScoring(first)
        model.isTrimming = true
        #expect(!model.isScoring)
        model.startScoring(first)
        #expect(model.isScoring && !model.isTrimming)
        model.removeSelected()
        #expect(!model.isScoring)
        model.startScoring(UUID())
        #expect(!model.isScoring)
    }

    @Test func addingWhereAShotIsSelectsIt() async throws {
        let (_, model) = try await opened()
        let marker = shot(1, of: model)
        model.select(marker)
        model.score(.alpha)
        model.select(marker)
        model.addShot(atSeconds: try #require(model.selectedSeconds) + 0.01)
        #expect(times(model) == [150, 175, 260, 285])
        #expect(model.selection == marker)
    }

    @Test func aDraggedShotDoesNotSnapOntoAnother() async throws {
        let (_, model) = try await opened()
        let other = try #require(model.document.markers.position(of: shot(0, of: model)))
        let near = other.moved(byMilliseconds: 8)
        #expect(model.target(for: shot(1, of: model), near: near, within: 0.02) == near)
    }

    @Test func markersStayInsideTheVideo() async throws {
        let (_, model) = try await opened()
        let last = shot(3, of: model)
        model.move(last, to: AudioPosition(sampleIndex: 48_000 * 60, sampleRate: 48_000))
        #expect(try #require(model.document.markers.position(of: last)).sampleIndex <= Int64(model.duration * 48_000) + 1)
        model.select(last)
        model.nudge(byMilliseconds: 10)
        #expect(try #require(model.selectedSeconds) <= model.duration + 0.001)
    }

    @Test func aSelectedShotDecidesWhatIsPlayed() async throws {
        let (_, model) = try await opened()
        let around = PlayAround(before: 0.2, after: 0.1, repeats: true)
        #expect(model.clip(around) == nil)
        model.select(shot(1, of: model))
        let seconds = try #require(model.selectedSeconds), clip = try #require(model.clip(around))
        #expect(clip == .init(range: (seconds - 0.2)...(seconds + 0.1), repeats: true))
        model.setTrim((seconds - 0.1)...(seconds + 0.5))
        #expect(model.clip(around)?.range.lowerBound == model.shownRange.lowerBound)
        // The user starts there to watch the whole run.
        model.select(.beep)
        #expect(model.clip(around) == nil)
    }

    @Test func showsOtherBeepsWhileTheBeepIsChosen() async throws {
        let (_, model) = try await opened()
        model.setBeep(atSeconds: 1.3)
        model.select(shot(0, of: model))
        #expect(model.beepsToShow.isEmpty)
        model.select(.beep)
        let shown = model.beepsToShow.map { model.seconds(of: $0.position) }
        #expect(shown.count == 1 && shown.allSatisfy { abs($0 - 1) < 0.01 })
    }

    /// The video has played on past the next shots by then.
    @Test func stepsFromTheShotThatWasPlayed() async throws {
        let (_, model) = try await opened()
        model.select(shot(0, of: model))
        #expect(model.step(forward: true, fromSeconds: 3, playedAround: true) == shot(1, of: model))
        #expect(model.step(forward: false, fromSeconds: 3, playedAround: true) == .beep)
        // The second shot is at 2.75 s in the video, right before the playhead.
        #expect(model.step(forward: false, fromSeconds: 3) == shot(1, of: model))
    }

    @Test func stepsFromThePlayhead() async throws {
        let (_, model) = try await opened()
        #expect(model.step(forward: true, fromSeconds: 0) == .beep)
        model.select(.beep)
        // The player stops a little beside the marker.
        #expect(model.step(forward: true, fromSeconds: model.selectedSeconds! - 0.002) == shot(0, of: model))
        #expect(model.step(forward: false, fromSeconds: 0.2) == nil)
    }

    @Test func opensFromTheCacheWithTheSameResult() async throws {
        let (session, model) = try await opened()
        let again = EditorModel(session: session, store: store, analyser: analyser)
        await again.load()
        #expect(again.peaks == model.peaks)
        #expect(again.document == model.document)
    }
}

extension EditorModelTests {
    /// Changing the standard later must not move the shots of a video that is in the library, opened or not.
    @Test func aVideoKeepsTheDetectionItWasAddedWith() async throws {
        let indoors = DetectionSettings(sensitivity: 0.3)
        store.standardDetection = { indoors }
        let (session, model) = try await opened()
        #expect(model.settings == indoors && !model.canUndo)
        let unopened = try store.createSession()
        store.standardDetection = { DetectionSettings(sensitivity: 1) }
        #expect(try store.document(of: session).detection == indoors && store.document(of: unopened).detection == indoors)
        let later = EditorModel(session: session, store: store, analyser: analyser)
        await later.load()
        #expect(later.settings == indoors && later.document == model.document)
        // Nothing to store when it is the usual.
        store.standardDetection = { DetectionSettings() }
        #expect(try store.document(of: store.createSession()).detection == nil)
    }
}

struct RunDetailsTests {
    @Test func readsWhatWasTyped() throws {
        var details = RunDetails(document: SessionDocument(), division: .standard)
        details.power = .measured
        details.bulletWeight = "180"
        details.velocity = "288,5"
        details.velocityUnit = .metresPerSecond
        details.officialTime = "5,87"
        #expect(details.isValid)
        var document = SessionDocument()
        details.apply(to: &document)
        #expect(document.power.powerFactor?.value == 170)
        #expect(document.officialTime?.hundredths == 587)
        #expect(document.power.level(in: .standard) == .major)
        // Opening the form again shows the same.
        #expect(RunDetails(document: document, division: .standard).officialTime == DisplayTime(hundredths: 587).localizedText)
    }

    @Test(arguments: ["", "abc", "12x", "-5", "1e9", "0"])
    func refusesALoadThatMakesNoSense(weight: String) {
        var details = RunDetails(document: SessionDocument(), division: nil)
        details.power = .measured
        details.bulletWeight = weight
        details.velocity = "1000"
        #expect(!details.isValid)
    }

    @Test func refusesAnOddTimeButNotAnEmptyOne() {
        var details = RunDetails(document: SessionDocument(), division: nil)
        #expect(details.isValid)
        details.officialTime = "5.8.7"
        #expect(!details.isValid)
        details.officialTime = "0"
        #expect(!details.isValid)
    }
}

extension EditorModelTests {
    @Test func theTimesOfATimerAreOneStepToUndo() async throws {
        let (session, model) = try await opened()
        model.select(shot(3, of: model))
        model.score(.alpha)
        let before = model.document
        let match = try await model.match(timerText: "1,52\n1,77\n2,20\n2,61").get()
        #expect((match.matched, match.added, match.removed, match.removedScored) == (3, 1, 1, 1))
        model.apply(match)
        #expect(times(model) == [152, 177, 220, 261])
        #expect(try store.document(of: session) == model.document)
        // Searching again keeps what the timer said.
        model.settings.sensitivity = 1
        model.saveSettings()
        #expect(Set(times(model)).isSuperset(of: [152, 177, 220, 261]))
        model.undo()
        model.undo()
        #expect(model.document == before)
    }

    @Test func theTimesOfATimerMoveABeepThatIsTooLate() async throws {
        let (_, model) = try await opened()
        model.setBeep(atSeconds: 4.5)
        #expect(times(model).isEmpty)
        let match = try await model.match(timerText: "1.50\n1.75\n2.60\n2.85").get()
        #expect(match.movesBeep && match.heard == 4)
        model.apply(match)
        #expect(times(model) == [150, 175, 260, 285])
        // Searching again finds nothing that the timer didn't know.
        model.select(shot(3, of: model))
        model.removeSelected()
        #expect(times(model) == [150, 175, 260])
    }

    @Test func timesThatCannotBeUsedChangeNothing() async throws {
        let (_, model) = try await opened()
        for text in ["", "abc", "1.50\n1.40", "1.50\n300.00"] {
            let match = try? await model.match(timerText: text).get()
            #expect(match == nil)
        }
        #expect(times(model) == [150, 175, 260, 285] && !model.canUndo)
    }
}
