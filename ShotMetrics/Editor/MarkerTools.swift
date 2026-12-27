import ShotMetricsCore
import SwiftUI

/// Play, step, loop and speed.
struct PlaybackControls: View {
    @Bindable var model: EditorModel
    @Bindable var playback: Playback
    @Binding var isLooping: Bool

    var body: some View {
        HStack(spacing: 0) {
            Menu {
                Picker("Speed", selection: $playback.speed) {
                    ForEach(Playback.speeds, id: \.self) { Text(verbatim: Self.text($0)).tag($0) }
                }
            } label: {
                Text(verbatim: Self.text(playback.speed)).monospacedDigit().modifier(ToolSize())
            }
            .accessibilityLabel("Speed")
            .accessibilityValue(Text(verbatim: Self.text(playback.speed)))
            button("Previous marker", "backward.end.fill") { step(forward: false) }
            button(playback.isPlaying ? "Pause" : "Play", playback.isPlaying ? "pause.fill" : "play.fill") { playback.toggle() }
                .font(.title2)
            button("Next marker", "forward.end.fill") { step(forward: true) }
            toggle("Loop around the marker", "repeat", isOn: $isLooping)
                .disabled(model.selection == nil && !isLooping)
            toggle("Trim", "scissors", isOn: $model.isTrimming)
                .onChange(of: model.isTrimming) { _, isTrimming in
                    // A loop would keep the video away from the ends.
                    if isTrimming {
                        isLooping = false
                        playback.clip = nil
                    }
                }
        }
    }

    private func button(_ title: LocalizedStringKey, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: image).labelStyle(.iconOnly).modifier(ToolSize())
        }
    }

    /// Looks like the buttons beside it, and is filled while it is on.
    private func toggle(_ title: LocalizedStringKey, _ image: String, isOn: Binding<Bool>) -> some View {
        Toggle(isOn: isOn) {
            Label(title, systemImage: image)
                .labelStyle(.iconOnly)
                .modifier(ToolSize())
                .foregroundStyle(isOn.wrappedValue ? Theme.onAccent : Theme.accent)
                .background(isOn.wrappedValue ? Theme.accent : .clear, in: .rect(cornerRadius: 8))
        }
        .toggleStyle(PlainToggle())
    }

    private func step(forward: Bool) {
        playback.pause()
        let playedAround = playback.clip != nil || playback.loop != nil
        if let marker = model.step(forward: forward, fromSeconds: playback.seconds, playedAround: playedAround) { model.select(marker) }
    }

    private static func text(_ speed: Float) -> String {
        "\(speed.formatted())×"
    }
}

/// The whole label can be tapped. The system's button style only takes the part that it fills.
private struct PlainToggle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        Button { configuration.isOn.toggle() } label: { configuration.label }
            .buttonStyle(.plain)
            .accessibilityAddTraits(configuration.isOn ? .isSelected : [])
    }
}

/// What can be done with the selected marker, or at the playhead when none is selected.
struct MarkerTools: View {
    let model: EditorModel
    let playback: Playback

    var body: some View {
        VStack(spacing: 4) {
            switch model.selection {
            case _ where model.isTrimming:
                TrimTools(model: model)
            case nil:
                HStack {
                    wide("Add shot here", "plus") { model.addShot(atSeconds: playback.seconds) }
                    if model.document.markers.beep == nil {
                        wide("Set beep here", "bell") { model.setBeep(atSeconds: playback.seconds) }
                    }
                }
            case .beep, .shot:
                nudges
            case .suggestion(let id):
                HStack {
                    wide("Count as a shot", "plus.circle") { model.acceptSuggestion(id) }
                    wide("Ignore", "xmark.circle") { model.dismissSuggestion(id) }
                }
            }
        }
        .padding(.horizontal, 8)
        // The buttons sit in fixed rows. Everything here is also in the list, which grows with the text size.
        .dynamicTypeSize(...DynamicTypeSize.xxLarge)
    }

    private func wide(_ title: LocalizedStringKey, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: image).frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
    }

    private var nudges: some View {
        HStack(spacing: 4) {
            nudge(-10)
            nudge(-1)
            Text(verbatim: model.selection.flatMap(model.document.markers.position(of:)).map(time) ?? "")
                .font(.title3.weight(.semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity)
                .accessibilityIdentifier("selected-time")
            nudge(1)
            nudge(10)
            if case .shot = model.selection {
                Button("Delete", systemImage: "trash", role: .destructive) { model.removeSelected() }
                    .labelStyle(.iconOnly)
                    .modifier(ToolSize())
                    .accessibilityIdentifier("delete-marker")
            }
        }
    }

    /// The beep is where time starts, so it is shown by its place in the video.
    private func time(_ position: AudioPosition) -> String {
        model.selection == .beep ? model.clock(atSeconds: model.seconds(of: position)) : model.sinceBeep(position)
    }

    private func nudge(_ milliseconds: Int) -> some View {
        Button {
            model.nudge(byMilliseconds: milliseconds)
        } label: {
            Text(verbatim: milliseconds > 0 ? "+\(milliseconds)" : "−\(-milliseconds)").monospacedDigit().modifier(ToolSize())
        }
        .buttonRepeatBehavior(.enabled)
        .accessibilityLabel(
            milliseconds > 0 ? "\(milliseconds) milliseconds later" : "\(-milliseconds) milliseconds earlier"
        )
    }
}

struct ToolSize: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(minWidth: 44, maxWidth: .infinity, minHeight: 44).contentShape(.rect)
    }
}
