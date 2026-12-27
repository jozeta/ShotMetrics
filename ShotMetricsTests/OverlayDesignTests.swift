import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
import UIKit
@testable import ShotMetrics

/// One at a time, because the chosen fonts are the same for all of the app.
@MainActor
@Suite(.serialized)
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
        #expect(model.template == BuiltInTemplate.standard.template)
        model.setOverlay(BuiltInTemplate.broadcast.template)
        #expect(try store.document(of: session).overlay == BuiltInTemplate.broadcast.template)
        model.undo()
        #expect(model.template == BuiltInTemplate.standard.template)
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

    /// One handle for each, and neither does the other's work.
    @Test func theHandlesOnlyDoTheirOwnThing() async throws {
        let model = try await designer()
        model.select(model.template.elements[0].id)
        // So little that it would be made straight if it were being turned.
        model.change { element in
            var place = element.placement(for: model.aspect)
            place.rotation = 2
            element.setPlacement(place, for: model.aspect)
        }
        let before = try #require(model.selected?.placement(for: model.aspect))
        let centre = CGPoint(x: 100, y: 100)
        // Twice as far from the middle, and a quarter of a turn.
        let (from, end) = (CGPoint(x: 110, y: 100), CGPoint(x: 100, y: 120))
        model.touch(.resizing(from: from, end: end, around: centre, seconds: 2))
        model.endTouch()
        let resized = try #require(model.selected?.placement(for: model.aspect))
        #expect(abs(resized.size - before.size * 2) < 0.0001)
        #expect(resized.rotation == 2 && resized.x == before.x && resized.y == before.y)
        model.touch(.turning(from: from, end: end, around: centre, seconds: 2))
        model.endTouch()
        let turned = try #require(model.selected?.placement(for: model.aspect))
        #expect(turned.rotation == 90 && turned.size == resized.size && turned.x == before.x && turned.y == before.y)
    }

    /// The second finger often comes a moment after the first, which has then already moved a little.
    @Test func aPinchThatStartsAsADragWorksOnTheSelectedElement() async throws {
        let model = try await designer()
        let chosen = model.template.elements[0], other = model.template.elements[1]
        let size = chosen.placement(for: model.aspect).size
        // First from an empty place, then from on top of another element.
        let box = try #require(model.boxes(at: 2.6)[other.id])
        for start in [CGPoint(x: 1, y: model.frame.height / 2), box.centre] {
            model.select(chosen.id)
            model.touch(.init(start: start, translation: CGSize(width: 30, height: 0), seconds: 2.6))
            model.touch(.init(start: start, translation: CGSize(width: 30, height: 0), magnification: 1.5, seconds: 2.6))
            model.endTouch()
            #expect(model.selection == chosen.id)
            #expect(abs((model.selected?.placement(for: model.aspect).size ?? 0) - size * 1.5) < 0.0001)
            #expect(model.template.elements[1] == other)
            model.undo()
            #expect(model.template.elements[0] == chosen)
        }
    }

    @Test func undoAndRedoStayWithinTheDesigner() async throws {
        let (_, editor) = try await opened()
        let shots = editor.document.markers.shots
        for step in 0..<210 {
            editor.select(.shot(shots[step % 4].id))
            editor.nudge(byMilliseconds: 1)
        }
        editor.select(.shot(shots[0].id))
        editor.removeSelected()
        editor.undo()
        let model = DesignerModel(editor: editor)
        // The step that could be redone is a shot, which isn't on this screen.
        #expect(!model.canRedo && !model.canUndo)
        model.redo()
        #expect(editor.document.markers.shots.count == 4)
        model.add(.countdown)
        #expect(model.canUndo)
        model.undo()
        #expect(!model.template.elements.contains { $0.kind == .countdown } && !model.canUndo && model.canRedo)
        model.redo()
        #expect(model.template.elements.contains { $0.kind == .countdown } && !model.canRedo)
    }

    /// The picture may take a while to arrive, and the user has gone on to something else.
    @Test func aNewLogoGoesToTheElementItWasChosenFor() async throws {
        let model = try await designer()
        let first = UUID(), second = UUID()
        model.add(.logo, imageID: first)
        let logo = try #require(model.selection)
        model.select(model.template.elements[0].id)
        model.setLogo(second, for: logo)
        #expect(model.template.elements.first { $0.id == logo }?.imageID == second)
        #expect(model.template.elements[0].imageID == nil)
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
        // The list starts with what is in front, which is drawn last.
        let listed = Array(model.template.elements.map(\.id).reversed())
        model.moveInList(from: [0], to: 2)
        #expect(model.template.elements.map(\.id).reversed() == [listed[1], listed[0]] + listed.dropFirst(2))
        model.moveInList(from: [listed.count - 1], to: 0)
        #expect(model.template.elements.last?.id == listed.last)
        model.undo()
        model.undo()
        #expect(model.template.elements.map(\.id).reversed() == listed)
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
        model.select(model.template.elements.first { $0.kind == .split }?.id)
        #expect(!model.template.showsScores)
        model.change { $0.hasScore = true }
        #expect(model.editor.template.showsScores)
        let folder = root.appending(path: "Templates")
        try TemplateStore(folder: folder).save(model.template, name: "Plain")
        #expect(TemplateStore(folder: folder).templates.first?.showsScores == true)
        model.undo()
        #expect(!model.template.showsScores)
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
}

