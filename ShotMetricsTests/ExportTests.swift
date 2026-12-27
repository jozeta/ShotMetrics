import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
import UIKit
@testable import ShotMetrics

@MainActor
final class ExportTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ExportTests-\(UUID())")
    private let store: SessionStore

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func opened() async throws -> (Session, EditorModel) {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let copy = root.appending(path: "\(UUID()).mov")
        try FileManager.default.copyItem(at: repository.appending(path: "Fixtures/Synthetic/sample.mov"), to: copy)
        let session = try store.addVideo(copy, filmedAt: nil)
        let analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        let model = EditorModel(session: session, store: store, analyser: analyser)
        await model.load()
        return (session, model)
    }

    private func exporting(freeBytes: Int64 = .max, save: @escaping (URL) async throws -> Void = { _ in }) async throws -> ExportModel {
        let (_, editor) = try await opened()
        return ExportModel(
            editor: editor, folder: root.appending(path: "Exports"), freeBytes: { freeBytes }, saveToPhotos: save
        )
    }

    @Test func exportsAndSaves() async throws {
        var saved: URL?
        let model = try await exporting { saved = $0 }
        model.start()
        #expect(model.isWorking)
        await model.waitUntilDone()
        guard case .finished(let file) = model.state else { Issue.record("\(model.state)"); return }
        #expect(FileManager.default.fileExists(atPath: file.path) && file.pathExtension == "mp4")
        await model.save()
        #expect(saved == file && model.saving == .saved)
        // Another setting means another video.
        model.settings.hasOverlay = false
        guard case .idle = model.state else { Issue.record("\(model.state)"); return }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aFullPhoneIsNoticedBeforehand() async throws {
        let model = try await exporting(freeBytes: 1_000)
        model.start()
        guard case .failed(.diskFull) = model.state else { Issue.record("\(model.state)"); return }
    }

    @Test func startsOverAfterTheAppWasLeft() async throws {
        let model = try await exporting()
        model.start()
        model.leftApp()
        guard case .waiting = model.state else { Issue.record("\(model.state)"); return }
        model.cameBack()
        await model.waitUntilDone()
        guard case .finished = model.state else { Issue.record("\(model.state)"); return }
        // Nothing to start over here.
        model.leftApp()
        guard case .finished = model.state else { Issue.record("\(model.state)"); return }
    }

    @Test func cancellingGoesBackToTheSettings() async throws {
        let model = try await exporting()
        model.start()
        model.cancel()
        guard case .idle = model.state else { Issue.record("\(model.state)"); return }
        model.leftApp()
        model.cameBack()
        #expect(!model.isWorking)
    }

    /// Photos is still reading the file.
    @Test func leavingWhileSavingKeepsTheVideoUntilItIsSaved() async throws {
        let (steps, signal) = AsyncStream.makeStream(of: Void.self)
        var existed = false
        let model = try await exporting { file in
            for await _ in steps { break }
            existed = FileManager.default.fileExists(atPath: file.path)
        }
        model.start()
        await model.waitUntilDone()
        guard case .finished(let file) = model.state else { Issue.record("\(model.state)"); return }
        let saving = Task { await model.save() }
        while model.saving != .saving { await Task.yield() }
        #expect(model.isBusy)
        model.cancel()
        signal.yield()
        await saving.value
        #expect(existed)
        // Then it is cleaned away.
        #expect(!FileManager.default.fileExists(atPath: file.path) && !model.isBusy)
    }

    @Test func theFileNameTellsTheDateOnlyWhenAsked() async throws {
        let model = try await exporting()
        #expect(model.fileName == "ShotMetrics")
        model.settings.keepsDateAndPlace = true
        let calendar = Calendar.current
        for hour in [0, 23] {
            // Just after and just before midnight where the phone is.
            let time = try #require(calendar.date(from: DateComponents(year: 2026, month: 12, day: 28, hour: hour, minute: 30)))
            (model.editor as? EditorModel)?.session.createdAt = time
            #expect(model.fileName == "ShotMetrics 2026-12-28")
        }
    }

    /// Slow playback needs every picture that was filmed.
    @Test func thePreviewShowsEveryRecordedFrame() async throws {
        let (_, editor) = try await opened()
        let source = try #require(editor.source)
        let preview = try #require(editor.preview(ExportSettings(preset: .messaging)))
        #expect(abs(preview.frameDuration.seconds - 1 / source.framesPerSecond) < 0.0001)
    }

    @Test func aFailedSaveIsTold() async throws {
        let model = try await exporting { _ in throw PhotoLibrary.NoAccess() }
        model.start()
        await model.waitUntilDone()
        await model.save()
        #expect(model.saving == .noAccess)
    }
}
