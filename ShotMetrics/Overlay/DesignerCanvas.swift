import ShotMetricsCore
import SwiftUI

/// The video with its overlay, and what is needed to move things on it. The elements themselves are in the picture;
/// only handles and guides are drawn here.
struct DesignerCanvas: View {
    let model: DesignerModel
    let playback: Playback
    /// Goes back to false by itself, also when the system interrupts the touch, which `onEnded` doesn't tell.
    @GestureState private var isTouching = false
    /// The first event of the touch that is going on.
    @State private var firstTouch: DesignerModel.Touch?
    /// The element turns and grows around where its middle was when the handle was touched.
    @State private var handleCentre: CGPoint?

    var body: some View {
        GeometryReader { space in
            let frame = model.frame
            let scale = max(0.001, min(space.size.width / frame.width, space.size.height / frame.height))
            ZStack(alignment: .topLeading) {
                VideoPicture(playback: playback)
                if model.showsSafeArea { SafeAreaGuide(area: SafeArea(for: model.aspect)) }
                GuideLines(guides: model.guides)
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture { location in
                        playback.pause()
                        model.select(model.element(at: location.scaled(by: 1 / scale), seconds: playback.seconds))
                    }
                    .gesture(moving(scale))
                if let box = model.selectedBox(at: playback.seconds) { selection(box, scale) }
            }
            .frame(width: frame.width * scale, height: frame.height * scale)
            .coordinateSpace(.named("canvas"))
            .position(x: space.size.width / 2, y: space.size.height / 2)
        }
        .onChange(of: isTouching) { _, isTouching in if !isTouching { finish() } }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Video")
        .accessibilityHint("Choose an element in the list to change it.")
        .accessibilityIdentifier("canvas")
    }

    /// Every event is followed at once. A quick movement can be over before the screen is updated.
    private func follow(_ touch: DesignerModel.Touch) {
        playback.pause()
        model.touch(touch)
    }

    /// Can be called twice for the same touch.
    private func finish() {
        firstTouch = nil
        handleCentre = nil
        model.endTouch()
    }

    private func moving(_ scale: Double) -> some Gesture {
        DragGesture(minimumDistance: 4)
            .simultaneously(with: MagnifyGesture(minimumScaleDelta: 0.02))
            .simultaneously(with: RotateGesture(minimumAngleDelta: .degrees(3)))
            .updating($isTouching) { _, isTouching, _ in isTouching = true }
            .onChanged { value in
                let (drag, pinch, turn) = (value.first?.first, value.first?.second, value.second)
                guard let start = drag?.startLocation ?? pinch?.startLocation ?? turn?.startLocation else { return }
                let first = firstTouch ?? DesignerModel.Touch(start: start.scaled(by: 1 / scale), seconds: playback.seconds)
                firstTouch = first
                follow(DesignerModel.Touch(
                    start: first.start,
                    translation: CGSize(width: (drag?.translation.width ?? 0) / scale, height: (drag?.translation.height ?? 0) / scale),
                    magnification: pinch.map { Double($0.magnification) }, rotation: turn?.rotation.degrees, seconds: first.seconds
                ))
            }
            .onEnded { _ in finish() }
    }

    // MARK: The selected element

    private func selection(_ box: OverlayBox, _ scale: Double) -> some View {
        let size = CGSize(width: box.size.width * scale + 8, height: box.size.height * scale + 8)
        // In the corners, but never so close together that a finger covers both.
        let outside = max(22, (92 - size.width) / 2)
        return Rectangle()
            .strokeBorder(Theme.beep, style: StrokeStyle(lineWidth: 2, dash: [6, 4]))
            .allowsHitTesting(false)
            .overlay(alignment: .bottomLeading) {
                handle("arrow.triangle.2.circlepath", box, scale, DesignerModel.Touch.turning).offset(x: -outside, y: 22)
            }
            .overlay(alignment: .bottomTrailing) {
                handle("arrow.up.left.and.arrow.down.right", box, scale, DesignerModel.Touch.resizing).offset(x: outside, y: 22)
            }
            .frame(width: size.width, height: size.height)
            .rotationEffect(.degrees(box.rotation))
            .position(x: box.centre.x * scale, y: box.centre.y * scale)
    }

    private typealias HandleTouch = (_ from: CGPoint, _ end: CGPoint, _ centre: CGPoint, _ seconds: Double) -> DesignerModel.Touch

    private func handle(_ image: String, _ box: OverlayBox, _ scale: Double, _ touch: @escaping HandleTouch) -> some View {
        Image(systemName: image)
            .font(.caption.weight(.bold))
            .foregroundStyle(Theme.background)
            .frame(width: 26, height: 26)
            .background(Theme.beep, in: .circle)
            // Larger to touch than to look at.
            .frame(width: 44, height: 44)
            .contentShape(.circle)
            .gesture(
                DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas"))
                    .updating($isTouching) { _, isTouching, _ in isTouching = true }
                    .onChanged { value in
                        let centre = handleCentre ?? box.centre.scaled(by: scale)
                        handleCentre = centre
                        follow(touch(value.startLocation, value.location, centre, playback.seconds))
                    }
                    .onEnded { _ in finish() }
            )
    }
}

/// Shows what the app that plays the video covers.
private struct SafeAreaGuide: View {
    let area: SafeArea

    var body: some View {
        GeometryReader { space in
            let inside = CGRect(
                x: area.leading * space.size.width, y: area.top * space.size.height,
                width: (1 - area.leading - area.trailing) * space.size.width, height: (1 - area.top - area.bottom) * space.size.height
            )
            Path(inside).stroke(.white.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [3, 4]))
        }
        .allowsHitTesting(false)
    }
}

private struct GuideLines: View {
    let guides: DesignerModel.Guides

    var body: some View {
        GeometryReader { space in
            Path { path in
                if let vertical = guides.vertical {
                    path.move(to: CGPoint(x: vertical * space.size.width, y: 0))
                    path.addLine(to: CGPoint(x: vertical * space.size.width, y: space.size.height))
                }
                if let horizontal = guides.horizontal {
                    path.move(to: CGPoint(x: 0, y: horizontal * space.size.height))
                    path.addLine(to: CGPoint(x: space.size.width, y: horizontal * space.size.height))
                }
            }
            .stroke(Theme.accent, lineWidth: 1.5)
        }
        .allowsHitTesting(false)
    }
}

extension CGPoint {
    fileprivate func scaled(by factor: Double) -> CGPoint { CGPoint(x: x * factor, y: y * factor) }
}
