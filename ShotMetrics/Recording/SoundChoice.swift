import AVFAudio
import os
import ShotMetricsCore
import SwiftUI

extension DetectionSettings {
    private static let key = "standardDetection"

    /// What the shots of new videos are found with, chosen in Settings. Each video keeps what it started with.
    static func chosen(in defaults: UserDefaults = .standard) -> DetectionSettings {
        defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(DetectionSettings.self, from: $0) } ?? DetectionSettings()
    }

    static func choose(_ settings: DetectionSettings, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

/// Where the phone listens while it films.
enum MicrophoneDirection: String, CaseIterable {
    case allAround, towardTheShooter

    static let key = "microphoneDirection"
    private static let log = Logger(subsystem: "app.shotmetrics", category: "camera")

    static func chosen(in defaults: UserDefaults = .standard) -> MicrophoneDirection {
        defaults.string(forKey: key).flatMap(MicrophoneDirection.init(rawValue:)) ?? .allAround
    }

    var title: LocalizedStringKey {
        switch self {
        case .allAround: "All around"
        case .towardTheShooter: "Toward the shooter"
        }
    }

    /// Filming goes on with the usual microphone when the phone can't do it.
    func aim(_ microphone: AVAudioSessionPortDescription) {
        do {
            // Hears less of what is beside and behind the phone. Without that, the back microphone is no better than the usual one.
            guard self == .towardTheShooter, let back = microphone.dataSources?.first(where: { $0.orientation == .back }),
                  back.supportedPolarPatterns?.contains(.cardioid) == true else {
                // The choice would otherwise stay from the last time.
                return try microphone.setPreferredDataSource(nil)
            }
            try back.setPreferredPolarPattern(.cardioid)
            try microphone.setPreferredDataSource(back)
        } catch {
            Self.log.error("The microphone could not be aimed: \(error.localizedDescription)")
        }
    }

    /// What the system really does, which can be something else than what was asked for.
    func isUsed(by audio: AVAudioSession) -> Bool {
        let source = audio.inputDataSource
        let pattern = source?.selectedPolarPattern?.rawValue ?? "none"
        Self.log.info("Microphone: \(source?.dataSourceName ?? "usual", privacy: .public), pattern \(pattern, privacy: .public)")
        return self == .allAround || (source?.orientation == .back && source?.selectedPolarPattern == .cardioid)
    }
}

/// What helps the app to hear the shots, for all new videos.
struct SoundSettings: View {
    @AppStorage(MicrophoneDirection.key) private var microphone = MicrophoneDirection.allAround
    @State private var detection = DetectionSettings.chosen()

    var body: some View {
        section
            .onAppear { detection = .chosen() }
            // Also when it is changed with VoiceOver, which doesn't drag the slider.
            .onChange(of: detection) { DetectionSettings.choose(detection) }
    }

    private var section: some View {
        Section {
            Picker("Microphone", selection: $microphone) {
                ForEach(MicrophoneDirection.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .accessibilityIdentifier("microphone")
            SettingSlider(title: "Sensitivity", value: $detection.sensitivity) {}
        } header: {
            Text("Finding the shots")
        } footer: {
            Text("""
                Try Toward the shooter when others shoot beside you. Raise the sensitivity if the app misses shots, and lower it if it \
                finds shots that aren't there. 50 % suits most. New videos start with this value, and you can change it for each video.
                """)
        }
    }
}
