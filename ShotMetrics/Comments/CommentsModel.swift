import Foundation
import Observation
import ShotMetricsCore

/// Speaking and drawing over a video.
@MainActor
@Observable
final class CommentsModel {
    let editor: EditorModel
    let playback = Playback()
    var shape = Sketch.Shape.line
    var colour = Sketch.colours[0]
    /// Under the finger.
    private(set) var drawing: Sketch?
    /// Where in the video the user began to speak.
    private(set) var speakingFrom: Double?
    private var isStarting = false
    var problem: (any Error)?
    private let recorder: any VoiceRecorder
    private let pro: ProStore
    private var file = URL.temporaryDirectory
    private let positionAtStart: Int
    private var undoneHere = 0

    init(editor: EditorModel, recorder: (any VoiceRecorder)? = nil, pro: ProStore = .shared) {
        self.pro = pro
        self.editor = editor
        positionAtStart = editor.historyPosition
        self.recorder = recorder ?? Self.standardRecorder
    }

    private static var standardRecorder: any VoiceRecorder {
        #if DEBUG
        // UI tests must neither ask for the microphone nor record the room.
        if ProcessInfo.processInfo.arguments.contains("--in-memory-library") { return FakeVoiceRecorder() }
        #endif
        return PhoneVoiceRecorder()
    }

    /// Without Pro, what is there already can be seen and deleted.
    var canAdd: Bool { pro.entitlements.allows(.comments) }

    // MARK: Drawing

    func draw(to point: Sketch.Point) {
        guard canAdd else { return }
        // On the last picture, it is shown from a little earlier, or the video would end before anyone sees it.
        let shown = editor.shownRange, start = min(playback.seconds, max(shown.upperBound - 1, shown.lowerBound))
        var sketch = drawing ?? Sketch(shape: shape, colour: colour, start: start)
        sketch.add(point)
        drawing = sketch
    }

    /// - Returns: `false` when it was only a tap.
    @discardableResult
    func finishDrawing() -> Bool {
        // Without Pro, every touch is a tap.
        guard let sketch = drawing else { return canAdd }
        drawing = nil
        guard sketch.isDrawable else { return false }
        editor.addSketch(sketch)
        return true
    }

    // MARK: Undo

    /// Only what was done here. Undoing a score that isn't on screen would not be noticed.
    var canUndo: Bool { editor.canUndo && editor.historyPosition > positionAtStart }
    var canRedo: Bool { undoneHere > 0 && editor.canRedo }

    func undo() {
        guard canUndo else { return }
        editor.undo()
        undoneHere += 1
    }

    func redo() {
        guard canRedo else { return }
        editor.redo()
        undoneHere -= 1
    }

    // MARK: Speaking

    /// The video plays without its sound meanwhile, which would otherwise be recorded too.
    func startSpeaking() async {
        guard canAdd, speakingFrom == nil, !isStarting else { return }
        isStarting = true
        playback.pause()
        playback.speed = 1
        // From here on, the video isn't opened again when the last comment has been mixed in, which would stop this one.
        playback.isSilent = true
        let file = URL.temporaryDirectory.appending(path: "\(UUID()).m4a")
        self.file = file
        do {
            try await recorder.start(to: file)
        } catch {
            (isStarting, playback.isSilent) = (false, false)
            problem = error
            return
        }
        // The page was closed or the app left while the phone asked for the microphone.
        guard isStarting else {
            recorder.stop()
            playback.isSilent = false
            try? FileManager.default.removeItem(at: file)
            return
        }
        isStarting = false
        // Too little is left to say anything over.
        let shown = editor.shownRange
        if playback.seconds > shown.upperBound - 1 { playback.seek(to: shown.lowerBound) }
        playback.play()
        speakingFrom = playback.seconds
    }

    /// The page is closed, or the app is left. What has been said is kept.
    func leave() {
        isStarting = false
        stopSpeaking()
    }

    /// Also when the video has ended.
    func stopSpeaking() {
        guard let start = speakingFrom else { return }
        speakingFrom = nil
        playback.pause()
        recorder.stop()
        playback.isSilent = false
        do {
            let length = min(try VoiceFile.seconds(of: file), editor.shownRange.upperBound - start)
            // Only a tap on the button.
            guard length >= VoiceClip.shortest else {
                try? FileManager.default.removeItem(at: file)
                return
            }
            try editor.addVoice(file, start: start, length: length)
            // Ready to be listened to.
            playback.seek(to: start)
        } catch {
            problem = error
        }
    }
}
