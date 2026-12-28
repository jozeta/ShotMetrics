import AVFoundation
import Foundation
import ShotMetricsCore

extension EditorModel: VideoProject {
    var template: OverlayTemplate { document.overlay ?? standardOverlay.template }

    var exportSettings: ExportSettings { document.export ?? StandardExport.chosen() }

    var run: OverlayRun { run(label: "") }

    /// - Parameter label: what tells it apart from the run it is compared with.
    func run(label: String) -> OverlayRun {
        var run = OverlayRun(
            document: document,
            names: .init(
                shooter: names.shooter, drill: names.drill,
                date: session.createdAt.formatted(.dateTime.year().month(.twoDigits).day(.twoDigits)),
                label: label
            ),
            division: division, decimalSeparator: Locale.current.decimalSeparator ?? "."
        )
        run.endSeconds = shownRange.upperBound
        return run
    }

    var painting: OverlayPainting {
        OverlayPainting(run: run, template: template, sketches: document.sketches ?? [], renderer: .standard)
    }

    /// The part of the recording that is exported.
    var shownRange: ClosedRange<Double> {
        let whole = 0...max(source?.duration ?? duration, 0.1)
        guard let trim = document.trim else { return whole }
        return trim.clamped(to: whole)
    }

    func layout(for settings: ExportSettings, shortSide: Int?) -> FrameLayout {
        FrameLayout(
            sourceWidth: Double(source?.size.width ?? 0), sourceHeight: Double(source?.size.height ?? 0), aspect: settings.aspect,
            fills: settings.fills, position: settings.position, shortSide: shortSide ?? settings.resolution.shortSide
        )
    }

    /// Soon after a shot, most elements have something to show.
    var openingSeconds: Double {
        let position = document.markers.shots.first?.marker.position ?? document.markers.beep?.position
        return position.map { seconds(of: $0) + 0.3 } ?? shownRange.lowerBound
    }

    var filmedAt: Date { session.createdAt }
    var sideNames: BySide<String>? { nil }

    var moments: [VideoEffects.Moment] { run.moments.filter { shownRange.contains($0.seconds) } }

    func title(of moment: VideoEffects.Moment) -> String {
        (run.shotIDs.firstIndex(of: moment.id)).map { "\($0 + 1)" } ?? ""
    }

    /// A date alone says nothing to the one who gets the file.
    var exportNames: [String] { names == RunNames() ? ["ShotMetrics"] : [names.drill, names.shooter] }
}

extension OverlayRenderer {
    static let standard = OverlayRenderer { LogoStore.standard.image($0) }
}
