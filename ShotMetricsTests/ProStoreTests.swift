import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import StoreKit
import StoreKitTest
import Testing
@testable import ShotMetrics

/// Buys from a made-up App Store, described in ShotMetrics.storekit.
@MainActor
@Suite(.serialized)
final class ProStoreTests {
    private let session: SKTestSession
    private let count: FreeCount
    private let suite = "ProStoreTests-\(UUID())"

    init() throws {
        session = try SKTestSession(configurationFileNamed: "ShotMetrics")
        session.resetToDefaultState()
        session.disableDialogs = true
        session.clearTransactions()
        count = .keychain(account: suite)
    }

    deinit {
        session.clearTransactions()
        FreeAllowance.allCases.forEach { count.of($0).forget() }
        count.forget()
    }

    @Test func buyingOpensEverything() async throws {
        let store = ProStore(count: count)
        // Nobody is told that they haven't paid before the phone has been asked.
        #expect(store.entitlements.hasPro)
        await store.refresh()
        #expect(!store.entitlements.hasPro)
        await store.loadProduct()
        #expect(store.product?.id == ProStore.productID && store.product?.isFamilyShareable == true)
        await store.buy { try await $0.purchase() }
        #expect(store.hasBought && store.progress == .idle && store.entitlements.allows(.trends))
        // The next time the app starts.
        let later = ProStore(count: count)
        await later.refresh()
        #expect(later.hasBought)
    }

    @Test func aRefundTakesItAway() async throws {
        let store = ProStore(count: count)
        await store.loadProduct()
        await store.buy { try await $0.purchase() }
        let bought = try #require(session.allTransactions().first)
        try session.refundTransaction(identifier: bought.identifier)
        for _ in 0..<50 where store.hasBought {
            try await Task.sleep(for: .milliseconds(100))
            await store.refresh()
        }
        #expect(!store.hasBought)
    }

    @Test func restoringSaysWhenThereIsNothing() async throws {
        let store = ProStore(count: count)
        await store.restore {}
        #expect(store.progress == .nothingToRestore)
        _ = try await session.buyProduct(identifier: ProStore.productID)
        // Something bought outside the app arrives a little later.
        for _ in 0..<50 where !store.hasBought {
            try await Task.sleep(for: .milliseconds(100))
            await store.restore {}
        }
        #expect(store.progress == .idle && store.hasBought)
        await store.restore { throw CocoaError(.fileReadUnknown) }
        guard case .failed = store.progress else { Issue.record("\(store.progress)"); return }
        #expect(store.hasBought)
    }

    @Test func waitsForAParent() async throws {
        session.askToBuyEnabled = true
        let store = ProStore(count: count)
        await store.start()
        await store.loadProduct()
        await store.buy { try await $0.purchase() }
        #expect(store.progress == .waitingForApproval && !store.hasBought)
        let waiting = try #require(session.allTransactions().first)
        try session.approveAskToBuyTransaction(identifier: waiting.identifier)
        for _ in 0..<50 where !store.hasBought { try await Task.sleep(for: .milliseconds(100)) }
        #expect(store.hasBought && store.progress == .idle)
        store.stop()
    }

    /// The preferences go away with the app, and can be edited in a backup.
    @Test func theCountIsInTheKeychain() {
        #expect(count.read() == 0)
        count.save(2)
        count.save(3)
        #expect(FreeCount.keychain(account: suite).read() == 3)
        count.save(-5)
        #expect(count.read() == 0)
        count.forget()
        #expect(count.read() == 0)
    }

    @Test func threeVideosWithAnOverlayAreFree() async throws {
        let store = ProStore(count: count)
        await store.refresh()
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await exporting(store, root)
        for left in [2, 1, 0] {
            model.start()
            await model.waitUntilDone()
            guard case .finished = model.state else { Issue.record("\(model.state)"); return }
            #expect(store.entitlements.remaining(.overlayVideos) == left)
        }
        // A new start of the app doesn't give more.
        let later = ProStore(count: count)
        await later.refresh()
        #expect(!later.entitlements.allowsOneMore(.overlayVideos))
        model.cancel()
        model.start()
        guard case .idle = model.state else { Issue.record("\(model.state)"); return }
        #expect(model.needed == .limit(.overlayVideos))
        // Without the overlay it is always free, but not as highlights.
        model.settings.hasOverlay = false
        model.start()
        #expect(model.needed == nil && model.isWorking)
        await model.waitUntilDone()
        guard case .finished = model.state else { Issue.record("\(model.state)"); return }
        model.settings.effects = VideoEffects()
        model.settings.effects?.isHighlights = true
        await model.waitUntilCut()
        model.start()
        #expect(model.needed == .feature(.highlights))
    }

