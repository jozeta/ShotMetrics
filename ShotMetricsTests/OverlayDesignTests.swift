import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
import UIKit
@testable import ShotMetrics

@MainActor
final class OverlayDesignTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "OverlayDesignTests-\(UUID())")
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

    private func designer(_ template: BuiltInTemplate = .minimal) async throws -> DesignerModel {
        let (_, editor) = try await opened()
        editor.setOverlay(template.template)
        return DesignerModel(editor: editor)
    }

    // MARK: Session

    @Test func theDesignIsSavedAndUndoneWithEverythingElse() async throws {
        let (session, model) = try await opened()
        #expect(model.template == BuiltInTemplate.splitList.template)
        model.setOverlay(BuiltInTemplate.broadcast.template)
        #expect(try store.document(of: session).overlay == BuiltInTemplate.broadcast.template)
        model.undo()
        #expect(model.template == BuiltInTemplate.splitList.template)
    }

    @Test func exportSettingsAreRememberedButNotUndone() async throws {
        let (session, model) = try await opened()
        model.setOverlay(BuiltInTemplate.broadcast.template)
        model.setExport(ExportSettings(preset: .social))
        #expect(try store.document(of: session).export == ExportSettings(preset: .social))
        model.undo()
        #expect(model.exportSettings == ExportSettings(preset: .social))
        #expect(!model.canUndo)
        #expect(try store.document(of: session).export == ExportSettings(preset: .social))
    }

    @Test func namesReachTheOverlay() async throws {
        let (session, model) = try await opened()
        var details = RunDetails(document: model.document, division: nil, names: model.names)
        details.names = RunNames(shooter: "  Kim ", drill: "El Presidente")
        model.apply(details)
        #expect(session.shooter == "Kim" && session.drill == "El Presidente")
        #expect(model.run != OverlayRun(document: model.document, names: .init(), division: nil, decimalSeparator: "."))
        model.undo()
        #expect(session.shooter.isEmpty && model.names == RunNames())
    }

    // MARK: Designer

    @Test func draggingMovesSnapsAndIsOneStepToUndo() async throws {
        let model = try await designer()
        let clock = try #require(model.template.elements.first)
        let start = try #require(model.boxes(at: 2)[clock.id])
        model.touch(.init(start: start.centre, seconds: 2))
        #expect(model.selection == clock.id)
        // Nearly in the middle of the frame, from left to right and from top to bottom.
        let frame = model.frame
        model.touch(.init(start: start.centre, translation: CGSize(width: frame.width * 0.1, height: frame.height * 0.1), seconds: 2))
        #expect(model.selected?.placement(for: model.aspect).x ?? 0.5 > 0.5)
        model.touch(.init(
            start: start.centre, translation: CGSize(width: frame.width * 0.01, height: frame.height * 0.51 - start.centre.y), seconds: 2
        ))
        #expect(model.guides == .init(vertical: 0.5, horizontal: 0.5))
        model.endTouch()
        #expect(model.guides == .init())
        #expect(model.selected?.placement(for: model.aspect).y == 0.5)
        model.undo()
        #expect(model.template == BuiltInTemplate.minimal.template)
    }

    @Test func pinchingResizesAndTurnsWithoutMoving() async throws {
        let model = try await designer()
        let clock = try #require(model.template.elements.first)
        let before = clock.placement(for: model.aspect)
        model.select(clock.id)
        let point = CGPoint(x: 5, y: 5)
        model.touch(.init(start: point, magnification: 1.5, rotation: 88, seconds: 2))
        // One finger stays on the screen a little longer.
        model.touch(.init(start: point, translation: CGSize(width: 200, height: 200), seconds: 2))
        model.endTouch()
        let after = try #require(model.selected?.placement(for: model.aspect))
        #expect(abs(after.size - before.size * 1.5) < 0.0001)
        #expect(after.rotation == 90 && after.x == before.x && after.y == before.y)
        // The other shapes keep their layout.
        #expect(model.selected?.placement(for: .portrait) == clock.placement(for: .portrait))
    }

    @Test func sizesStayWithinLimits() async throws {
        let model = try await designer()
        model.select(model.template.elements[0].id)
        for magnification in [1_000, 0, -Double.infinity, .nan] {
            model.touch(.init(start: .zero, magnification: magnification, seconds: 2))
            model.endTouch()
            let size = try #require(model.selected?.placement(for: model.aspect).size)
            #expect(OverlayPlacement.sizes.contains(size))
        }
    }

    @Test func layersCanBeReordered() async throws {
        let model = try await designer(.scoreFocus)
        let ids = model.template.elements.map(\.id)
        model.select(ids[0])
        model.moveSelected(forward: true)
        #expect(model.template.elements.prefix(2).map(\.id) == [ids[1], ids[0]])
        model.moveSelected(forward: false)
        model.moveSelected(forward: false)
        #expect(model.template.elements.map(\.id) == ids)
    }

    @Test func addingDuplicatingAndRemoving() async throws {
        let model = try await designer()
        model.add(.hitFactor)
        #expect(model.selected?.kind == .hitFactor)
        model.duplicateSelected()
        #expect(model.template.elements.count == 4)
        #expect(Set(model.template.elements.map(\.id)).count == 4)
        model.removeSelected()
        #expect(model.selection == nil && model.template.elements.count == 3)
        model.undo()
        #expect(model.template.elements.count == 4)
        // Nothing from before the designer was opened is undone here.
        model.undo()
        model.undo()
        #expect(model.template == BuiltInTemplate.minimal.template && !model.canUndo)
    }

    @Test func quickChangesBecomeOneStep() async throws {
        let model = try await designer()
        model.select(model.template.elements[0].id)
        for value in stride(from: 0.1, through: 0.9, by: 0.1) { model.change(isFinal: false) { $0.style.opacity = value } }
        #expect(model.selected?.style.opacity ?? 0 > 0.85)
        #expect(model.canUndo)
        model.undo()
        #expect(model.template == BuiltInTemplate.minimal.template)
        model.redo()
        #expect(model.selected?.style.opacity ?? 0 > 0.85)
    }

    // MARK: Templates and logos

    @Test func hidingTheScoresIsUndoneAndKeptInOwnTemplates() async throws {
        let model = try await designer()
        #expect(model.showsScores)
        model.showsScores = false
        #expect(!model.editor.template.showsScores)
        let folder = root.appending(path: "Templates")
        try TemplateStore(folder: folder).save(model.template, name: "Plain")
        #expect(TemplateStore(folder: folder).templates.first?.showsScores == false)
        model.undo()
        #expect(model.showsScores)
        #expect(!model.canUndo)
    }

    @Test func ownTemplatesAreKept() throws {
        let folder = root.appending(path: "Templates")
        let templates = TemplateStore(folder: folder)
        let saved = try templates.save(BuiltInTemplate.minimal.template, name: "  Mine ")
        #expect(saved.name == "Mine" && saved.id != BuiltInTemplate.minimal.id)
        try templates.rename(saved, to: "Match")
        let copy = try templates.duplicate(templates.templates[0], name: "Another")
        // A damaged file must not take the others with it.
        try Data("no".utf8).write(to: folder.appending(path: "\(UUID()).json"))
        #expect(TemplateStore(folder: folder).templates.map(\.name) == ["Another", "Match"])
        try templates.delete(copy)
        #expect(TemplateStore(folder: folder).templates.map(\.name) == ["Match"])
        #expect(throws: (any Error).self) { try templates.rename(saved, to: " ") }
    }

    @Test func logosAreCheckedAndMadeSmaller() throws {
        let logos = LogoStore(folder: root.appending(path: "Logos"))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let big = UIGraphicsImageRenderer(size: CGSize(width: 3_000, height: 1_500), format: format).pngData { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 1_500, height: 1_500))
        }
        let id = try logos.add(big)
        let image = try #require(logos.image(id))
        #expect(image.width == 1_024 && image.height == 512)
        #expect(image.alphaInfo != .none && image.alphaInfo != .noneSkipLast)
        #expect(throws: (any Error).self) { try logos.add(Data("not a picture".utf8)) }
        #expect(logos.image(UUID()) == nil)
    }

    // MARK: Export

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

    @Test func aFailedSaveIsTold() async throws {
        let model = try await exporting { _ in throw PhotoLibrary.NoAccess() }
        model.start()
        await model.waitUntilDone()
        await model.save()
        #expect(model.saving == .noAccess)
    }
}
