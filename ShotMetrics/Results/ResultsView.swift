import AVKit
import ShotMetricsCore
import SwiftUI

/// The video with the times found in it. A simple list for now; the waveform editor comes in a later phase.
struct ResultsView: View {
    @State var model: ResultsModel
    @State private var player = AVPlayer()

    var body: some View {
        content
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Theme.background)
            .navigationTitle("Times")
            .navigationBarTitleDisplayMode(.inline)
            .task { await model.load() }
            // Also covers a video that was only found after trying again.
            .onChange(of: model.video) { _, video in
                player.replaceCurrentItem(with: video.map(AVPlayerItem.init(url:)))
            }
            .onDisappear { player.pause() }
            .alert(
                "Your change couldn't be saved",
                isPresented: Binding { model.saveError != nil } set: { if !$0 { model.saveError = nil } },
                presenting: model.saveError
            ) { _ in
                Button("OK") {}
            } message: { Text(verbatim: $0.localizedDescription) }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .analysing:
            ProgressView("Finding the beep and the shots…")
        case .failed(let error):
            ContentUnavailableView {
                Label("This recording couldn't be analysed", systemImage: "waveform.slash")
            } description: {
                Text("The video hasn't been changed.")
                Text(verbatim: error.localizedDescription).font(.footnote)
            } actions: {
                Button("Try again") { Task { await model.load() } }
                    .buttonStyle(.borderedProminent)
                    .foregroundStyle(Theme.onAccent)
            }
        case .ready:
            // Side by side when the phone is held sideways, where a video on top would leave no room for the list.
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 0) {
                    VideoPlayer(player: player).frame(minWidth: 300)
                    times.frame(minWidth: 340)
                }
                VStack(spacing: 0) {
                    VideoPlayer(player: player).frame(height: 240)
                    times
                }
            }
        }
    }

    private var times: some View {
        List {
            Group {
                summary
                if model.document.markers.beep != nil {
                    shots
                }
                shotsWithoutTime
                uncertainShots
                settings
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
    }

    // MARK: Sections

    private var summary: some View {
        Section {
            if let beep = model.document.markers.beep {
                TimeButton(title: Text("Start beep"), detail: clock(beep.position)) { show(beep.position) }
            } else {
                Label("No start beep found", systemImage: "exclamationmark.triangle")
            }
            if !model.otherBeeps.isEmpty {
                Menu("Use another beep") {
                    ForEach(model.otherBeeps, id: \.self) { beep in
                        Button(clock(beep.position)) { model.chooseBeep(at: beep.position) }
                    }
                }
                .frame(minHeight: 44)
            }
            if let total = model.document.timing?.total {
                LabeledContent("Total time") { TimeText(total) }
            }
        } footer: {
            if model.document.markers.beep == nil {
                Text("Times are counted from the beep, so none can be shown without it.")
            }
        }
    }

    private var shots: some View {
        Section {
            ForEach(model.document.timing?.shots ?? []) { shot in
                ShotRow(shot: shot, isUncertain: isUncertain(shot.id)) { show(shot.id) }
                    .swipeActions {
                        Button("Delete", role: .destructive) { model.removeShot(shot.id) }
                    }
            }
        } header: {
            Text("Shots: \(model.document.timing?.shots.count ?? 0)")
        } footer: {
            Text("Tap a shot to see it in the video. Swipe left to delete it.")
        }
    }

    @ViewBuilder private var shotsWithoutTime: some View {
        let shots = model.shotsWithoutTime
        if !shots.isEmpty {
            Section {
                ForEach(shots) { shot in
                    TimeButton(title: Text("Shot"), detail: clock(shot.marker.position)) { show(shot.marker.position) }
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
                        TimeButton(title: Text("Possible shot"), detail: sinceBeep(sound.position)) { show(sound.position) }
                        Button("Add", systemImage: "plus.circle") { model.acceptSuggestion(sound.id) }
                            .frame(minWidth: 44, minHeight: 44)
                        Button("Ignore", systemImage: "xmark.circle") { model.dismissSuggestion(sound.id) }
                            .frame(minWidth: 44, minHeight: 44)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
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

    private func isUncertain(_ id: Shot.ID) -> Bool {
        let marker = model.document.markers.shots.first { $0.id == id }?.marker
        // A shot the user has confirmed or placed is no longer in doubt.
        return marker?.origin == .detected && (marker?.confidence ?? 1) < 0.7
    }

    private func show(_ id: Shot.ID) {
        guard let shot = model.document.markers.shots.first(where: { $0.id == id }) else { return }
        show(shot.marker.position)
    }

    private func show(_ position: AudioPosition) {
        player.pause()
        let time = CMTime(seconds: model.seconds(of: position), preferredTimescale: 48_000)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero)
    }

    /// Where in the video something is.
    private func clock(_ position: AudioPosition) -> String {
        DisplayTime(hundredths: Int((model.seconds(of: position) * 100).rounded())).localizedText
    }

    private func sinceBeep(_ position: AudioPosition) -> String {
        guard let beep = model.document.markers.beep else { return clock(position) }
        return DisplayTime(from: beep.position, to: position).localizedText
    }
}

extension DisplayTime {
    var localizedText: String {
        text(decimalSeparator: Locale.current.decimalSeparator ?? ".")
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

private struct ShotRow: View {
    let shot: RunTiming.TimedShot
    let isUncertain: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                Text(verbatim: "\(shot.number)")
                    .foregroundStyle(.secondary)
                    .frame(minWidth: 28, alignment: .leading)
                TimeText(shot.time).font(.title3.weight(.semibold))
                if isUncertain {
                    Image(systemName: "questionmark.circle")
                        .foregroundStyle(.secondary)
                }
                Spacer()
                TimeText(shot.split).foregroundStyle(Theme.accent)
            }
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .foregroundStyle(.primary)
        .accessibilityLabel("Shot \(shot.number), \(shot.time.localizedText) seconds, split \(shot.split.localizedText)")
        .accessibilityValue(isUncertain ? Text("Uncertain") : Text(verbatim: ""))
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
