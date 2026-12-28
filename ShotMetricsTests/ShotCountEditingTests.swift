import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Says how many shots there were in the made-up recording with shots at 1.50, 1.75, 2.60 and 2.85 s after the beep.
@MainActor
final class ShotCountEditingTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ShotCountEditingTests-\(UUID())")
    private let store: SessionStore

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func opened() async throws -> EditorModel {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let copy = root.appending(path: "\(UUID()).mov")
        try FileManager.default.copyItem(at: repository.appending(path: "Fixtures/Synthetic/sample.mov"), to: copy)
        let analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        let model = EditorModel(session: try store.addVideo(copy, filmedAt: nil), store: store, analyser: analyser)
        await model.load()
        return model
    }

    @Test func theCountIsKeptWithTheRunAndCanBeUndone() async throws {
        let model = try await opened()
        #expect(model.shotCount == nil && model.countedShots == 4 && model.countProblem == nil)
        model.setShotCount(3)
        #expect(model.countedShots == 3 && model.document.markers.suggestions.count >= 1)
        #expect(try store.document(of: model.session).detection?.shotCount == 3)
        model.undo()
        #expect(model.shotCount == nil && model.countedShots == 4)
        model.redo()
        #expect(model.shotCount == 3 && model.countedShots == 3)
        model.setShotCount(nil)
        #expect(model.countedShots == 4)
    }

    /// Adding the right one takes away a wrong one.
    @Test func anAddedShotTakesThePlaceOfTheLeastLikely() async throws {
        let model = try await opened()
        model.setShotCount(4)
        model.addShot(atSeconds: 4.3)
        #expect(model.countedShots == 4)
        let left = try #require(model.document.markers.suggestions.first)
        model.acceptSuggestion(left.id)
        #expect(model.countedShots == 4 && model.document.markers.shots.contains { $0.id == left.id })
    }

    /// It gets a time when it is moved past the beep, so another one gives way.
    @Test func aShotMovedPastTheBeepIsCounted() async throws {
        let model = try await opened()
        model.setShotCount(4)
        let beep = try #require(model.document.markers.beep).position
        model.addShot(atSeconds: Double(beep.sampleIndex) / Double(beep.sampleRate) - 0.5)
        let own = try #require(model.selection)
        #expect(model.countedShots == 4 && model.document.markers.shots.count == 5)
        model.move(own, to: beep.moved(byMilliseconds: 800))
        #expect(model.countedShots == 4 && model.document.markers.shots.count == 4 && model.countProblem == nil)
        model.move(own, to: beep.moved(byMilliseconds: -500))
        #expect(model.countedShots == 4 && model.document.markers.shots.count == 5)
    }

    @Test func tellsWhenTheCountCannotBeReached() async throws {
        let model = try await opened()
        model.setShotCount(40)
        #expect(model.countedShots < 40 && model.countProblem == .tooFewSounds)
        model.setShotCount(4)
        for shot in model.document.markers.shots {
            model.startScoring(shot.id)
            model.score(.alpha)
        }
        #expect(model.countedShots == 4 && model.countProblem == nil)
        model.setShotCount(2)
        #expect(model.countedShots == 4 && model.countProblem == .tooManyOfYourOwn)
    }

    /// A timer knows every shot, so nothing is added to its list.
    @Test func theTimesOfATimerReplaceTheCount() async throws {
        let model = try await opened()
        model.setShotCount(3)
        let match = try await model.match(timerText: "1.50\n1.75\n2.60\n2.85").get()
        model.apply(match)
        #expect(model.shotCount == nil && model.countedShots == 4)
        #expect(try store.document(of: model.session).detection?.shotCount == nil)
    }
}
