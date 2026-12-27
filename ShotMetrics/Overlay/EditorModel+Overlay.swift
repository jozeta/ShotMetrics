import AVFoundation
import Foundation
import ShotMetricsCore

extension EditorModel {
    /// Splits in the video are what the app is for, so a new video starts with the list of them.
    var template: OverlayTemplate { document.overlay ?? BuiltInTemplate.splitList.template }

    var exportSettings: ExportSettings { document.export ?? ExportSettings(preset: .messaging) }

    var run: OverlayRun {
        OverlayRun(
            document: document,
            names: .init(
                shooter: names.shooter, drill: names.drill,
                date: session.createdAt.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits))
            ),
            division: division, decimalSeparator: Locale.current.decimalSeparator ?? "."
        )
    }

    var painting: OverlayPainting {
        OverlayPainting(run: run, template: template, renderer: .standard)
    }

    /// The part of the recording that is exported.
    var shownRange: ClosedRange<Double> {
        let whole = 0...max(source?.duration ?? duration, 0.1)
        guard let trim = document.trim else { return whole }
        return trim.clamped(to: whole)
    }

    func layout(for settings: ExportSettings, shortSide: Int? = nil) -> FrameLayout {
        FrameLayout(
            sourceWidth: Double(source?.size.width ?? 0), sourceHeight: Double(source?.size.height ?? 0), aspect: settings.aspect,
            fills: settings.fills, position: settings.position, shortSide: shortSide ?? settings.resolution.shortSide
        )
    }

    /// Enough pixels for the sharpest phone screen. Everything is relative to the frame, so the size changes nothing else.
    static let previewShortSide = 1_080

    /// What the player shows: the same as an export with these settings, but with every picture of the recording.
    func preview(_ settings: ExportSettings) -> AVVideoComposition? {
        guard let source else { return nil }
        return .overlay(
            on: source, layout: layout(for: settings, shortSide: Self.previewShortSide),
            framesPerSecond: source.framesPerSecond,
            painting: settings.hasOverlay ? painting : nil
        )
    }
}

extension OverlayRenderer {
    static let standard = OverlayRenderer { LogoStore.standard.image($0) }
}
