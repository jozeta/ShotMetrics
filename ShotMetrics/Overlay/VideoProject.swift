import AVFoundation
import Foundation
import Observation
import ShotMetricsCore

/// Something that becomes a video with an overlay: a run, or two that are compared. The designer, the preview and the export work
/// with this, and don't know which it is.
@MainActor
protocol VideoProject: AnyObject, Observable {
    var template: OverlayTemplate { get }
    var exportSettings: ExportSettings { get }
    var painting: OverlayPainting { get }
    /// `nil` until it is known, or if the picture can't be read.
    var source: VideoSource? { get }
    /// The part that is played and exported, in seconds.
    var shownRange: ClosedRange<Double> { get }
    /// A moment when most of the overlay can be seen.
    var openingSeconds: Double { get }
    /// What the exported file is called, before the date.
    var exportNames: [String] { get }
    var filmedAt: Date { get }

    /// Names for A and B in the designer. `nil` for a single run.
    var sideNames: BySide<String>? { get }

    /// The shots that can be shown slowly or kept as highlights, in the order they are seen.
    var moments: [VideoEffects.Moment] { get }
    /// Heard over the video.
    var spoken: [SpokenComment] { get }
    /// Where it is saved.
    var store: SessionStore { get }
    /// The number of a shot, with the letter of its run in a comparison.
    func title(of moment: VideoEffects.Moment) -> String

    func layout(for settings: ExportSettings, shortSide: Int?) -> FrameLayout
    /// - Parameter isFinal: false while the user is still dragging or typing. It is shown, but not yet saved.
    func setOverlay(_ template: OverlayTemplate, isFinal: Bool)
    func setExport(_ settings: ExportSettings)

    var historyPosition: Int { get }
    var canUndo: Bool { get }
    var canRedo: Bool { get }
    func undo()
    func redo()
    /// The last change is on screen but could not be stored.
    var saveError: (any Error)? { get set }
}

extension Playback {
    /// The whole recording, with what is spoken over it.
    func openVideo(of run: EditorModel, hasVoice: Bool = true) {
        if hasVoice, let voiced = run.voiced.source { open(voiced) } else if let video = run.video { open(video) }
    }

    /// Where most of its overlay can be seen.
    func open(_ project: any VideoProject, hasVoice: Bool = true) {
        // A run also has its sound when the picture can't be read.
        if let run = project as? EditorModel {
            guard run.video != nil else { return }
            openVideo(of: run, hasVoice: hasVoice)
        } else if let source = project.source {
            open(source)
        }
        trim = project.shownRange
        seek(to: project.openingSeconds)
    }
}

extension VideoProject {
    /// Enough pixels for the sharpest phone screen. Everything is relative to the frame, so the size changes nothing else.
    static var previewShortSide: Int { 1_080 }

    var spoken: [SpokenComment] { [] }

    func setOverlay(_ template: OverlayTemplate) { setOverlay(template, isFinal: true) }
    func layout(for settings: ExportSettings) -> FrameLayout { layout(for: settings, shortSide: nil) }
    func previewLayout(for settings: ExportSettings) -> FrameLayout { layout(for: settings, shortSide: Self.previewShortSide) }

    /// What the player shows: the same as an export with these settings, but with every picture of the recording.
    ///
    /// - Parameter cut: with slow motion or highlights. Otherwise the recording as it is.
    /// - Parameter isMarked: as a free video is.
    func preview(_ settings: ExportSettings, cut: VideoCut? = nil, isMarked: Bool = false) -> AVVideoComposition? {
        guard let source = cut?.source ?? source else { return nil }
        return .overlay(
            on: source, layout: previewLayout(for: settings), framesPerSecond: source.framesPerSecond,
            painting: settings.hasOverlay ? painting.following(cut?.map).marked(isMarked) : nil
        )
    }
}
