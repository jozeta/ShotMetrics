import ShotMetricsCore
import SwiftUI

/// The sound of the run with its markers. The playhead stays in the middle and the sound moves under it.
///
/// Drag the sound to move through the video, a flag to move its marker, and pinch to zoom.
struct WaveformTimeline: View {
    let model: EditorModel
    let playback: Playback
    /// Held sideways, the navigation bar is right above.
    let magnifierIsBelow: Bool
    @Binding var visibleSeconds: Double

    private enum Touch {
        case scrub(from: Double)
        case marker(MarkerReference, from: AudioPosition)
        /// Was part of a pinch. A finger that stays behind must not move anything.
        case ignored
    }

    /// A marker that is being dragged. It is only moved for real when it is let go.
    private struct Moving {
        let marker: MarkerReference
        var position: AudioPosition
    }

    @State private var touch: Touch?
    @State private var moving: Moving?
    @State private var zoomAtStart: Double?
    /// These go back to false also when the system cancels a gesture, which `onEnded` doesn't hear about.
    @GestureState private var isDragging = false
    @GestureState private var isPinching = false

    static let flagHeight = 44.0

    var body: some View {
        content
            // The timeline is taken away, also in the middle of a drag or a pinch.
            .onChange(of: model.isTrimming) {
                endTouch()
                zoomAtStart = nil
            }
    }

    @ViewBuilder private var content: some View {
        if model.isTrimming {
            TrimStrip(model: model, playback: playback).background(Theme.surface)
        } else {
            timeline.overlay(alignment: .bottom) {
                if model.isScoring { ScoreStrip(model: model) }
            }
        }
    }

    private var timeline: some View {
        GeometryReader { space in
            let width = space.size.width
            let viewport = TimelineViewport(
                duration: model.duration, center: playback.seconds, visibleSeconds: visibleSeconds
            )
            ZStack(alignment: .topLeading) {
                Canvas { context, size in WaveformDrawing(model: model, viewport: viewport).draw(in: context, size: size) }
                    .accessibilityHidden(true)
                ForEach(flags(in: viewport, width: width)) { flag in
                    flagView(flag, height: space.size.height)
                        .position(x: flag.offset, y: space.size.height / 2)
                }
                playhead.position(x: width / 2, y: space.size.height / 2)
                if let moving {
                    Magnifier(model: model, position: moving.position)
                        .position(x: width / 2, y: magnifierIsBelow ? space.size.height + 52 : -52)
                }
            }
            .contentShape(.rect)
            .gesture(drag(viewport: viewport, width: width))
            .simultaneousGesture(pinch)
            .onChange(of: isDragging) { _, isDragging in
                if !isDragging { endTouch() }
            }
            .onChange(of: isPinching) { _, isPinching in
                if !isPinching { zoomAtStart = nil }
            }
        }
        .background(Theme.surface)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("timeline")
    }

    private var playhead: some View {
        Rectangle()
            .fill(.white)
            .frame(width: 2)
            .allowsHitTesting(false)
            .accessibilityElement()
            .accessibilityLabel("Playhead")
            .accessibilityValue(Text(verbatim: model.clock(atSeconds: playback.seconds)))
            .accessibilityAdjustableAction { direction in
                model.leaveMarker()
                playback.seek(to: playback.seconds + (direction == .increment ? 0.1 : -0.1))
            }
    }

    // MARK: Touch

    private func drag(viewport: TimelineViewport, width: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .updating($isDragging) { _, state, _ in state = true }
            .onChanged { value in dragged(value, viewport: viewport, width: width) }
            .onEnded { value in
                defer { endTouch() }
                let isTap = abs(value.translation.width) <= 6 && abs(value.translation.height) <= 6
                switch touch {
                case .marker(let marker, _):
                    model.select(marker)
                    if let moving { model.move(moving.marker, to: moving.position) }
                case .scrub where isTap:
                    model.select(nil)
                    playback.seek(to: min(max(viewport.seconds(atOffset: value.location.x, width: width), 0), model.duration))
                default: break
                }
            }
    }

    private func dragged(_ value: DragGesture.Value, viewport: TimelineViewport, width: Double) {
        // Two fingers zoom, and must not move anything at the same time.
        guard zoomAtStart == nil else {
            touch = .ignored
            moving = nil
            return
        }
        let secondsMoved = value.translation.width * viewport.secondsPerPoint(width: width)
        switch touch {
        case nil:
            playback.pause()
            touch = start(at: value.startLocation, viewport: viewport, width: width)
        case .ignored:
            break
        case .scrub(let start):
            // A tap is never perfectly still.
            if abs(value.translation.width) > 6 { model.leaveMarker() }
            playback.seek(to: min(max(start - secondsMoved, 0), model.duration))
        case .marker(let marker, let start):
            guard moving != nil || abs(value.translation.width) > 6 else { return }
            guard let place = model.position(atSeconds: model.seconds(of: start) + secondsMoved) else { return }
            let reach = min(10 * viewport.secondsPerPoint(width: width), 0.05)
            moving = Moving(marker: marker, position: model.target(for: marker, near: place, within: reach))
        }
    }

