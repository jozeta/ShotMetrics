import ShotMetricsCore
import SwiftUI

extension CaptureSettings {
    private static let key = "captureSettings"
    static let gridKey = "showsGrid"

    /// What the user has chosen, in Settings or in the camera.
    static func chosen(in defaults: UserDefaults = .standard) -> CaptureSettings {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(CaptureSettings.self, from: $0) } ?? .standard
    }

    static func choose(_ settings: CaptureSettings, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

/// Lens, resolution and frame rate, of which only what the phone can do is listed.
struct CapturePickers: View {
    let capabilities: CaptureCapabilities
    @Binding var settings: CaptureSettings

    var body: some View {
        Picker("Lens", selection: $settings.lens) {
            ForEach(capabilities.lenses, id: \.self) { Text($0.name).tag($0) }
        }
        .accessibilityIdentifier("capture-lens")
        Picker("Resolution", selection: $settings.resolution) {
            ForEach(capabilities.resolutions(for: settings.lens), id: \.self) { Text(verbatim: $0.name).tag($0) }
        }
        .accessibilityIdentifier("capture-resolution")
        Picker("Frames per second", selection: $settings.framesPerSecond) {
            ForEach(capabilities.frameRates(for: settings.lens, settings.resolution), id: \.self) { Text(verbatim: "\($0)").tag($0) }
        }
        .accessibilityIdentifier("capture-rate")
    }
}

/// How new videos are filmed, for all of the app. The camera has the same choices.
struct RecordingSettings: View {
    @State private var capabilities = CaptureCapabilities.everything
    @State private var settings = CaptureSettings.chosen()
    @State private var signal = SignalModel(player: SignalPlayer())
    @AppStorage(CaptureSettings.gridKey) private var showsGrid = true
    @AppStorage(PhoneButtons.key) private var filmsWithButtons = true

    var body: some View {
        Form {
            Group {
                Section {
                    CapturePickers(capabilities: capabilities, settings: Binding { settings } set: { wanted in
                        settings = capabilities.closest(to: wanted) ?? wanted
                        CaptureSettings.choose(settings)
                    })
                    Toggle("Grid", isOn: $showsGrid)
                } header: {
                    Text("Camera")
                } footer: {
                    Text("""
                        1080p at 60 suits most runs. 4K is sharper, but takes about four times the storage, and 120 is for slow motion. \
                        The times are just as exact with all of them, because they come from the sound.
                        """)
                }
                Section {
                    Toggle("Film with the phone's buttons", isOn: $filmsWithButtons).accessibilityIdentifier("phone-buttons")
                } footer: {
                    Text("""
                        The volume buttons and the camera button start and stop filming, and so do many Bluetooth remotes. \
                        Turn it off to change the volume with the buttons while the camera is open.
                        """)
                }
                SoundSettings()
                Section {
                    NavigationLink("Start signal, par time and automatic stop") { SignalForm(model: signal) }
                        .accessibilityIdentifier("timer-settings")
                } header: {
                    Text("Timer")
                }
            }
            .card()
        }
        .compactList()
        .background(Theme.background)
        .navigationTitle("Recording")
        .navigationBarTitleDisplayMode(.inline)
        .task {
            // The simulator has no camera, but the choices are still there to look at.
            let possible = await PhoneCamera.capabilities()
            // This page is made before it is opened, and may have been changed since.
            settings = .chosen()
            guard let closest = possible.closest(to: settings) else { return }
            capabilities = possible
            settings = closest
        }
    }
}
