import AVFoundation
import CoreImage
import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Voice and drawings over the made-up recording: grey, with a beep at 1 s and shots at 2.50, 2.75, 3.60 and 3.85 s.
@MainActor
final class CommentsTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "CommentsTests-\(UUID())")
    private let store: SessionStore
    private let analyser: RecordingAnalyser
    private let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Synthetic/sample.mov")

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func opened() async throws -> EditorModel {
        let copy = root.appending(path: "\(UUID()).mov")
        try FileManager.default.copyItem(at: sample, to: copy)
        let model = EditorModel(session: try store.addVideo(copy, filmedAt: nil), store: store, analyser: analyser)
        await model.load()
        return model
    }

    /// 500 Hz, which nothing else in the recording is.
    private func speak(_ model: EditorModel, at start: Double, for length: Double) throws {
        let file = root.appending(path: "\(UUID()).m4a")
        try FakeVoiceRecorder.write(length, to: file)
        try model.addVoice(file, start: start, length: length)
    }

    private func exported(_ editor: EditorModel, _ change: (inout ExportSettings) -> Void = { _ in }) async throws -> URL {
        let model = ExportModel(editor: editor, folder: root.appending(path: "\(UUID())"), freeBytes: { nil }, saveToPhotos: { _ in })
        var settings = editor.exportSettings
        change(&settings)
        model.settings = settings
        model.prepare()
        await model.waitUntilCut()
        model.start()
        await model.waitUntilDone()
        guard case .finished(let file) = model.state else {
            Issue.record("\(model.state)")
            throw CocoaError(.fileWriteUnknown)
        }
        return file
    }

    /// How strong the voice is in every tenth of a second. Not on the main actor, where other tests wait for a player.
    @concurrent private nonisolated func voice(in file: URL) async throws -> [Double] {
        let audio = try await AudioFileReader().readAudio(from: file), rate = audio.timeline.sampleRate, size = rate / 10
        return stride(from: 0, to: audio.samples.count - size, by: size).map { start in
            var sine = 0.0, cosine = 0.0
            for index in 0..<size {
                let angle = 2 * Double.pi * 500 * Double(index) / Double(rate), sample = Double(audio.samples[start + index])
                sine += sample * sin(angle)
                cosine += sample * cos(angle)
            }
            return hypot(sine, cosine) * 2 / Double(size)
        }
    }

    private func heard(in file: URL) async throws -> ClosedRange<Double>? {
        let levels = try await voice(in: file), loud = levels.indices.filter { levels[$0] > 0.2 }
        return loud.first.map { Double($0) / 10...Double(loud[loud.count - 1] + 1) / 10 }
    }

    @Test func theVoiceIsHeardInTheExportedVideo() async throws {
        let model = try await opened()
        try speak(model, at: 1.6, for: 0.6)
        let range = try await heard(in: exported(model)), with = try #require(range)
        #expect(abs(with.lowerBound - 1.6) < 0.11 && abs(with.upperBound - 2.2) < 0.11, "\(with)")
        let without = try await heard(in: exported(model) { $0.leavesOutVoice = true })
        #expect(without == nil)
        // The recording is as it was, and so is the length of the video.
        let length = try await AVURLAsset(url: exported(model)).load(.duration).seconds
        #expect(abs(length - model.shownRange.upperBound) < 0.1)
    }

    /// The comment follows its moment, and isn't slowed down with it.
    @Test func slowMotionDoesNotSlowTheVoice() async throws {
        let model = try await opened()
        try speak(model, at: 3.2, for: 0.5)
        let file = try await exported(model) {
            var effects = VideoEffects()
            (effects.slowing, effects.part, effects.speed) = (.part, 2.0...3.0, 0.5)
            $0.effects = effects
        }
        let range = try await heard(in: file), with = try #require(range)
        #expect(abs(with.lowerBound - 4.2) < 0.11 && abs(with.upperBound - 4.7) < 0.11, "\(with)")
    }

    @Test func theRecordingIsTurnedDownBehindTheVoice() async throws {
        let model = try await opened()
        func loudest(_ file: URL, _ range: ClosedRange<Double>) async throws -> Float {
            let audio = try await AudioFileReader().readAudio(from: file), rate = Double(audio.timeline.sampleRate)
            return audio.samples[Int(range.lowerBound * rate)..<Int(range.upperBound * rate)].map(abs).max() ?? 0
        }
        let before = try await exported(model)
        // Silence, so that only the recording is heard.
        let file = root.appending(path: "quiet.m4a")
        try FakeVoiceRecorder.write(1, to: file, loudness: 0)
        try model.addVoice(file, start: 2.2, length: 1)
        let after = try await exported(model)
        let (loud, quiet) = (try await loudest(before, 2.45...2.6), try await loudest(after, 2.45...2.6))
        #expect(quiet < loud * 0.35 && quiet > loud * 0.05, "\(quiet) of \(loud)")
        let (last, same) = (try await loudest(before, 3.55...3.7), try await loudest(after, 3.55...3.7))
        #expect(same > last * 0.8, "\(same) of \(last)")
    }

    @Test func theEditorPlaysTheVoiceAndUndoTakesItAway() async throws {
        let model = try await opened()
        #expect(model.voiced.source == nil)
        try speak(model, at: 1, for: 1)
        await model.voiced.waitUntilMade()
        let voiced = try #require(model.voiced.source)
        let sounds = try await voiced.asset.loadTracks(withMediaType: .audio).count
        #expect(sounds == 2 && abs(voiced.duration - model.duration) < 0.05)
        model.undo()
        #expect(model.voiced.source == nil && model.comments.isEmpty)
        model.redo()
        await model.voiced.waitUntilMade()
        #expect(model.voiced.source != nil && model.voiced.problem == nil)
    }

    /// Undo needs the files, and the next launch doesn't.
    @Test func filesOfDeletedCommentsAreRemovedAtTheNextLaunch() async throws {
        let model = try await opened()
        try speak(model, at: 1, for: 0.5)
        try speak(model, at: 3, for: 0.5)
        let kept = try #require(model.document.voice?.last)
        model.removeComment(try #require(model.document.voice?.first).id)
        #expect(try store.folders.voices(of: model.session.id).count == 2)
        #expect(try store.recoverLeftovers().problems.isEmpty)
        #expect(try store.folders.voices(of: model.session.id) == [kept.id])
    }

    // MARK: Drawing

    private func colour(of file: URL, at seconds: Double, x: Double, y: Double) async throws -> [Int] {
        let grabber = AVAssetImageGenerator(asset: AVURLAsset(url: file))
        (grabber.requestedTimeToleranceBefore, grabber.requestedTimeToleranceAfter) = (.zero, .zero)
        let image = try await grabber.image(at: CMTime(seconds: seconds, preferredTimescale: 600)).image
        var pixel = [UInt8](repeating: 0, count: 4)
        let place = CGPoint(x: x * Double(image.width), y: (1 - y) * Double(image.height))
        CIContext().render(
            CIImage(cgImage: image), toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: Int(place.x), y: Int(place.y), width: 1, height: 1),
            format: .RGBA8, colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
        return pixel.prefix(3).map(Int.init)
    }

    private func isRed(_ file: URL, at seconds: Double, x: Double, y: Double) async throws -> Bool {
        // The video is so small that the line is one pixel wide, and pale.
        let colour = try await colour(of: file, at: seconds, x: x, y: y)
        return colour[0] > colour[1] + 25 && colour[0] > colour[2] + 25
    }

    private func redLine(at start: Double) -> Sketch {
        // Upright, on a quarter of the width.
        var sketch = Sketch(shape: .line, colour: Sketch.colours[2], start: start)
        for y in [0.4, 0.6, 0.9] { sketch.add(Sketch.Point(x: 0.25, y: y)) }
        return sketch
    }

    @Test func aDrawingIsInTheExportedVideoForAsLongAsChosen() async throws {
        let model = try await opened()
        model.addSketch(redLine(at: 1))
        let id = try #require(model.document.sketches?.first?.id)
        model.showSketch(id, for: 1)
        let file = try await exported(model)
        let (inside, beside) = (try await isRed(file, at: 1.5, x: 0.25, y: 0.7), try await isRed(file, at: 1.5, x: 0.6, y: 0.7))
        let (before, after) = (try await isRed(file, at: 0.5, x: 0.25, y: 0.7), try await isRed(file, at: 2.5, x: 0.25, y: 0.7))
        #expect(inside && !beside && !before && !after)
        let plain = try await isRed(exported(model) { $0.hasOverlay = false }, at: 1.5, x: 0.25, y: 0.7)
        #expect(!plain)
    }

    /// The same place in the picture, also when its sides are cut off.
    @Test func aDrawingStaysOnThePictureInAnotherShape() async throws {
        let model = try await opened()
        model.addSketch(redLine(at: 1))
        let file = try await exported(model) { ($0.aspect, $0.fills, $0.position) = (.tall, true, 0) }
        // 9:16 of the width is left, from the left edge.
        let (inside, beside) = (try await isRed(file, at: 1.5, x: 0.25 * 16 / 9, y: 0.7), try await isRed(file, at: 1.5, x: 0.2, y: 0.7))
        #expect(inside && !beside)
    }
}

