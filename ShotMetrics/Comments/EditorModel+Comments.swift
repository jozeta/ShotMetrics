import Foundation
import ShotMetricsCore

/// Something said or drawn, in the list of comments.
enum VideoComment: Identifiable, Equatable {
    case sketch(Sketch)
    case voice(VoiceClip)

    var id: UUID {
        switch self {
        case .sketch(let sketch): sketch.id
        case .voice(let clip): clip.id
        }
    }

    var start: Double {
        switch self {
        case .sketch(let sketch): sketch.start
        case .voice(let clip): clip.start
        }
    }
}

extension EditorModel {
    var spoken: [SpokenComment] {
        (document.voice ?? []).map { SpokenComment(clip: $0, file: store.folders.voice($0.id, of: session.id)) }
    }

    /// In the order they come in the video.
    var comments: [VideoComment] {
        ((document.sketches ?? []).map(VideoComment.sketch) + (document.voice ?? []).map(VideoComment.voice)).sorted { $0.start < $1.start }
    }

    func addSketch(_ sketch: Sketch) {
        guard sketch.isDrawable else { return }
        edit { document.sketches = (document.sketches ?? []) + [sketch] }
    }

    /// For a text that is written again or moved.
    func replaceSketch(_ sketch: Sketch) {
        guard sketch.isDrawable, let index = document.sketches?.firstIndex(where: { $0.id == sketch.id }) else { return }
        edit { document.sketches?[index] = sketch }
    }

    func showSketch(_ id: UUID, for seconds: Double) {
        edit {
            guard let index = document.sketches?.firstIndex(where: { $0.id == id }) else { return }
            document.sketches?[index].length = seconds
        }
    }

    /// Takes over the file.
    func addVoice(_ file: URL, start: Double, length: Double) throws {
        let clip = VoiceClip(id: UUID(), start: start, length: length)
        try store.folders.addVoice(file, clip: clip.id, to: session.id)
        edit { document.voice = VoiceClip.adding(clip, to: document.voice ?? []) }
    }

    /// The file of a spoken one stays until the next launch, because undo can bring it back.
    func removeComment(_ id: UUID) {
        edit {
            document.sketches?.removeAll { $0.id == id }
            document.voice?.removeAll { $0.id == id }
        }
    }
}
