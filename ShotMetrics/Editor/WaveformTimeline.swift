import ShotMetricsCore
import SwiftUI

/// The sound of the run with its markers. The playhead stays in the middle and the sound moves under it.
///
/// Drag the sound to move through the video, a flag to move its marker, and pinch to zoom.
struct WaveformTimeline: View {
    let model: EditorModel
    let playback: Playback
    @Binding var visibleSeconds: Double

    private enum Touch {
        case scrub(from: Double)
        case marker(MarkerReference, from: AudioPosition)
    }

    /// A marker that is being dragged. It is only moved for real when it is let go.
    private struct Moving {
        let marker: MarkerReference
        var position: AudioPosition
    }

    @State private var touch: Touch?
    @State private var moving: Moving?
    @State private var zoomAtStart: Double?

    static let flagHeight = 44.0

    var body: some View {
        GeometryReader { space in
            let width = space.size.width
            let viewport = TimelineViewport(
                duration: model.duration, center: playback.seconds, visibleSeconds: visibleSeconds
            )
            ZStack(alignment: .topLeading) {
                Canvas { context, size in draw(in: context, size: size, viewport: viewport) }
                    .accessibilityHidden(true)
                ForEach(flags(in: viewport, width: width)) { flag in
                    flagView(flag, height: space.size.height)
                        .position(x: flag.offset, y: space.size.height / 2)
                }
                playhead.position(x: width / 2, y: space.size.height / 2)
                if let moving {
                    Magnifier(model: model, position: moving.position)
                        .position(x: width / 2, y: -52)
                }
            }
            .contentShape(.rect)
            .gesture(drag(viewport: viewport, width: width))
            .simultaneousGesture(pinch)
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
                playback.seek(to: playback.seconds + (direction == .increment ? 0.1 : -0.1))
            }
    }

    // MARK: Touch

