import ShotMetricsCore
import SwiftUI

// The same choices for one video, under Export, and for new ones, in Settings.

/// Choosing what the video is for also sets the shape and the quality.
struct ExportPurposePicker: View {
    @Binding var settings: ExportSettings

    var body: some View {
        Picker("Made for", selection: Binding { settings.preset } set: { preset in
            settings.use(preset)
            // The preset for YouTube is in 4K.
            if settings.resolution == .ultraHD, !ProStore.shared.entitlements.allows(.ultraHD) { settings.resolution = .fullHD }
        }) {
            Text("Messaging").tag(ExportSettings.Preset.messaging)
            Text("Instagram and TikTok").tag(ExportSettings.Preset.social)
            Text("YouTube").tag(ExportSettings.Preset.youTube)
        }
    }
}

struct ExportShapePicker: View {
    @Binding var settings: ExportSettings

    var body: some View {
        Picker("Shape", selection: $settings.aspect) {
            ForEach(ExportSettings.Aspect.allCases, id: \.self) { $0.title.tag($0) }
        }
    }
}

struct ExportFillPicker: View {
    @Binding var settings: ExportSettings

    var body: some View {
        Picker("Picture", selection: $settings.fills) {
            Text("Fill and crop").tag(true)
            Text("Show everything").tag(false)
        }
        .pickerStyle(.segmented)
    }
}

struct ExportQualityPickers: View {
    @Binding var settings: ExportSettings
    @State private var needed: ProReason?

    private var resolution: Binding<ExportSettings.Resolution> {
        Binding { settings.resolution } set: { wanted in
            if wanted == .ultraHD, !ProStore.shared.entitlements.allows(.ultraHD) {
                needed = .feature(.ultraHD)
            } else {
                settings.resolution = wanted
            }
        }
    }

    var body: some View {
        Picker("Resolution", selection: resolution) {
            ForEach(ExportSettings.Resolution.allCases, id: \.self) { Text(verbatim: $0.title).tag($0) }
        }
        .accessibilityIdentifier("resolution")
        .sheet(item: $needed) { ProView(reason: $0) }
        Picker("Format", selection: $settings.codec) {
            Text("H.264, plays everywhere").tag(ExportSettings.Codec.h264)
            Text("HEVC, smaller files").tag(ExportSettings.Codec.hevc)
        }
    }
}

extension ExportSettings.Resolution {
    /// The same in every language.
    var title: String {
        switch self {
        case .hd720: "720p"
        case .fullHD: "1080p"
        case .ultraHD: "4K"
        }
    }
}
