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
            Toggle("Loop around the marker", systemImage: "repeat", isOn: $isLooping)
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .modifier(ToolSize())
                .disabled(model.selection == nil && !isLooping)
            Toggle("Trim", systemImage: "scissors", isOn: $model.isTrimming)
                .toggleStyle(.button)
                .labelStyle(.iconOnly)
                .modifier(ToolSize())
                .onChange(of: model.isTrimming) { _, isTrimming in
                    // A loop would keep the video away from the ends.
                    if isTrimming { isLooping = false }
                }
        }
    }

    private func button(_ title: LocalizedStringKey, _ image: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: image).labelStyle(.iconOnly).modifier(ToolSize())
        }
    }

    private func step(forward: Bool) {
        playback.pause()
        if let marker = model.step(forward: forward, fromSeconds: playback.seconds) { model.select(marker) }
    }

    private static func text(_ speed: Float) -> String {
        "\(speed.formatted())×"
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
            case .beep:
                nudges
            case .shot:
                nudges
                ScoreButtons(model: model)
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

/// One tap per shot. The next shot is selected by itself.
private struct ScoreButtons: View {
    let model: EditorModel

    var body: some View {
        HStack(spacing: 4) {
            ForEach(ShotScore.allCases, id: \.self) { score in
                let isChosen = current == score
                Button { model.score(score) } label: {
                    Text(score.shortName)
                        .font(.subheadline.weight(.bold))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .foregroundStyle(isChosen ? Theme.onAccent : .white)
                        .background(isChosen ? AnyShapeStyle(Theme.accent) : AnyShapeStyle(Theme.surface), in: .rect(cornerRadius: 8))
                }
                .accessibilityLabel(score.fullName)
                .accessibilityAddTraits(isChosen ? .isSelected : [])
                .accessibilityIdentifier("score-\(score.rawValue)")
            }
        }
        .buttonStyle(.plain)
    }

    private var current: ShotScore? {
        guard case .shot(let id) = model.selection else { return nil }
        return model.shot(id)?.score
    }
}

struct ToolSize: ViewModifier {
    func body(content: Content) -> some View {
        content.frame(minWidth: 44, maxWidth: .infinity, minHeight: 44).contentShape(.rect)
    }
}

extension ShotScore {
    /// Letters as on the target and the score sheet.
    var shortName: LocalizedStringKey {
        switch self {
        case .alpha: "A"
        case .charlie: "C"
        case .delta: "D"
        case .miss: "M"
        case .noShoot: "NS"
        case .steel: "Steel"
        case .extra: "Extra"
        }
    }

    var fullName: LocalizedStringKey {
        switch self {
        case .alpha: "A hit"
        case .charlie: "C hit"
        case .delta: "D hit"
        case .miss: "Miss"
        case .noShoot: "No-shoot"
        case .steel: "Steel hit"
        case .extra: "Extra shot, no points"
        }
    }
}
