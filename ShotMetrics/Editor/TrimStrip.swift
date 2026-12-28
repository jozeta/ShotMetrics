import ShotMetricsCore
import SwiftUI

/// The whole video from edge to edge, with a handle at each end that decides what is shown.
struct TrimStrip: View {
    let model: EditorModel
    let playback: Playback

    /// Follows the finger. Only stored when it is let go, so that a drag is one step to undo.
    private struct Moving {
        let handle: SessionDocument.TrimHandle
        /// How far beside the handle the finger landed, so that the handle doesn't jump.
        let grip: Double
        /// A tap is never perfectly still, and must not change anything.
        var hasMoved = false
    }

    @State private var moving: Moving?
    /// Goes back to false also when the system cancels the drag.
    @GestureState private var isDragging = false

    private nonisolated static let handleWidth = 22.0

    var body: some View {
        GeometryReader { space in
            let size = space.size
            let scale = Scale(width: size.width, duration: model.duration)
            ZStack(alignment: .topLeading) {
                Canvas { context, size in draw(in: context, size: size, scale: scale) }.accessibilityHidden(true)
                Rectangle().fill(.white)
                    .frame(width: 2, height: size.height)
                    .position(x: scale.offset(of: playback.seconds), y: size.height / 2)
                    .accessibilityHidden(true)
                handle(.start, at: scale.offset(of: range.lowerBound), height: size.height)
                handle(.end, at: scale.offset(of: range.upperBound), height: size.height)
            }
            .contentShape(.rect)
            .gesture(drag(scale: scale))
            .onChange(of: isDragging) { _, isDragging in
                if !isDragging { letGo() }
            }
            .onDisappear { letGo() }
        }
    }

    private var range: ClosedRange<Double> {
        model.draggedTrim ?? model.document.trim ?? 0...max(model.duration, 0)
    }

    /// Leaves room at both sides for the handles.
    private struct Scale {
        let width: Double
        let duration: Double
        private var inner: Double { max(width - 2 * handleWidth, 1) }

        func offset(of seconds: Double) -> Double {
            handleWidth + (duration > 0 ? seconds / duration : 0) * inner
        }

        func seconds(at offset: Double) -> Double {
            (offset - handleWidth) / inner * duration
        }
    }

    // MARK: Handles

    /// Outside the part that is kept, so that it never covers it.
    private func handle(_ handle: SessionDocument.TrimHandle, at offset: Double, height: Double) -> some View {
        let isStart = handle == .start
        let seconds = isStart ? range.lowerBound : range.upperBound
        return UnevenRoundedRectangle(
            topLeadingRadius: isStart ? 8 : 0, bottomLeadingRadius: isStart ? 8 : 0,
            bottomTrailingRadius: isStart ? 0 : 8, topTrailingRadius: isStart ? 0 : 8
        )
        .fill(Theme.accent)
        .overlay {
            Image(systemName: isStart ? "chevron.compact.left" : "chevron.compact.right")
                .font(.title2.weight(.bold))
                .foregroundStyle(Theme.onAccent)
        }
        .frame(width: Self.handleWidth, height: height)
        .position(x: offset + (isStart ? -0.5 : 0.5) * Self.handleWidth, y: height / 2)
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(isStart ? "Start of the video" : "End of the video")
        .accessibilityValue(Text(verbatim: model.clock(atSeconds: seconds)))
        .accessibilityIdentifier(isStart ? "trim-start" : "trim-end")
        .accessibilityAdjustableAction { direction in
            let step = direction == .increment ? 0.1 : -0.1
            model.setTrim(model.document.trimRange(moving: handle, to: seconds + step, duration: model.duration))
        }
    }

    // MARK: Touch