    @Test func slowMotionIsCountedByItselfAndLargeVideosTakePro() async throws {
        count.of(.slowVideos).save(2)
        let store = ProStore(count: count)
        await store.refresh()
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await exporting(store, root)
        model.settings.hasOverlay = false
        model.settings.effects = VideoEffects()
        model.settings.effects?.slowing = .aroundShots
        await model.waitUntilCut()
        model.start()
        await model.waitUntilDone()
        guard case .finished = model.state else { Issue.record("\(model.state)"); return }
        #expect(store.entitlements.remaining(.slowVideos) == 0 && store.entitlements.remaining(.overlayVideos) == 3)
        model.cancel()
        model.start()
        #expect(model.needed == .limit(.slowVideos) && !model.isWorking)
        model.settings.effects = nil
        // The made-up video is small, and isn't enlarged, so it isn't a 4K video whatever is chosen.
        model.settings.resolution = .ultraHD
        model.start()
        #expect(model.needed == nil)
        model.cancel()
        #expect(ExportModel.takesPro(layout(3_840, 2_160)))
        #expect(ExportModel.takesPro(layout(2_160, 2_160)))
        #expect(!ExportModel.takesPro(layout(1_920, 1_080)))
    }

    private func layout(_ width: Double, _ height: Double) -> FrameLayout {
        FrameLayout(
            sourceWidth: width, sourceHeight: height, aspect: .original, fills: true, position: 0.5, shortSide: Int(min(width, height))
        )
    }

    /// The mark is only on videos with an overlay. The user's own film is left as it is.
    @Test func freeVideosWithAnOverlayAreMarked() async throws {
        let store = ProStore(count: count)
        await store.refresh()
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let model = try await exporting(store, root)
        #expect(model.exporter?.painting?.hasMark == true)
        model.settings.hasOverlay = false
        #expect(model.exporter?.painting == nil)
        model.settings.hasOverlay = true
        await store.loadProduct()
        await store.buy { try await $0.purchase() }
        #expect(model.exporter?.painting?.hasMark == false)
    }

    /// What was made with Pro stays and can be deleted, but nothing is added without it.
    @Test func withoutProNoCommentsAreAdded() async throws {
        let free = ProStore(count: count)
        await free.refresh()
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let editor = try #require(try await exporting(free, root).editor as? EditorModel)
        let model = CommentsModel(editor: editor, recorder: FakeVoiceRecorder(), pro: free)
        #expect(!model.canAdd)
        for x in [0.2, 0.5, 0.8] { model.draw(to: Sketch.Point(x: x, y: x)) }
        // As a tap, it still plays the video.
        #expect(model.drawing == nil && !model.finishDrawing())
        await model.startSpeaking()
        #expect(model.speakingFrom == nil && editor.comments.isEmpty)
    }

    /// Correcting the list of the same run isn't another run.
    @Test func aRunTakesItsTimesFromATimerOnce() async throws {
        count.of(.timerRuns).save(2)
        let store = ProStore(count: count)
        await store.refresh()
        let root = FileManager.default.temporaryDirectory.appending(path: suite)
        defer { try? FileManager.default.removeItem(at: root) }
        let editor = try #require(try await exporting(store, root).editor as? EditorModel)
        let match = try await editor.match(timerText: "1.50\n1.75\n2.60\n2.85").get()
        #expect(editor.apply(match, with: store) == nil && store.entitlements.remaining(.timerRuns) == 0)
        #expect(editor.apply(match, with: store) == nil)
        editor.undo()
        #expect(editor.apply(match, with: store) == nil)
        // Also when the run is closed in between.
        editor.undo()
        let reopened = EditorModel(session: editor.session, store: editor.store)
        await reopened.load()
        #expect(reopened.apply(match, with: store) == nil)
        try FileManager.default.removeItem(at: root)
        let other = try #require(try await exporting(store, root).editor as? EditorModel), before = other.document
        let again = try await other.match(timerText: "1.50\n1.75").get()
        #expect(other.apply(again, with: store) == .limit(.timerRuns) && other.document == before)
    }

    private func exporting(_ pro: ProStore, _ root: URL) async throws -> ExportModel {
        let library = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        let copy = root.appending(path: "sample.mov")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov")
        try FileManager.default.copyItem(at: sample, to: copy)
        let analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        let editor = EditorModel(session: try library.addVideo(copy, filmedAt: nil), store: library, analyser: analyser)
        await editor.load()
        return ExportModel(
            editor: editor, folder: root.appending(path: "Exports"), freeBytes: { nil }, saveToPhotos: { _ in }, pro: pro
        )
    }
}
