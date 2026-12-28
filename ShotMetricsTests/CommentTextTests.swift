import CoreImage
import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Texts written on the video.
@MainActor
final class CommentTextTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "CommentTextTests-\(UUID())")
    private let store: SessionStore
    private let screen = CGSize(width: 300, height: 300)

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func opened() async throws -> CommentsModel {
        let copy = root.appending(path: "copy.mov")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov")
        try FileManager.default.copyItem(at: sample, to: copy)
        let session = try store.addVideo(copy, filmedAt: nil)
        let editor = EditorModel(
            session: session, store: store, analyser: RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        )
        await editor.load()
        let model = CommentsModel(editor: editor, recorder: FakeVoiceRecorder())
        model.shape = .text
        return model
    }

    private func write(_ text: String, at point: CGPoint, _ model: CommentsModel) {
        model.tapText(at: point, in: screen)
        model.draft?.text = text
        model.saveDraft()
    }

    @Test func aTapWritesAndATapOnATextChangesIt() async throws {
        let model = try await opened()
        write("Slow reload", at: CGPoint(x: 150, y: 90), model)
        let text = try #require(model.editor.document.sketches?.first)
        #expect(text.text == "Slow reload" && text.points == [Sketch.Point(x: 0.5, y: 0.3)] && model.draft == nil)
        model.tapText(at: CGPoint(x: 155, y: 92), in: screen)
        #expect(model.draft?.text == "Slow reload")
        model.draft?.text = "Better"
        model.saveDraft()
        #expect(model.editor.document.sketches?.map(\.text) == ["Better"] && model.editor.document.sketches?.first?.id == text.id)
        // Nothing written is nothing changed.
        write("  ", at: CGPoint(x: 150, y: 90), model)
        write(" ", at: CGPoint(x: 150, y: 250), model)
        #expect(model.editor.document.sketches?.map(\.text) == ["Better"])
        model.undo()
        #expect(model.editor.document.sketches?.map(\.text) == ["Slow reload"])
    }

    /// There is no place to tap, so what is shown must not be taken for what is meant.
    @Test func voiceOverWritesANewTextBesideAnother() async throws {
        let model = try await opened()
        write("Old", at: CGPoint(x: 20, y: 20), model)
        model.startWriting(at: Sketch.Point(x: 0.5, y: 0.5), changing: nil)
        #expect(model.draft?.changing == nil && model.draft?.text.isEmpty == true)
        model.draft?.text = "New"
        model.saveDraft()
        #expect(model.shownTexts.map(\.text) == ["Old", "New"])
        model.startWriting(at: Sketch.Point(x: 0.5, y: 0.5), changing: model.shownTexts.first)
        #expect(model.draft?.text == "Old")
    }

    @Test func aTextThatLosesLettersIsKnown() throws {
        func layout(fills: Bool) -> FrameLayout {
            FrameLayout(sourceWidth: 1_920, sourceHeight: 1_080, aspect: .tall, fills: fills, position: 0.5, shortSide: 1_080)
        }
        let long = try #require(Sketch(text: "Look at the next target now", colour: .white, start: 0, at: Sketch.Point(x: 0.5, y: 0.5)))
        #expect(long.isTextCutOff(in: layout(fills: true)) && !long.isTextCutOff(in: layout(fills: false)))
        let short = try #require(Sketch(text: "Grip", colour: .white, start: 0, at: Sketch.Point(x: 0.5, y: 0.5)))
        #expect(!short.isTextCutOff(in: layout(fills: true)))
    }

    @Test func aTextFollowsTheFinger() async throws {
        let model = try await opened()
        write("Here", at: CGPoint(x: 150, y: 90), model)
        // Beside it, nothing moves.
        model.dragText(from: CGPoint(x: 20, y: 250), to: CGPoint(x: 90, y: 250), in: screen)
        #expect(model.drawing == nil)
        for x in [160.0, 180, 210] { model.dragText(from: CGPoint(x: 150, y: 90), to: CGPoint(x: x, y: 150), in: screen) }
        #expect(model.finishDrawing())
        let place = try #require(model.editor.document.sketches?.first?.points.first)
        #expect(model.editor.document.sketches?.count == 1 && abs(place.x - 0.7) < 0.01 && abs(place.y - 0.5) < 0.01)
    }

    @Test func aHugePasteIsCutOff() async throws {
        let model = try await opened()
        write(String(repeating: "a", count: 100_000), at: CGPoint(x: 150, y: 90), model)
        #expect(model.editor.document.sketches?.first?.text?.count == Sketch.longestText)
    }

    /// Also at an edge, and when it needs several lines.
    @Test func allOfATextIsDrawnInsideThePicture() throws {
        let frame = CGSize(width: 360, height: 640), layout = FrameLayout(
            sourceWidth: 360, sourceHeight: 640, aspect: .original, fills: false, position: 0.5, shortSide: 360
        )
        for (words, x) in [("Grip", 0.5), ("Grip", 0), (String(repeating: "Look at the target ", count: 4), 1.0)] {
            let text = try #require(Sketch(text: words, colour: .white, start: 0, at: Sketch.Point(x: x, y: 0.25)))
            let box = text.textBox(in: CGRect(origin: .zero, size: frame))
            #expect(CGRect(origin: .zero, size: frame).contains(box) && box.height > 20)
            let image = try #require(OverlayRenderer.standard.image(of: [text], on: layout, in: frame))
            let drawn = try #require(try bounds(of: image, frame))
            // The dark edge reaches a little outside the letters.
            #expect(box.insetBy(dx: -4, dy: -4).contains(drawn) && drawn.width > box.width * 0.6, "\(drawn) in \(box)")
        }
    }

    /// The letters of a font are wider in small sizes, so a line could be broken elsewhere in the exported video than on the screen.
    @Test func aTextHasTheSameLinesInEverySize() throws {
        for count in 6...26 {
            let text = try #require(Sketch(
                text: String(repeating: "il ", count: count), colour: .white, start: 0, at: Sketch.Point(x: 0.5, y: 0.5)
            ))
            let shapes = [270.0, 360, 720, 1_080, 2_160].map { width in
                let box = text.textBox(in: CGRect(x: 0, y: 0, width: width, height: width * 16 / 9))
                return CGSize(width: box.width / width, height: box.height / width)
            }
            for shape in shapes {
                #expect(abs(shape.width - shapes[0].width) < 0.005 && abs(shape.height - shapes[0].height) < 0.005, "\(count): \(shapes)")
            }
        }
    }

    /// Where there is anything, counted from the top.
    private func bounds(of image: CIImage, _ frame: CGSize) throws -> CGRect? {
        let width = Int(frame.width), height = Int(frame.height)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        CIContext().render(
            image, toBitmap: &pixels, rowBytes: width * 4, bounds: CGRect(origin: .zero, size: frame), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
        var found: CGRect?
        for y in 0..<height {
            for x in 0..<width where pixels[(y * width + x) * 4 + 3] > 40 {
                let pixel = CGRect(x: x, y: y, width: 1, height: 1)
                found = found?.union(pixel) ?? pixel
            }
        }
        return found
    }
}
