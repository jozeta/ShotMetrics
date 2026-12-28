import ShotMetricsCore
import SwiftUI

/// Every shot with its time, split and score, and what else is known about the run.
struct ShotList: View {
    @Bindable var model: EditorModel
    @Binding var isShowingDetails: Bool
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @Environment(\.dynamicTypeSize) private var textSize

    var body: some View {
        ScrollViewReader { scroller in
            List {
                Group {
                    // The shots come first, because there is little room under the waveform.
                    if model.document.markers.beep != nil {
                        shots
                    } else {
                        missingBeep
                    }
                    shotsWithoutTime
                    uncertainShots
                    summary
                    settings
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .listSectionSpacing(.compact)
            .accessibilityIdentifier("shot-list")
            .contentMargins(.top, 4, for: .scrollContent)
            .onChange(of: model.selection) { _, marker in
                guard let marker else { return }
                withAnimation(reducesMotion ? nil : .default) { scroller.scrollTo(row(of: marker), anchor: .center) }
            }
        }
    }

    // MARK: Sections

    private var summary: some View {
        Section {
            if let beep = model.document.markers.beep {
                TimeButton(title: Text("Start beep"), detail: clock(beep.position)) { model.select(.beep) }
                    .id(MarkerReference.beep)
                    .listRowBackground(background(of: .beep))
            }
            if !model.otherBeeps.isEmpty {
                Menu("Use another beep") {
                    ForEach(model.otherBeeps, id: \.self) { beep in
                        Button(clock(beep.position)) { model.chooseBeep(at: beep.position) }
                    }
                }
                .frame(minHeight: 44)
            }
            score
        }
    }

    private var missingBeep: some View {
        Section {
            Label("No start beep found", systemImage: "exclamationmark.triangle")
        } footer: {
            Text("Times are counted from the beep. Move the start signal under the white line and tap Set beep here.")
        }
    }

    /// Points and hit factor, marked as unfinished until every shot has a score.
    @ViewBuilder private var score: some View {
        let result = model.scoreSummary
        Button { isShowingDetails = true } label: {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text("Score")
                    Spacer()
                    if result.isComplete {
                        Text("\(result.totalPoints) points")
                        if let factor = result.hitFactor {
                            Text(verbatim: "HF \(factor.formatted(.number.precision(.fractionLength(4))))")
                        }
                    }
                    Image(systemName: "slider.horizontal.3").foregroundStyle(Theme.accent)
                }
                .monospacedDigit()
                if !result.isComplete, model.document.timing?.shots.isEmpty == false {
                    Label("Shots without a score: \(result.unscoredShots)", systemImage: "circle.dashed")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityHint("Opens division, power factor, penalties and official time")
        .accessibilityIdentifier("score-details")
    }

    private var shots: some View {
        Section {
            ForEach(shotRows) { row in
                HStack(spacing: 8) {
                    ForEach(row.shots) { shot in cell(shot) }
                    // Keeps a shot that is alone on the last row as wide as the others.
                    if row.shots.count < shotsPerRow { Color.clear }
                }
                // A list row has one menu, whichever shot is held, so each choice says which shot it is about.
                .contextMenu {
                    ForEach(row.shots) { shot in
                        Button("Delete shot \(shot.number)", systemImage: "trash", role: .destructive) { model.removeShot(shot.id) }
                    }
                }
                .listRowInsets(EdgeInsets(top: 0, leading: 4, bottom: 0, trailing: 4))
                .listRowSeparator(.hidden)
            }
        } header: {
            FittingRow {
                Text("Shots: \(model.document.timing?.shots.count ?? 0)").frame(maxWidth: .infinity, alignment: .leading)
                Text("Scored: \(model.scoredShots) of \(model.document.timing?.shots.count ?? 0)")
                    .frame(maxWidth: textSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
                if let total = model.document.timing?.total {
                    Text("Total: \(total.localizedText)").monospacedDigit()
                        .frame(maxWidth: .infinity, alignment: textSize.isAccessibilitySize ? .leading : .trailing)
                }
            }
            .lineLimit(1)
            .minimumScaleFactor(0.7)
        } footer: {
            Text("Tap a number to score the shot. Hold a shot to delete it.")
        }
    }

    /// Shots side by side, so that a run fits on the screen and each one is still easy to hit.
    private struct ShotsInRow: Identifiable {
        let id: MarkerReference
        let shots: [RunTiming.TimedShot]
    }

    private var shotsPerRow: Int { textSize.isAccessibilitySize ? 1 : 2 }

    private var shotRows: [ShotsInRow] {
        let shots = model.document.timing?.shots ?? []
        return stride(from: 0, to: shots.count, by: shotsPerRow).map {
            ShotsInRow(id: .shot(shots[$0].id), shots: Array(shots[$0..<min($0 + shotsPerRow, shots.count)]))
        }
    }

    /// The row a marker is on. Shots share theirs.
    private func row(of marker: MarkerReference) -> MarkerReference {
        shotRows.first { $0.shots.contains { .shot($0.id) == marker } }?.id ?? marker
    }

    private func cell(_ shot: RunTiming.TimedShot) -> some View {
        let details = model.shot(shot.id)
        return ShotCell(
            shot: shot, isUncertain: details?.marker.isInDoubt ?? false, score: details?.score,
            select: { model.select(.shot(shot.id)) }, startScoring: { model.startScoring(shot.id) }
        )
        .background(background(of: .shot(shot.id)), in: .rect(cornerRadius: 8))
    }

    @ViewBuilder private var shotsWithoutTime: some View {
        let shots = model.shotsWithoutTime
        if !shots.isEmpty {
            Section {
                ForEach(shots) { shot in
                    HStack(spacing: 4) {
                        Button { model.startScoring(shot.id) } label: { ScoreBadge(number: nil, score: shot.score) }
                            .accessibilityLabel("Score this shot")
                            .accessibilityValue(shot.score.map { Text($0.fullName) } ?? Text("No score"))
                            .accessibilityIdentifier("score-shot-untimed")
                        TimeButton(title: Text("Shot"), detail: clock(shot.marker.position)) { model.select(.shot(shot.id)) }
                    }
                    .buttonStyle(.plain)
                        .id(MarkerReference.shot(shot.id))
                        .listRowBackground(background(of: .shot(shot.id)))
                        .swipeActions {
                            Button("Delete", role: .destructive) { model.removeShot(shot.id) }
                        }
                }
            } header: {
                Text("Shots without a time: \(shots.count)")
            } footer: {
                Text("Shown by where they are in the video.")
            }
        }
    }

    @ViewBuilder private var uncertainShots: some View {
        let suggestions = model.document.markers.suggestions
        if !suggestions.isEmpty {
            Section {
                ForEach(suggestions) { sound in
                    HStack {
                        TimeButton(title: Text("Possible shot"), detail: model.sinceBeep(sound.position)) {
                            model.select(.suggestion(sound.id))
                        }
                        Button("Add", systemImage: "plus.circle") { model.acceptSuggestion(sound.id) }
                            .frame(minWidth: 44, minHeight: 44)
                        Button("Ignore", systemImage: "xmark.circle") { model.dismissSuggestion(sound.id) }
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    .id(MarkerReference.suggestion(sound.id))
                    .listRowBackground(background(of: .suggestion(sound.id)))
                }
            } header: {
                Text("Uncertain")
            } footer: {
                Text("These sounds may be shots. They don't count until you add them.")
            }
        }
    }

    private var settings: some View {
        Section("Detection") {
            SettingSlider(title: "Sensitivity", value: $model.settings.sensitivity, whenDone: model.saveSettings)
            SettingSlider(title: "Echo filter", value: $model.settings.echoFilter, whenDone: model.saveSettings)
        }
    }

    // MARK: Helpers

    private func clock(_ position: AudioPosition) -> String {
        model.clock(atSeconds: model.seconds(of: position))
    }

    private func background(of marker: MarkerReference) -> Color {
        model.selection == marker ? Theme.selection : Theme.surface
    }
}

private struct TimeText: View {
    let time: DisplayTime

    init(_ time: DisplayTime) {
        self.time = time
    }

    var body: some View {
        Text(verbatim: time.localizedText).monospacedDigit()
    }
}

private struct TimeButton: View {
    let title: Text
    let detail: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack {
                title
                Spacer()
                Text(verbatim: detail).monospacedDigit().foregroundStyle(.secondary)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
    }
}

/// The number opens the score buttons, the rest shows the shot in the video.
private struct ShotCell: View {
    let shot: RunTiming.TimedShot
    let isUncertain: Bool
    let score: ShotScore?
    let select: () -> Void
    let startScoring: () -> Void

    var body: some View {
        HStack(spacing: 4) {
            Button(action: startScoring) { ScoreBadge(number: shot.number, score: score) }
                .accessibilityLabel("Score shot \(shot.number)")
                .accessibilityValue(score.map { Text($0.fullName) } ?? Text("No score"))
                .accessibilityIdentifier("score-shot-\(shot.number)")
            Button(action: select) {
                HStack(spacing: 4) {
                    TimeText(shot.time).font(.headline)
                    if isUncertain { Image(systemName: "questionmark.circle").foregroundStyle(.secondary) }
                    Spacer(minLength: 0)
                    TimeText(shot.split).foregroundStyle(Theme.accent)
                }
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .padding(.trailing, 8)
                .frame(minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityLabel("Shot \(shot.number), \(shot.time.localizedText) seconds, split \(shot.split.localizedText)")
            .accessibilityValue(isUncertain ? Text("Uncertain") : Text(verbatim: ""))
        }
        // Two buttons in a list row only work apart from each other with a style of their own.
        .buttonStyle(.plain)
    }
}

private struct SettingSlider: View {
    let title: LocalizedStringKey
    @Binding var value: Double
    let whenDone: () -> Void

    var body: some View {
        VStack(alignment: .leading) {
            LabeledContent(title) {
                Text(value, format: .percent.precision(.fractionLength(0))).monospacedDigit()
            }
            Slider(value: $value, in: 0...1, step: 0.05) {
                Text(title)
            } onEditingChanged: { isEditing in
                if !isEditing { whenDone() }
            }
        }
    }
}