    private func drag(viewport: TimelineViewport, width: Double) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                // Two fingers zoom, and must not move anything at the same time.
                guard zoomAtStart == nil else { return cancelTouch() }
                let secondsMoved = value.translation.width * viewport.secondsPerPoint(width: width)
                switch touch {
                case nil:
                    playback.pause()
                    touch = start(at: value.startLocation, viewport: viewport, width: width)
                case .scrub(let start):
                    playback.seek(to: min(max(start - secondsMoved, 0), model.duration))
                case .marker(let marker, let start):
                    // A tap is never perfectly still.
                    guard moving != nil || abs(value.translation.width) > 6 else { return }
                    guard let place = model.position(atSeconds: model.seconds(of: start) + secondsMoved) else { return }
                    let reach = min(10 * viewport.secondsPerPoint(width: width), 0.05)
                    moving = Moving(marker: marker, position: model.target(for: marker, near: place, within: reach))
                }
            }
            .onEnded { value in
                defer { cancelTouch() }
                let isTap = abs(value.translation.width) <= 6 && abs(value.translation.height) <= 6
                switch touch {
                case .marker(let marker, _):
                    model.selection = marker
                    if let moving { model.move(moving.marker, to: moving.position) }
                case .scrub where isTap:
                    model.selection = nil
                    playback.seek(to: min(max(viewport.seconds(atOffset: value.location.x, width: width), 0), model.duration))
                default: break
                }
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

    private func cancelTouch() {
        touch = nil
        moving = nil
    }

    private var pinch: some Gesture {
        MagnifyGesture()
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
        .accessibilityAction { model.selection = flag.marker }
        .accessibilityAdjustableAction { direction in
            model.selection = flag.marker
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

    // MARK: Drawing

    private func draw(in context: GraphicsContext, size: CGSize, viewport: TimelineViewport) {
        let width = size.width
        let sound = CGRect(x: 0, y: Self.flagHeight, width: width, height: size.height - Self.flagHeight - 18)
        drawRuler(in: context, size: size, viewport: viewport)

        if let peaks = model.peaks {
            let start = viewport.seconds(atOffset: 0, width: width), end = viewport.seconds(atOffset: width, width: width)
            context.fill(
                Waveform.path(peaks.heights(from: start, to: end, columns: Int(width)), in: sound),
                with: .color(.white.opacity(0.55))
            )
        }
        drawSplits(in: context, sound: sound, viewport: viewport)

        // What a trim leaves out, and what lies outside the video, is dimmed.
        let shown = model.document.trim ?? 0...max(model.duration, 0)
        let left = min(max(viewport.offset(of: shown.lowerBound, width: width), 0), width)
        let right = min(max(viewport.offset(of: shown.upperBound, width: width), 0), width)
        for part in [CGRect(x: 0, y: 0, width: left, height: size.height),
                     CGRect(x: right, y: 0, width: width - right, height: size.height)] {
            context.fill(Path(part), with: .color(Theme.background.opacity(0.75)))
        }
    }

    /// Counted from the beep when there is one, like every other time.
    private func drawRuler(in context: GraphicsContext, size: CGSize, viewport: TimelineViewport) {
        let zero = model.document.markers.beep.map { model.seconds(of: $0.position) } ?? 0
        let step = viewport.rulerStep(width: size.width)
        let first = ((viewport.seconds(atOffset: 0, width: size.width) - zero) / step).rounded(.up)
        for index in 0..<Int(size.width / 30) {
            let time = (first + Double(index)) * step
            let offset = viewport.offset(of: zero + time, width: size.width)
            guard offset <= size.width else { break }
            guard (0...model.duration).contains(zero + time) else { continue }
            context.fill(
                Path(CGRect(x: offset, y: size.height - 18, width: 1, height: 5)), with: .color(.white.opacity(0.4))
            )
            // Times are shown in whole hundredths, so the ticks between them have no label.
            let hundredths = time * 100
            guard abs(hundredths - hundredths.rounded()) < 0.001 else { continue }
            let label = DisplayTime(hundredths: Int(hundredths.rounded())).localizedText
            context.draw(
                Text(verbatim: label).font(.system(size: 10)).monospacedDigit().foregroundStyle(.white.opacity(0.7)),
                at: CGPoint(x: offset, y: size.height - 7)
            )
        }
    }

    private func drawSplits(in context: GraphicsContext, sound: CGRect, viewport: TimelineViewport) {
        var previous = model.document.markers.beep.map { model.seconds(of: $0.position) } ?? 0
        for timed in model.document.timing?.shots ?? [] {
            guard let shot = model.shot(timed.id) else { continue }
            let seconds = model.seconds(of: shot.marker.position)
            let left = viewport.offset(of: previous, width: sound.width)
            let right = viewport.offset(of: seconds, width: sound.width)
            previous = seconds
            // Only where the text fits between the two markers.
            guard right - left > 38, right > 0, left < sound.width else { continue }
            let text = context.resolve(
                Text(verbatim: timed.split.localizedText).font(.system(size: 12, weight: .semibold)).monospacedDigit()
                    .foregroundStyle(Theme.accent)
            )
            let size = text.measure(in: sound.size)
            let middle = CGPoint(x: (left + right) / 2, y: sound.maxY - size.height / 2)
            let box = CGRect(
                x: middle.x - size.width / 2 - 3, y: middle.y - size.height / 2, width: size.width + 6, height: size.height
            )
            context.fill(Path(roundedRect: box, cornerRadius: 4), with: .color(Theme.background.opacity(0.8)))
            context.draw(text, at: middle)
        }
    }
}

// MARK: - Parts

private struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

/// Different shapes for the beep, a shot and a sound that may be one.
private struct FlagHead: View {
    let marker: MarkerReference
    let number: Int?
    let isUncertain: Bool
    let isSelected: Bool

    var body: some View {
        ZStack {
            switch marker {
            case .beep:
                RoundedRectangle(cornerRadius: 4).fill(Theme.beep).rotationEffect(.degrees(45)).padding(4)
                Image(systemName: "bell.fill").font(.system(size: 11))
            case .shot where isUncertain:
                Circle().fill(Theme.background)
                Circle().strokeBorder(Theme.accent, lineWidth: 2)
                label.foregroundStyle(Theme.accent)
            case .shot:
                Circle().fill(Theme.accent)
                label
            case .suggestion:
                Circle().fill(Theme.background)
                Circle().strokeBorder(Theme.accent, style: StrokeStyle(lineWidth: 1.5, dash: [3, 3]))
                Text(verbatim: "?").foregroundStyle(Theme.accent)
            }
        }
        .font(.system(size: 13, weight: .bold))
        .foregroundStyle(Theme.onAccent)
        .frame(width: 26, height: 26)
        .overlay {
            if isSelected { Circle().stroke(.white, lineWidth: 3).padding(-5) }
        }
    }

    private var label: some View {
        Text(verbatim: number.map(String.init) ?? "–").monospacedDigit().minimumScaleFactor(0.6)
    }
}

private enum Waveform {
    /// The same height above and below the middle.
    static func path(_ heights: [Float], in rect: CGRect) -> Path {
        let column = rect.width / Double(max(heights.count, 1))
        return Path { path in
            for (index, height) in heights.enumerated() where height > 0 {
                let half = max(0.5, Double(height) * rect.height / 2)
                path.addRect(CGRect(x: rect.minX + Double(index) * column, y: rect.midY - half, width: column, height: half * 2))
            }
        }
    }
}

/// Shows 60 ms around a marker while it is dragged, because the finger covers the place and the zoom may be far out.
private struct Magnifier: View {
    let model: EditorModel
    let position: AudioPosition

    var body: some View {
        VStack(spacing: 2) {
            Canvas { context, size in
                let middle = model.seconds(of: position)
                let heights = model.peaks?.heights(from: middle - 0.03, to: middle + 0.03, columns: Int(size.width)) ?? []
                context.fill(Waveform.path(heights, in: CGRect(origin: .zero, size: size)), with: .color(.white.opacity(0.7)))
                context.fill(
                    Path(CGRect(x: size.width / 2 - 1, y: 0, width: 2, height: size.height)), with: .color(Theme.accent)
                )
            }
            Text(verbatim: model.sinceBeep(position)).font(.headline).monospacedDigit()
        }
        .padding(6)
        .frame(width: 200, height: 96)
        .background(Theme.surface, in: .rect(cornerRadius: 12))
        .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(.white.opacity(0.5)) }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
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
