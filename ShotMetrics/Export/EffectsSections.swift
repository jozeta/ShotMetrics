import ShotMetricsCore
import SwiftUI

/// Slow motion and highlights, as a part of the export settings.
struct EffectsSections: View {
    @Bindable var model: ExportModel

    private var effects: Binding<VideoEffects> {
        Binding { model.settings.effects ?? VideoEffects() } set: { model.settings.effects = $0 }
    }

    private var highlights: Binding<Bool> {
        Binding { effects.wrappedValue.isHighlights } set: { isOn in
            if isOn, !model.pro.entitlements.allows(.highlights) {
                model.needed = .feature(.highlights)
            } else {
                effects.wrappedValue.isHighlights = isOn
            }
        }
    }

    var body: some View {
        let chosen = effects.wrappedValue
        Section {
            Picker("Show", selection: highlights) {
                Text("All of the video").tag(false)
                Text("Highlights").tag(true)
            }
            .accessibilityIdentifier("highlights")
            if chosen.isHighlights {
                seconds("Before each shot", effects.secondsBefore, step: 0.5)
                seconds("After each shot", effects.secondsAfter, step: 0.5)
            }
        } footer: {
            if chosen.isHighlights { Text("Shots close to each other are shown together.") }
        }
        .disabled(model.editor.moments.isEmpty)
        Section {
            Picker("Slow motion", selection: effects.slowing) {
                Text("Off").tag(VideoEffects.Slowing.never)
                if !model.editor.moments.isEmpty { Text("Around the shots").tag(VideoEffects.Slowing.aroundShots) }
                Text("A part of the video").tag(VideoEffects.Slowing.part)
            }
            .accessibilityIdentifier("slow-motion")
            switch chosen.slowing {
            case .never: EmptyView()
            case .aroundShots:
                seconds("Before each shot", effects.slowBefore, step: 0.1)
                seconds("After each shot", effects.slowAfter, step: 0.1)
            case .part: PartChoice(model: model, part: effects.part)
            }
            if chosen.slowing != .never { pace }
        } footer: {
            if chosen.slowing != .never { slowFooter }
        }
        if chosen.usesShots { ShotChoice(model: model, leftOut: effects.leftOut) }
    }

    @ViewBuilder private var pace: some View {
        Picker("Speed", selection: effects.speed) {
            ForEach(VideoEffects.speeds, id: \.self) { Text(verbatim: "1/\(Int((1 / $0).rounded()))").tag($0) }
        }
        .accessibilityIdentifier("slow-speed")
        Picker("Sound in slow motion", selection: effects.sound) {
            Text("Slowed down").tag(VideoEffects.Sound.slowed)
            Text("Silent").tag(VideoEffects.Sound.silent)
        }
    }

    @ViewBuilder private var slowFooter: some View {
        if let rate = model.editor.source?.framesPerSecond, rate < 100 {
            Text("The clock in the overlay shows real time. Film with 120 pictures a second for the smoothest slow motion.")
        } else {
            Text("The clock in the overlay shows real time.")
        }
    }

    private func seconds(_ title: LocalizedStringKey, _ value: Binding<Double>, step: Double) -> some View {
        Stepper {
            LabeledContent(title) {
                Text(verbatim: "\(value.wrappedValue.formatted(.number.precision(.fractionLength(1)))) s").monospacedDigit()
            }
        } onIncrement: {
            value.wrappedValue = moved(value.wrappedValue, step)
        } onDecrement: {
            value.wrappedValue = moved(value.wrappedValue, -step)
        }
    }

    /// Whole tenths, so that small steps don't leave a remainder.
    private func moved(_ value: Double, _ step: Double) -> Double {
        min(max(((value + step) * 10).rounded() / 10, VideoEffects.distances.lowerBound), VideoEffects.distances.upperBound)
    }
}

/// From where to where. Used when the slider is let go.
private struct PartChoice: View {
    let model: ExportModel
    @Binding var part: ClosedRange<Double>?
    @State private var moving: ClosedRange<Double>?

    /// Of the video that can be slow, in seconds.
    private static let shortest = 0.1

    var body: some View {
        let shown = model.editor.shownRange, length = shown.upperBound - shown.lowerBound
        let chosen = (model.settings.effects ?? VideoEffects()).slowPart(in: shown, moments: model.editor.moments)
        let now = usable(moving ?? chosen, in: shown)
        if length > Self.shortest * 2 {
            slider("From", now.lowerBound, shown) { min($0, now.upperBound - Self.shortest)...now.upperBound }
            slider("To", now.upperBound, shown) { now.lowerBound...max($0, now.lowerBound + Self.shortest) }
        }
    }

    /// The trim or the other run may have changed since it was chosen.
    private func usable(_ part: ClosedRange<Double>, in shown: ClosedRange<Double>) -> ClosedRange<Double> {
        let start = min(max(part.lowerBound, shown.lowerBound), shown.upperBound - Self.shortest)
        return start...max(min(part.upperBound, shown.upperBound), start + Self.shortest)
    }

    private func slider(
        _ title: LocalizedStringKey, _ seconds: Double, _ shown: ClosedRange<Double>, change: @escaping (Double) -> ClosedRange<Double>
    ) -> some View {
        VStack(alignment: .leading) {
            LabeledContent(title) {
                Text(verbatim: "\((seconds - shown.lowerBound).formatted(.number.precision(.fractionLength(1)))) s").monospacedDigit()
            }
            Slider(value: Binding { seconds } set: { moving = change($0) }, in: shown) { Text(title) } onEditingChanged: { isEditing in
                guard !isEditing, let moving else { return }
                part = moving
                self.moving = nil
            }
        }
    }
}

/// Which shots to show slowly or keep.
private struct ShotChoice: View {
    let model: ExportModel
    @Binding var leftOut: Set<Shot.ID>

    var body: some View {
        let moments = model.editor.moments
        Section {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 52), spacing: 8)], spacing: 8) {
                ForEach(moments) { moment in
                    let isChosen = !leftOut.contains(moment.id), title = model.editor.title(of: moment)
                    Button {
                        if isChosen { leftOut.insert(moment.id) } else { leftOut.remove(moment.id) }
                    } label: {
                        Text(verbatim: title)
                            .monospacedDigit()
                            .fontWeight(.semibold)
                            .strikethrough(!isChosen)
                            .foregroundStyle(isChosen ? Theme.onAccent : Color.secondary)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(isChosen ? Theme.accent : Theme.background, in: .rect(cornerRadius: 8))
                    }
                    .accessibilityLabel("Shot \(title)")
                    .accessibilityAddTraits(isChosen ? .isSelected : [])
                }
            }
            .buttonStyle(.borderless)
        } header: {
            HStack {
                Text("Shots")
                Spacer()
                Button(leftOut.isEmpty ? "None" : "All") { leftOut = leftOut.isEmpty ? Set(moments.map(\.id)) : [] }
            }
        } footer: {
            if moments.allSatisfy({ leftOut.contains($0.id) }) {
                Text("Choose at least one shot. Until then, all of the video is shown at normal speed.")
            }
        }
    }
}
