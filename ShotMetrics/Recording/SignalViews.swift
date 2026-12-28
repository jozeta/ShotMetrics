import ShotMetricsCore
import SwiftUI

/// The settings for the app's own start and par signals.
struct SignalSettings: View {
    @Bindable var model: SignalModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            SignalForm(model: model).toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}

struct SignalForm: View {
    @Bindable var model: SignalModel
    @AppStorage(PhoneButtons.key) private var filmsWithButtons = true

    var body: some View {
        Form {
            Group {
                Section {
                    Toggle("The app gives the start signal", isOn: $model.settings.isOn).accessibilityIdentifier("start-signal")
                    if model.settings.isOn {
                        Picker("Delay", selection: $model.settings.delay) {
                            ForEach(StartSignal.Delay.allCases, id: \.self) { $0.title.tag($0) }
                        }
                        if model.settings.delay == .custom { ownDelay }
                    }
                } footer: {
                    Text("""
                    The phone beeps after a random delay when you have started filming, and the times are counted from there. With the \
                    same shortest and longest delay it isn't random.
                    """)
                }
                if model.settings.isOn {
                    par
                    automaticStop
                }
                Section {
                    Label {
                        Text("The signal is only as loud as the phone. People with hearing protection may not hear it.")
                    } icon: { Image(systemName: "ear.trianglebadge.exclamationmark") }
                    if filmsWithButtons {
                        Label {
                            Text("Set the volume with the buttons on this page. In the camera they start and stop filming.")
                        } icon: { Image(systemName: "speaker.wave.2") }
                    }
                    Label {
                        Text("It is a training aid. It doesn't replace range commands.")
                    } icon: { Image(systemName: "info.circle") }
                }
                .font(.footnote)
            }
            .card()
        }
        .compactList()
        .background(Theme.background)
        .navigationTitle("Timer")
        .navigationBarTitleDisplayMode(.inline)
    }

    @ViewBuilder private var ownDelay: some View {
        Stepper(value: $model.settings.shortestDelay, in: StartSignal.delays, step: 0.5) {
            LabeledContent("Shortest") { Text("\(model.settings.shortestDelay.formatted()) s").monospacedDigit() }
        }
        .accessibilityIdentifier("shortest-delay")
        Stepper(value: $model.settings.longestDelay, in: StartSignal.delays, step: 0.5) {
            LabeledContent("Longest") { Text("\(model.settings.longestDelay.formatted()) s").monospacedDigit() }
        }
        .accessibilityIdentifier("longest-delay")
    }

    private var automaticStop: some View {
        Section {
            Picker("Stop filming", selection: $model.settings.stopSeconds) {
                Text("By hand").tag(Int?.none)
                ForEach([5, 10, 15, 20, 30], id: \.self) { Text("\($0) s after the last shot").tag(Int?.some($0)) }
            }
            .accessibilityIdentifier("stop-filming")
        } footer: {
            Text("For filming on your own. Choose more than the longest time between two shots, such as a reload.")
        }
    }

    private var par: some View {
        Section {
            Toggle("Par time", isOn: Binding { model.settings.parTenths != nil } set: { isOn in
                model.settings.parTenths = isOn ? 50 : nil
            })
            .accessibilityIdentifier("par-time")
            if let tenths = model.settings.parTenths {
                HStack(spacing: 0) {
                    Picker("Seconds", selection: part(tenths / 10) { $0 * 10 + tenths % 10 }) {
                        ForEach(1...60, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                    }
                    Text(verbatim: Locale.current.decimalSeparator ?? ".").accessibilityHidden(true)
                    Picker("Tenths", selection: part(tenths % 10) { tenths / 10 * 10 + $0 }) {
                        ForEach(0...9, id: \.self) { Text(verbatim: "\($0)").tag($0) }
                    }
                    Text("seconds")
                }
                .pickerStyle(.wheel)
                .frame(height: 120)
            }
        } footer: {
            Text("A different, swelling sound tells when the time is up. It is never counted as a shot.")
        }
    }

    private func part(_ value: Int, _ whole: @escaping (Int) -> Int) -> Binding<Int> {
        Binding { value } set: { model.settings.parTenths = whole($0) }
    }
}

/// Who gives the start signal, right where the filming is started.
struct TimerChoice: View {
    @Bindable var signal: SignalModel
    let showSettings: () -> Void

    var body: some View {
        VStack(spacing: 8) {
            Picker("Timer", selection: $signal.settings.isOn) {
                Text("App timer").tag(true)
                Text("Own timer").tag(false)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("timer-choice")
            Button(action: showSettings) {
                HStack {
                    if signal.settings.isOn { summary } else { Text("The app listens for your timer") }
                    Image(systemName: "slider.horizontal.3").foregroundStyle(Theme.accent)
                }
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
                .frame(maxWidth: .infinity, minHeight: 44)
                .contentShape(.rect)
            }
            .accessibilityIdentifier("signal-settings")
            .accessibilityHint("Opens the settings of the timer")
        }
        .foregroundStyle(.white)
        .padding(.horizontal, 12)
        .padding(.top, 10)
        .background(.black.opacity(0.6), in: .rect(cornerRadius: 20))
        .frame(maxWidth: 420)
        .environment(\.colorScheme, .dark)
    }

    private var summary: Text {
        let range = signal.settings.delayRange
        let from = range.lowerBound.formatted(), until = range.upperBound.formatted()
        let beep = range.lowerBound == range.upperBound ? Text("Beep after \(from) s") : Text("Beep after \(from) to \(until) s")
        guard let par = signal.settings.parSeconds else { return beep }
        return Text("\(beep), par \(par.formatted()) s")
    }
}

/// On top of the picture while filming.
struct SignalStatus: View {
    let state: SignalModel.State

    var body: some View {
        switch state {
        case .idle, .sounded:
            EmptyView()
        case .waiting(let isQuiet):
            Label("Get ready: the phone will beep", systemImage: "speaker.wave.3.fill")
                .font(.title3.weight(.semibold))
                .symbolEffect(.pulse)
                .accessibilityIdentifier("signal-waiting")
            if isQuiet { Label("The volume is low", systemImage: "speaker.wave.1").font(.headline) }
        case .failed(let problem):
            Label {
                switch problem {
                case .headphones: Text("No beep: the sound goes to headphones. Still filming.")
                case .parLost: Text("The par time won't sound: the phone's sound changed. Still filming.")
                case .notPlaying: Text("The beep couldn't be played. Still filming.")
                }
            } icon: { Image(systemName: "speaker.slash.fill") }
                .font(.headline)
        }
    }
}

extension StartSignal.Delay {
    fileprivate var title: Text {
        guard let range else { return Text("Own choice") }
        return self == .none ? Text("None") : Text("\(Int(range.lowerBound)) to \(Int(range.upperBound)) seconds")
    }
}
