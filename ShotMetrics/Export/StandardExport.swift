import ShotMetricsCore
import SwiftUI

/// How new videos are exported, chosen in Settings.
enum StandardExport {
    static let key = "standardExport"

    /// Falls back to the app's own standard when nothing readable is stored.
    static func chosen(in defaults: UserDefaults = .standard) -> ExportSettings {
        let stored = defaults.data(forKey: key).flatMap { try? JSONDecoder().decode(ExportSettings.self, from: $0) }
        return stored ?? ExportSettings(preset: .messaging)
    }

    static func choose(_ settings: ExportSettings, in defaults: UserDefaults = .standard) {
        guard let data = try? JSONEncoder().encode(settings) else { return }
        defaults.set(data, forKey: key)
    }
}

/// The export settings that make sense for every video. The rest is chosen for each one.
struct StandardExportChoice: View {
    @Binding var settings: ExportSettings

    var body: some View {
        Form {
            Group {
                Section { ExportPurposePicker(settings: $settings) }
                Section {
                    ExportShapePicker(settings: $settings)
                    if settings.aspect != .original { ExportFillPicker(settings: $settings) }
                }
                Section { ExportQualityPickers(settings: $settings) } footer: {
                    Text("""
                        Videos and comparisons whose export settings you haven't changed follow this too. A recording is never enlarged, \
                        so one with fewer pixels gives a smaller video.
                        """)
                }
            }
            .listRowBackground(Theme.surface)
        }
        .scrollContentBackground(.hidden)
        .background(Theme.background)
        .navigationTitle("Export for new videos")
        .navigationBarTitleDisplayMode(.inline)
    }
}