    private func drag(scale: Scale) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in
                playback.pause()
                if moving == nil, value.translation == .zero || !isDragging { grab(at: value.startLocation.x, scale: scale) }
                guard let current = moving else {
                    // Between the handles, the finger moves through the video.
                    playback.seek(to: min(max(scale.seconds(at: value.location.x), 0), model.duration))
                    return
                }
                guard current.hasMoved || abs(value.translation.width) > 6 else { return }
                moving?.hasMoved = true
                let range = model.document.trimRange(
                    moving: current.handle, to: scale.seconds(at: value.location.x - current.grip), duration: model.duration
                )
                model.draggedTrim = range
                // Shows the picture where the video will start or end.
                playback.seek(to: current.handle == .start ? range.lowerBound : range.upperBound)
            }
            .onEnded { _ in
                if let range = model.draggedTrim { model.setTrim(range) }
                letGo()
            }
    }

    private func letGo() {
        moving = nil
        model.draggedTrim = nil
    }

    /// A wide area around each handle, because they are used with cold or gloved hands.
    private func grab(at offset: Double, scale: Scale) {
        let start = scale.offset(of: range.lowerBound), end = scale.offset(of: range.upperBound)
        let toStart = abs(offset - (start - Self.handleWidth / 2)), toEnd = abs(offset - (end + Self.handleWidth / 2))
        guard min(toStart, toEnd) <= 30 else { return }
        moving = toStart <= toEnd
            ? Moving(handle: .start, grip: offset - start)
            : Moving(handle: .end, grip: offset - end)
    }

    // MARK: Drawing

    private func draw(in context: GraphicsContext, size: CGSize, scale: Scale) {
        let sound = CGRect(x: scale.offset(of: 0), y: 0, width: size.width - 2 * Self.handleWidth, height: size.height)
        if let peaks = model.peaks {
            let heights = peaks.drawnHeights(
                from: 0, to: model.duration, columns: max(1, Int(sound.width)), shots: model.shotSeconds
            )
            context.fill(Waveform.path(heights, in: sound), with: .color(.white.opacity(0.65)))
        }
        // The run itself, so that nobody cuts off a shot by mistake.
        let shots = model.document.markers.shots.map { ($0.marker.position, Theme.accent) }
        let beep = model.document.markers.beep.map { [($0.position, Theme.beep)] } ?? []
        for (position, colour) in shots + beep {
            let line = CGRect(x: scale.offset(of: model.seconds(of: position)) - 0.75, y: 0, width: 1.5, height: size.height)
            context.fill(Path(line), with: .color(colour))
        }
        let start = scale.offset(of: range.lowerBound), end = scale.offset(of: range.upperBound)
        for part in [CGRect(x: 0, y: 0, width: start, height: size.height),
                     CGRect(x: end, y: 0, width: size.width - end, height: size.height)] {
            context.fill(Path(part), with: .color(Theme.background.opacity(0.75)))
        }
        // A frame, so that the kept part is clear without its colour.
        for edge in [0, size.height - 3] {
            context.fill(Path(CGRect(x: start, y: edge, width: end - start, height: 3)), with: .color(Theme.accent))
        }
    }
}

/// Asks what to do at the white line, which is where the video has been stopped.
struct TrimButton: View {
    let model: EditorModel
    let playback: Playback
    @State private var isAsking = false

    var body: some View {
        Button {
            // Otherwise "here" would have moved on before the question is answered.
            playback.pause()
            isAsking = true
        } label: {
            Label("Trim", systemImage: "scissors")
                .labelStyle(.iconOnly)
                .modifier(ToolSize())
                .foregroundStyle(model.isTrimming ? Theme.onAccent : Theme.accent)
                .background(model.isTrimming ? Theme.accent : .clear, in: .rect(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("trim")
        .confirmationDialog("Trim the video", isPresented: $isAsking, titleVisibility: .visible) {
            Button("Start the video here") { model.trimStart(atSeconds: playback.seconds) }
            Button("End the video here") { model.trimEnd(atSeconds: playback.seconds) }
            if model.document.runRange(duration: model.duration) != nil {
                Button("Fit to the run") { model.trimToRun() }
            }
            if !model.isTrimming {
                Button("Drag the ends") { model.isTrimming = true }
            }
            if model.document.trim != nil {
                Button("Show the whole video") { model.removeTrim() }
            }
            Button("Cancel", role: .cancel) {}
        }
    }
}

/// Under the strip: how much is kept, and the quick choices.
struct TrimTools: View {
    let model: EditorModel

    var body: some View {
        let range = model.draggedTrim ?? model.document.trim ?? 0...max(model.duration, 0)
        VStack(spacing: 4) {
            Text("""
            \(model.clock(atSeconds: range.lowerBound)) to \(model.clock(atSeconds: range.upperBound)), \
            \(model.clock(atSeconds: range.upperBound - range.lowerBound)) seconds
            """)
            .font(.headline)
            .monospacedDigit()
            HStack {
                button("Fit to the run") { model.trimToRun() }
                    .disabled(model.document.runRange(duration: model.duration) == nil)
                button("Whole video") { model.removeTrim() }.disabled(model.document.trim == nil)
                button("Done") { model.isTrimming = false }.accessibilityIdentifier("trim-done")
            }
        }
    }

    private func button(_ title: LocalizedStringKey, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title).lineLimit(1).minimumScaleFactor(0.7).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
    }
}
