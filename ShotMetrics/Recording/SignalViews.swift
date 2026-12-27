import ShotMetricsCore
import SwiftUI

/// The settings for the app's own start and par signals.
struct SignalSettings: View {
    @Bindable var model: SignalModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        Toggle("Start signal", isOn: $model.settings.isOn).accessibilityIdentifier("start-signal")
                        if model.settings.isOn {
                            Picker("Delay", selection: $model.settings.delay) {
                                ForEach(StartSignal.Delay.allCases, id: \.self) { $0.title.tag($0) }
                            }
                        }
                    } footer: {
                        Text("The phone beeps after a random delay when you have started filming, and the times are counted from there.")
                    }
                    if model.settings.isOn { par }
                    Section {
                        Label {
                            Text("The signal is only as loud as the phone. People with hearing protection may not hear it.")
                        } icon: { Image(systemName: "ear.trianglebadge.exclamationmark") }
                        Label {
                            Text("It is a training aid. It doesn't replace range commands.")
                        } icon: { Image(systemName: "info.circle") }
                    }
                    .font(.footnote)
                }
                .listRowBackground(Theme.surface)
            }
            .scrollContentBackground(.hidden)
            .background(Theme.background)
            .navigationTitle("Start signal")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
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
        self == .none ? Text("None") : Text("\(Int(range.lowerBound)) to \(Int(range.upperBound)) seconds")
    }
}
