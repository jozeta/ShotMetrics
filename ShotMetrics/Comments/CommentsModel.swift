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
    private var file = URL.temporaryDirectory

    init(editor: EditorModel, recorder: (any VoiceRecorder)? = nil) {
        self.editor = editor
        self.recorder = recorder ?? Self.standardRecorder
    }

    private static var standardRecorder: any VoiceRecorder {
        #if DEBUG
        // UI tests must neither ask for the microphone nor record the room.
        if ProcessInfo.processInfo.arguments.contains("--in-memory-library") { return FakeVoiceRecorder() }
        #endif
        return PhoneVoiceRecorder()
    }

    // MARK: Drawing

    func draw(to point: Sketch.Point) {
        var sketch = drawing ?? Sketch(shape: shape, colour: colour, start: playback.seconds)
        sketch.add(point)
        drawing = sketch
    }

    /// - Returns: `false` when it was only a tap.
    @discardableResult
    func finishDrawing() -> Bool {
        guard let sketch = drawing else { return true }
        drawing = nil
        guard sketch.isDrawable else { return false }
        editor.addSketch(sketch)
        return true
    }

    // MARK: Speaking

    /// The video plays without its sound meanwhile, which would otherwise be recorded too.
    func startSpeaking() async {
        guard speakingFrom == nil, !isStarting else { return }
        isStarting = true
        defer { isStarting = false }
        playback.pause()
        // What was just said is heard after a pause, not while the next one is spoken.
        playback.speed = 1
        file = .temporaryDirectory.appending(path: "\(UUID()).m4a")
        do {
            try await recorder.start(to: file)
        } catch {
            problem = error
            return
        }
        playback.isSilent = true
        playback.play()
        // At the end of the video, it starts over.
        speakingFrom = playback.seconds
    }

    /// Also when the video has ended or the app is left. What was said until then is kept.
    func stopSpeaking() {
        guard let start = speakingFrom else { return }
        speakingFrom = nil
        playback.pause()
        playback.isSilent = false
        let length = min(recorder.stop(), editor.shownRange.upperBound - start)
        // Only a tap on the button.
        guard length >= VoiceClip.shortest else {
            try? FileManager.default.removeItem(at: file)
            return
        }
        do {
            try editor.addVoice(file, start: start, length: length)
            // Ready to be listened to.
            playback.seek(to: start)
        } catch {
            problem = error
        }
    }
}
