import ShotMetricsCore
import SwiftUI

/// The part of the timeline that is drawn: the ruler, the sound, the splits and what a trim leaves out.
@MainActor
struct WaveformDrawing {
    let model: EditorModel
    let viewport: TimelineViewport

    func draw(in context: GraphicsContext, size: CGSize) {
        let width = size.width
        // All of the height, also behind the flags, so that the shots stand out.
        let sound = CGRect(x: 0, y: 2, width: width, height: size.height - 20)
        drawRuler(in: context, size: size)

        if let peaks = model.peaks {
            let start = viewport.seconds(atOffset: 0, width: width), end = viewport.seconds(atOffset: width, width: width)
            let heights = peaks.drawnHeights(from: start, to: end, columns: Int(width), shots: model.shotSeconds)
            context.fill(Waveform.path(heights, in: sound), with: .color(.white.opacity(0.65)))
        }
        drawPossibleBeeps(in: context, sound: sound)
        drawSplits(in: context, sound: sound)

        // What a trim leaves out, and what lies outside the video, is dimmed.
        let shown = model.document.trim ?? 0...max(model.duration, 0)
        let left = min(max(viewport.offset(of: shown.lowerBound, width: width), 0), width)
        let right = min(max(viewport.offset(of: shown.upperBound, width: width), 0), width)
        for part in [CGRect(x: 0, y: 0, width: left, height: size.height),
                     CGRect(x: right, y: 0, width: width - right, height: size.height)] {
            context.fill(Path(part), with: .color(Theme.background.opacity(0.75)))
        }
    }

    private func drawPossibleBeeps(in context: GraphicsContext, sound: CGRect) {
        for beep in model.beepsToShow {
            let start = model.seconds(of: beep.position)
            let left = viewport.offset(of: start, width: sound.width)
            let right = viewport.offset(of: start + beep.durationSeconds, width: sound.width)
            guard right > 0, left < sound.width else { continue }
            let bar = CGRect(x: left, y: sound.midY - sound.height / 4, width: max(right - left, 3), height: sound.height / 2)
            context.fill(Path(roundedRect: bar, cornerRadius: 2), with: .color(Theme.beep.opacity(0.7)))
        }
    }

    /// Counted from the beep when there is one, like every other time.
    private func drawRuler(in context: GraphicsContext, size: CGSize) {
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

    private func drawSplits(in context: GraphicsContext, sound: CGRect) {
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

struct Line: Shape {
    func path(in rect: CGRect) -> Path {
        Path { path in
            path.move(to: CGPoint(x: rect.midX, y: rect.minY))
            path.addLine(to: CGPoint(x: rect.midX, y: rect.maxY))
        }
    }
}

/// Different shapes for the beep, a shot and a sound that may be one.
struct FlagHead: View {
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

enum Waveform {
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
struct Magnifier: View {
    let model: EditorModel
    let position: AudioPosition

    var body: some View {
        VStack(spacing: 2) {
            Canvas { context, size in
                let middle = model.seconds(of: position)
                let heights = model.peaks?.drawnHeights(
                    from: middle - 0.03, to: middle + 0.03, columns: Int(size.width), shots: model.shotSeconds
                ) ?? []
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