// MARK: - The page

extension CommentsTests {
    @Test func speakingRecordsFromWhereTheVideoIs() async throws {
        let editor = try await opened(), recorder = FakeVoiceRecorder(), model = CommentsModel(editor: editor, recorder: recorder)
        recorder.seconds = 0.8
        model.playback.open(editor)
        model.playback.seek(to: 1.2)
        await model.startSpeaking()
        #expect(model.speakingFrom == 1.2 && model.playback.isSilent && model.playback.isPlaying)
        model.stopSpeaking()
        #expect(model.speakingFrom == nil && !model.playback.isSilent && !model.playback.isPlaying)
        let clip = try #require(editor.document.voice?.first)
        #expect(clip.start == 1.2 && abs(clip.length - 0.8) < 0.05 && editor.canUndo && model.playback.seconds == 1.2)
        model.playback.close()
    }

    @Test func aTapOnTheMicrophoneOrAProblemLeavesNothing() async throws {
        let editor = try await opened(), recorder = FakeVoiceRecorder(), model = CommentsModel(editor: editor, recorder: recorder)
        recorder.seconds = 0.1
        await model.startSpeaking()
        model.stopSpeaking()
        #expect(editor.comments.isEmpty && model.problem == nil)
        recorder.error = NoMicrophone()
        await model.startSpeaking()
        #expect(model.problem is NoMicrophone && model.speakingFrom == nil && !model.playback.isSilent)
    }

