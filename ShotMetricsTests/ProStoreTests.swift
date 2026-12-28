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
    private let count: FreeExportCount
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
        #expect(store.hasBought && store.progress == .idle && store.entitlements.allows(.comparison))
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
        #expect(FreeExportCount.keychain(account: suite).read() == 3)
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
            #expect(store.entitlements.remainingFreeOverlayExports == left)
        }
        // A new start of the app doesn't give more.
        let later = ProStore(count: count)
        await later.refresh()
        #expect(!later.entitlements.canExportWithOverlay)
        model.cancel()
        model.start()
        guard case .idle = model.state else { Issue.record("\(model.state)"); return }
        #expect(model.needed == .overlayExports)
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
