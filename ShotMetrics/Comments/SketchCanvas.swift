import ShotMetricsCore
import SwiftUI

/// The video, with a finger drawing on it. The line under the finger is only a guide: when it is let go, it is drawn as it will be
/// in the exported video.
struct SketchCanvas: View {
    let model: CommentsModel
    /// Goes back to false by itself, also when the system interrupts the touch, which `onEnded` doesn't tell.
    @GestureState private var isTouching = false

    var body: some View {
        GeometryReader { space in
            let video = model.editor.source?.size ?? CGSize(width: 16, height: 9)
            let scale = min(space.size.width / video.width, space.size.height / video.height)
            let size = CGSize(width: video.width * scale, height: video.height * scale)
            ZStack {
                VideoPicture(playback: model.playback)
                if let sketch = model.drawing, sketch.shape == .text {
                    guide(sketch, in: CGRect(origin: .zero, size: size))
                } else if let sketch = model.drawing {
                    Path(sketch.path(in: CGRect(origin: .zero, size: size))).stroke(
                        Color(red: sketch.colour.red, green: sketch.colour.green, blue: sketch.colour.blue),
                        style: StrokeStyle(lineWidth: Sketch.lineWidth(in: size), lineCap: .round, lineJoin: .round)
                    )
                }
                Color.clear.contentShape(.rect).gesture(drawing(on: size))
            }
            .frame(width: size.width, height: size.height)
            .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .onChange(of: isTouching) { _, isTouching in if !isTouching { model.finishDrawing() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video")
        .accessibilityHint(model.shape == .text ? "A tap writes on the video." : "Draw here with a finger. A tap plays or pauses.")
        // VoiceOver has no place to tap, so it writes in the middle and has an action for each text to change.
        .accessibilityAction {
            if model.shape == .text {
                model.startWriting(at: Sketch.Point(x: 0.5, y: 0.5), changing: nil)
            } else {
                model.playback.toggle()
            }
        }
        .accessibilityActions {
            if model.shape == .text {
                ForEach(model.shownTexts) { text in
                    Button("Change “\(text.text ?? "")”") {
                        model.startWriting(at: text.points.first ?? Sketch.Point(x: 0.5, y: 0.5), changing: text)
                    }
                }
            }
        }
        .accessibilityIdentifier("sketch-canvas")
    }

    private func drawing(on size: CGSize) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                if model.shape == .text {
                    // A tap is never perfectly still.
                    if model.drawing != nil || !isTap(value) { model.dragText(from: value.startLocation, to: value.location, in: size) }
                } else {
                    model.draw(to: Sketch.Point(x: value.location.x / size.width, y: value.location.y / size.height))
                }
            }
            .onEnded { value in
                if model.shape == .text, model.drawing == nil {
                    if isTap(value) { model.tapText(at: value.location, in: size) }
                } else if !model.finishDrawing() {
                    model.playback.toggle()
                }
            }
    }

    private func isTap(_ value: DragGesture.Value) -> Bool {
        abs(value.translation.width) <= 6 && abs(value.translation.height) <= 6
    }

    /// Where a text will be when it is let go.
    private func guide(_ sketch: Sketch, in picture: CGRect) -> some View {
        let box = sketch.textBox(in: picture)
        return Rectangle()
            .strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 2, dash: [5, 4]))
            .background(Theme.accent.opacity(0.2))
            .frame(width: box.width + 12, height: box.height + 6)
            .position(x: box.midX, y: box.midY)
    }
}

extension View {
    /// Asks for the words when the video is tapped with the text tool.
    func writesText(_ model: CommentsModel) -> some View {
        modifier(WritesText(model: model))
    }
}

private struct WritesText: ViewModifier {
    @Bindable var model: CommentsModel

    func body(content: Content) -> some View {
        content.alert(
            model.draft?.changing == nil ? "Write on the video" : "Change the text",
            isPresented: Binding { model.draft != nil } set: { if !$0 { model.draft = nil } }
        ) {
            TextField("Text", text: Binding { model.draft?.text ?? "" } set: { model.draft?.text = $0 })
            Button("Cancel", role: .cancel) { model.draft = nil }
            Button("Save") { model.saveDraft() }
        } message: { Text("Up to \(Sketch.longestText) characters.") }
    }
}