    @Test func aTapIsNoDrawing() async throws {
        let editor = try await opened(), model = CommentsModel(editor: editor, recorder: FakeVoiceRecorder())
        model.draw(to: Sketch.Point(x: 0.5, y: 0.5))
        #expect(!model.finishDrawing() && editor.comments.isEmpty)
        model.shape = .arrow
        for x in [0.2, 0.4, 0.8] { model.draw(to: Sketch.Point(x: x, y: 0.5)) }
        #expect(model.finishDrawing() && editor.document.sketches?.first?.shape == .arrow && model.drawing == nil)
    }

    /// What was made with Pro stays and can be deleted, but nothing is added without it.
    @Test func withoutProNothingIsAdded() async throws {
        let editor = try await opened(), free = ProStore(count: nil)
        await free.refresh()
        let model = CommentsModel(editor: editor, recorder: FakeVoiceRecorder(), pro: free)
        #expect(!model.canAdd)
        for x in [0.2, 0.5, 0.8] { model.draw(to: Sketch.Point(x: x, y: x)) }
        // As a tap, it still plays the video.
        #expect(model.drawing == nil && !model.finishDrawing())
        await model.startSpeaking()
        #expect(model.speakingFrom == nil && editor.comments.isEmpty)
    }

    /// The page is closed, or the app left, while the phone still asks for the microphone.
    @Test func leavingBeforeTheMicrophoneIsOnRecordsNothing() async throws {
        let editor = try await opened(), recorder = FakeVoiceRecorder(), model = CommentsModel(editor: editor, recorder: recorder)
        recorder.delay = .milliseconds(200)
        let start = Task { await model.startSpeaking() }
        try await Task.sleep(for: .milliseconds(50))
        model.leave()
        await start.value
        #expect(model.speakingFrom == nil && !recorder.isRecording && !model.playback.isPlaying && !model.playback.isSilent)
        #expect(editor.comments.isEmpty)
    }