extension OverlayDesignTests {
    /// An element that keeps its edge must not jump by half its width when it is touched.
    @Test func draggingAnAnchoredElementFollowsTheFinger() async throws {
        let model = try await designer(.splitList)
        let clock = try #require(model.template.elements.first { $0.kind == .clock })
        let before = try #require(model.boxes(at: 5)[clock.id])
        let step = CGSize(width: -model.frame.width * 0.2, height: -model.frame.height * 0.23)
        model.touch(.init(start: before.centre, seconds: 5))
        model.touch(.init(start: before.centre, translation: step, seconds: 5))
        model.endTouch()
        let after = try #require(model.boxes(at: 5)[clock.id])
        #expect(model.selection == clock.id)
        #expect(abs(after.centre.x - before.centre.x - step.width) < model.frame.width * 0.02)
        #expect(abs(after.centre.y - before.centre.y - step.height) < model.frame.height * 0.02)
    }

    @Test func anAnchoredElementSnapsWithItsMiddle() async throws {
        let model = try await designer(.splitList)
        let clock = try #require(model.template.elements.first { $0.kind == .clock })
        let before = try #require(model.boxes(at: 5)[clock.id])
        let step = CGSize(width: model.frame.width * 0.508 - before.centre.x, height: -model.frame.height * 0.23)
        model.touch(.init(start: before.centre, seconds: 5))
        model.touch(.init(start: before.centre, translation: step, seconds: 5))
        #expect(model.guides.vertical == 0.5)
        #expect(abs(try #require(model.boxes(at: 5)[clock.id]).centre.x - model.frame.width / 2) < 1)
        model.endTouch()
    }

    /// It grows from its middle, like the others, so that the handle follows the finger.
    @Test func resizingAnAnchoredElementKeepsItsMiddle() async throws {
        let model = try await designer(.splitList)
        let clock = try #require(model.template.elements.first { $0.kind == .clock })
        model.select(clock.id)
        model.change { $0.setPlacement(OverlayPlacement(x: 0.6, y: 0.4, size: 0.1), for: model.aspect) }
        let before = try #require(model.boxes(at: 5)[clock.id])
        model.touch(.init(start: before.centre, magnification: 1.5, seconds: 5))
        model.endTouch()
        let after = try #require(model.boxes(at: 5)[clock.id])
        #expect(after.size.width > before.size.width * 1.4)
        #expect(abs(after.centre.x - before.centre.x) < 2)
    }

    @Test func anInvisibleCountdownLeavesRoomForTheOthers() async throws {
        let model = try await designer(.splitList)
        model.add(.countdown)
        let box = try #require(model.selectedBox(at: 5))
        #expect(!model.isVisible(try #require(model.selection), at: 5))
        #expect(box.size.width < model.frame.width * 0.4)
        // The largest of the others also fits in the picture.
        model.add(.text)
        model.change { $0.text = "" }
        model.change { $0.setPlacement(OverlayPlacement(x: 0.5, y: 0.5, size: 0.6), for: model.aspect) }
        #expect(try #require(model.selectedBox(at: 5)).size.width <= model.frame.width)
    }

}

extension OverlayDesignTests {
    // MARK: Standard overlay

    @Test func newVideosStartWithTheChosenOverlay() async throws {
        let before = StandardOverlay.chosenID
        defer { StandardOverlay.chosenID = before }
        StandardOverlay.chosenID = nil
        #expect(StandardOverlay.chosen.template == BuiltInTemplate.standard.template.using(.chosen))
        let standard = BuiltInTemplate.standard.template
        #expect(standard.elements.map(\.kind) == [.clock, .splitList] && !standard.showsScores)
        StandardOverlay.chosenID = BuiltInTemplate.minimal.id
        #expect(try await opened().1.template.id == BuiltInTemplate.minimal.id)

        let own = TemplateStore(folder: root.appending(path: "Own"))
        let mine = try own.save(BuiltInTemplate.light.template, name: "Mine")
        StandardOverlay.chosenID = mine.id
        #expect(StandardOverlay.find(in: own).template == mine)
        // Without it there is still an overlay.
        try own.delete(mine)
        #expect(StandardOverlay.find(in: own).template.id == BuiltInTemplate.standard.id)
    }

    // MARK: Standard fonts

    @Test func newOverlaysStartWithTheChosenFonts() async throws {
        defer { OverlayFonts.chosen = OverlayFonts() }
        let (_, model) = try await opened()
        OverlayFonts.chosen = OverlayFonts(numbers: .din, texts: .futura)
        #expect(OverlayFonts.chosen == OverlayFonts(numbers: .din, texts: .futura))
        #expect(model.template.elements.first { $0.kind == .clock }?.style.font == .din)
        let designer = DesignerModel(editor: model)
        designer.add(.text)
        #expect(designer.selected?.style.font == .futura)
        // From now on this video has a design of its own.
        OverlayFonts.chosen = OverlayFonts()
        #expect(model.template.elements.first { $0.kind == .clock }?.style.font == .din)
    }
}