    private func start(at point: CGPoint, viewport: TimelineViewport, width: Double) -> Touch {
        if point.y <= Self.flagHeight,
           let place = model.position(atSeconds: viewport.seconds(atOffset: point.x, width: width)),
           let marker = model.document.markers.nearestMarker(
               to: place, within: 22 * viewport.secondsPerPoint(width: width), preferring: model.selection
           ),
           let position = model.document.markers.position(of: marker) {
            return .marker(marker, from: position)
        }
        return .scrub(from: playback.seconds)
    }

    private func endTouch() {
        touch = nil
        moving = nil
    }

    private var pinch: some Gesture {
        MagnifyGesture()
            .updating($isPinching) { _, state, _ in state = true }
            .onChanged { value in
                let start = zoomAtStart ?? visibleSeconds
                zoomAtStart = start
                visibleSeconds = zoomed(start, by: value.magnification)
            }
            .onEnded { _ in zoomAtStart = nil }
    }

    private func zoomed(_ seconds: Double, by factor: Double) -> Double {
        var viewport = TimelineViewport(duration: model.duration, center: 0, visibleSeconds: seconds)
        viewport.zoom(by: factor)
        return viewport.visibleSeconds
    }

    // MARK: Flags

    private struct Flag: Identifiable {
        let marker: MarkerReference
        let position: AudioPosition
        let offset: Double
        let number: Int?
        let isUncertain: Bool
        var id: MarkerReference { marker }
    }

    private func flags(in viewport: TimelineViewport, width: Double) -> [Flag] {
        let track = model.document.markers
        let numbers = Dictionary(uniqueKeysWithValues: (model.document.timing?.shots ?? []).map { ($0.id, $0.number) })
        func flag(_ marker: MarkerReference, _ position: AudioPosition, number: Int? = nil, isUncertain: Bool = false) -> Flag? {
            let position = moving?.marker == marker ? moving?.position ?? position : position
            let offset = viewport.offset(of: model.seconds(of: position), width: width)
            guard (-22...width + 22).contains(offset) else { return nil }
            return Flag(marker: marker, position: position, offset: offset, number: number, isUncertain: isUncertain)
        }
        return track.suggestions.compactMap { flag(.suggestion($0.id), $0.position, isUncertain: true) }
            + track.shots.compactMap {
                flag(.shot($0.id), $0.marker.position, number: numbers[$0.id], isUncertain: $0.marker.isInDoubt)
            }
            + [track.beep.flatMap { flag(.beep, $0.position) }].compactMap(\.self)
    }

    private func flagView(_ flag: Flag, height: Double) -> some View {
        let isSelected = model.selection == flag.marker
        let colour = flag.marker == .beep ? Theme.beep : Theme.accent
        return VStack(spacing: 0) {
            FlagHead(marker: flag.marker, number: flag.number, isUncertain: flag.isUncertain, isSelected: isSelected)
                .frame(height: Self.flagHeight)
            // A dashed line for what doesn't count, so that the difference isn't only in the colour.
            Line().stroke(colour, style: StrokeStyle(
                lineWidth: isSelected ? 3 : 1.5, dash: flag.marker.isSuggestion ? [4, 4] : []
            ))
        }
        .frame(width: 44, height: height)
        .zIndex(isSelected ? 1 : 0)
        // The timeline handles touch, so that close markers don't cover each other.
        .allowsHitTesting(false)
        .accessibilityElement()
        .accessibilityLabel(name(of: flag))
        .accessibilityValue(Text(verbatim: model.sinceBeep(flag.position)))
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityAction { model.select(flag.marker) }
        .accessibilityAdjustableAction { direction in
            model.select(flag.marker)
            model.nudge(byMilliseconds: direction == .increment ? 10 : -10)
        }
        .accessibilityActions {
            if case .suggestion(let id) = flag.marker {
                Button("Add") { model.acceptSuggestion(id) }
                Button("Ignore") { model.dismissSuggestion(id) }
            } else if case .shot(let id) = flag.marker {
                Button("Delete") { model.removeShot(id) }
            }
        }
    }

    private func name(of flag: Flag) -> Text {
        switch flag.marker {
        case .beep: Text("Start beep marker")
        case .suggestion: Text("Possible shot marker")
        case .shot: flag.number.map { Text("Shot \($0) marker") } ?? Text("Shot without a time marker")
        }
    }
}

extension MarkerReference {
    var isSuggestion: Bool {
        if case .suggestion = self { true } else { false }
    }
}

extension Marker {
    /// A shot the user has confirmed or placed is no longer in doubt.
    var isInDoubt: Bool {
        origin == .detected && (confidence ?? 1) < 0.7
    }
}

extension EditorModel {
    /// Where in the video something is.
    func clock(atSeconds seconds: Double) -> String {
        guard let hundredths = Int(exactly: (seconds * 100).rounded()) else { return "" }
        return DisplayTime(hundredths: hundredths).localizedText
    }

    func sinceBeep(_ position: AudioPosition) -> String {
        guard let beep = document.markers.beep else { return clock(atSeconds: seconds(of: position)) }
        return DisplayTime(from: beep.position, to: position).localizedText
    }
}