    /// A call can stop the recorder before the app does. What was said is in the file.
    @Test func theLengthIsThatOfTheFile() async throws {
        let editor = try await opened(), recorder = FakeVoiceRecorder(), model = CommentsModel(editor: editor, recorder: recorder)
        recorder.seconds = 1
        await model.startSpeaking()
        recorder.interrupt()
        model.stopSpeaking()
        #expect(try abs(#require(editor.document.voice?.first).length - 1) < 0.05)
        // Nothing usable in it, which has to be told.
        await model.startSpeaking()
        recorder.damage()
        model.stopSpeaking()
        #expect(editor.document.voice?.count == 1 && model.problem != nil)
    }

    /// The others are still heard, and the export works.
    @Test func aDamagedCommentIsLeftOutAndTold() async throws {
        let model = try await opened()
        try speak(model, at: 1.6, for: 0.5)
        try speak(model, at: 3, for: 0.5)
        let damaged = try #require(model.spoken.last)
        try Data("nonsense".utf8).write(to: damaged.file)
        let again = EditorModel(session: model.session, store: store, analyser: analyser)
        await again.load()
        #expect(again.voiced.source != nil && again.voiced.unreadable == [damaged.clip.id])
        let range = try await heard(in: exported(again)), with = try #require(range)
        #expect(abs(with.lowerBound - 1.6) < 0.11 && abs(with.upperBound - 2.1) < 0.11, "\(with)")
    }

    @Test func thePreviewIsQuietWhenTheVoiceIsLeftOut() async throws {
        let model = try await opened(), playback = Playback()
        try speak(model, at: 1.6, for: 0.5)
        await model.voiced.waitUntilMade()
        playback.openVideo(of: model)
        let with = try await playback.player.currentItem?.asset.loadTracks(withMediaType: .audio).count
        playback.openVideo(of: model, hasVoice: false)
        let without = try await playback.player.currentItem?.asset.loadTracks(withMediaType: .audio).count
        #expect(with == 2 && without == 1)
        playback.close()
    }

    /// Undoing a score that isn't on this page would not be noticed.
    @Test func undoStaysOnThePage() async throws {
        let editor = try await opened()
        editor.startScoring(editor.document.markers.shots[0].id)
        editor.score(.alpha)
        let model = CommentsModel(editor: editor, recorder: FakeVoiceRecorder())
        #expect(editor.canUndo && !model.canUndo)
        for x in [0.2, 0.8] { model.draw(to: Sketch.Point(x: x, y: 0.5)) }
        model.finishDrawing()
        #expect(model.canUndo)
        model.undo()
        model.undo()
        #expect(!model.canUndo && model.canRedo && editor.comments.isEmpty && editor.document.markers.shots[0].score == .alpha)
        model.redo()
        #expect(editor.comments.count == 1)
    }

    /// Where the video stops, there is nothing after it to show the drawing in.
    @Test func aDrawingOnTheLastPictureCanBeSeen() async throws {
        let editor = try await opened(), model = CommentsModel(editor: editor, recorder: FakeVoiceRecorder())
        model.playback.open(editor)
        model.playback.seek(to: editor.shownRange.upperBound)
        for x in [0.2, 0.8] { model.draw(to: Sketch.Point(x: x, y: 0.5)) }
        model.finishDrawing()
        let sketch = try #require(editor.document.sketches?.first)
        #expect(sketch.start <= editor.shownRange.upperBound - 0.99 && sketch.isShown(at: editor.shownRange.upperBound))
        model.playback.close()
    }
}
