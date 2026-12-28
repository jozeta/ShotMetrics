import Foundation
import Observation
import ShotMetricsCore
import UIKit

/// Exports the video of a run or a comparison and hands it over.
@MainActor
@Observable
final class ExportModel {
    enum State {
        case idle
        /// From 0 to 1.
        case working(Double)
        /// The app was left. iOS doesn't let it draw then, so the export starts over when the user comes back.
        case waiting
        case finished(URL)
        case failed(VideoExporter.Problem)
    }

    enum Saving: Equatable {
        case notSaved, saving, saved, noAccess
        case failed(String)
    }

    private(set) var state = State.idle
    private(set) var saving = Saving.notSaved
    /// Kept with the session. A change makes a finished video out of date.
    var settings: ExportSettings {
        get { editor.exportSettings }
        set {
            guard newValue != settings else { return }
            editor.setExport(newValue)
            cancel()
            prepare()
        }
    }

    /// With the slow motion and highlights of the settings. `nil` when there are none, or until it is made.
    private(set) var cut: VideoCut?
    private var cutter: Task<Void, Never>?
    /// The cut that is being made, or was made last.
    private var wanted: Wanted?
    private struct Wanted: Equatable {
        let map: TimeMap
        let sound: VideoEffects.Sound
        let video: ObjectIdentifier
        let spoken: [SpokenComment]
    }
    private(set) var isCutting = false
    /// The user asked for the video before it was made.
    private var startsWhenCut = false

    let editor: any VideoProject
    private let folder: URL
    /// Set when something needs a purchase, which is then offered.
    var needed: ProReason?
    let pro: ProStore
    private let freeBytes: () -> Int64?
    private let saveToPhotos: (URL) async throws -> Void
    private var job: Task<Void, Never>?
    /// Tells a cancelled export from the one that replaced it.
    private var isCancelledAfterSaving = false
    private var jobNumber = 0

    init(
        editor: any VideoProject, folder: URL = .temporaryDirectory.appending(path: "Exports"),
        freeBytes: @escaping () -> Int64? = ExportModel.freeBytesOnPhone,
        saveToPhotos: @escaping (URL) async throws -> Void = PhotoLibrary.save, pro: ProStore = .shared
    ) {
        self.pro = pro
        self.editor = editor
        self.folder = folder
        self.freeBytes = freeBytes
        self.saveToPhotos = saveToPhotos
    }

    /// The screen has to stay until this is over.
    var isBusy: Bool { isWorking || saving == .saving }

    var isWorking: Bool {
        switch state {
        case .working, .waiting: true
        case .idle, .finished, .failed: false
        }
    }

    /// `nil` if the picture of the recording can't be read.
    var exporter: VideoExporter? {
        guard let source = cut?.source ?? editor.source else { return nil }
        return VideoExporter(
            source: source, range: range, settings: settings, layout: editor.layout(for: settings),
            painting: settings.hasOverlay ? editor.painting.following(cut?.map).marked(pro.entitlements.marksVideos) : nil
        )
    }

    /// What is played and exported, in the time of the finished video.
    var range: ClosedRange<Double> { cut?.range ?? editor.shownRange }

    private var spoken: [SpokenComment] { settings.leavesOutVoice == true ? [] : editor.spoken }

    /// `nil` when the video is played as it is.
    private var map: TimeMap? {
        let shown = editor.shownRange
        return settings.effects?.timeMap(for: shown, moments: editor.moments) ?? (spoken.isEmpty ? nil : try? TimeMap(trimmedTo: shown))
    }

    /// Makes the video with slow motion, highlights and spoken comments when they have changed. Only slowed sound is written to a file.
    func prepare() {
        guard let map, let source = editor.source else {
            cutter?.cancel()
            (cut, wanted, isCutting) = (nil, nil, false)
            return
        }
        let sound = settings.effects?.sound ?? .slowed, spoken = spoken
        let new = Wanted(map: map, sound: sound, video: ObjectIdentifier(source.asset), spoken: spoken)
        guard new != wanted else { return }
        wanted = new
        isCutting = true
        cutter?.cancel()
        cutter = Task {
            do {
                if sound == .slowed { try checkSpace(forSoundIn: map, of: source) }
                let made = try await VideoCut.make(source, map, sound: sound, spoken: spoken)
                guard wanted == new, !Task.isCancelled else { return }
                cut = made
            } catch {
                guard wanted == new, !Task.isCancelled else { return }
                (cut, wanted, startsWhenCut) = (nil, nil, false)
                state = .failed(VideoExporter.problem(error) as? VideoExporter.Problem ?? .failed(error.localizedDescription))
            }
            isCutting = false
            if startsWhenCut { start() }
        }
    }

    private func checkSpace(forSoundIn map: TimeMap, of source: VideoSource) throws {
        let seconds = map.segments.filter { $0.speed < 1 }.map { ($0.source.upperBound - $0.source.lowerBound) / $0.speed }.reduce(0, +)
        let bytes = Int64(seconds * SlowSound.bytesPerSecond) * Int64(source.pictures.count)
        if let free = freeBytes(), free < bytes + Self.spareBytes { throw VideoExporter.Problem.diskFull }
    }

    /// The phone needs some room for itself.
    private static let spareBytes: Int64 = 100_000_000

    func waitUntilCut() async { await cutter?.value }

    /// `nil` when these settings can be exported. A video without an overlay is always free, unless it is made of something that isn't.
    private var missing: ProReason? {
        let entitlements = pro.entitlements
        if settings.effects?.isHighlights == true, !entitlements.allows(.highlights) { return .feature(.highlights) }
        if let layout = exporter?.layout, Self.takesPro(layout), !entitlements.allows(.ultraHD) { return .feature(.ultraHD) }
        return spends.first { !entitlements.allowsOneMore($0) }.map(ProReason.limit)
    }

    /// Larger than 1080p. A small recording isn't enlarged, whatever is chosen.
    static func takesPro(_ layout: FrameLayout) -> Bool { min(layout.width, layout.height) > 1_080 }

    /// What a video with these settings is counted as.
    private var spends: [FreeAllowance] {
        let isSlow = map?.segments.contains { $0.speed < 1 } == true
        return (isSlow ? [.slowVideos] : []) + (settings.hasOverlay ? [.overlayVideos] : [])
    }

    /// The only way to an exported video, and so the place where free exports are counted and limited.
    func start() {
        guard saving != .saving, !isCutting else { return }
        needed = missing
        guard needed == nil else { return }
        cancel()
        // Making it failed the last time. Without it, all of the video would be exported at its usual speed.
        if cut == nil, map != nil, editor.source != nil {
            startsWhenCut = true
            return prepare()
        }
        guard let exporter else {
            state = .failed(.failed(CocoaError(.fileReadCorruptFile).localizedDescription))
            return
        }
        // The estimate is rough.
        if let free = freeBytes(), free < exporter.estimatedBytes * 3 / 2 + Self.spareBytes {
            state = .failed(.diskFull)
            return
        }
        state = .working(0)
        let number = jobNumber, spends = spends
        let file = folder.appending(path: UUID().uuidString).appending(path: fileName).appendingPathExtension("mp4")
        // The screen would otherwise lock in the middle of a long export and stop it.
        UIApplication.shared.isIdleTimerDisabled = true
        job = Task {
            let result: State
            do {
                try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
                let (steps, signal) = AsyncStream.makeStream(of: Double.self, bufferingPolicy: .bufferingNewest(1))
                let watcher = Task {
                    for await step in steps where number == jobNumber { state = .working(step) }
                }
                defer { watcher.cancel() }
                try await exporter.write(to: file) { signal.yield($0) }
                signal.finish()
                await watcher.value
                if number == jobNumber { spends.forEach(pro.count) }
                result = .finished(file)
            } catch {
                result = .failed(error as? VideoExporter.Problem ?? .failed(error.localizedDescription))
            }
            guard number == jobNumber else { return }
            UIApplication.shared.isIdleTimerDisabled = false
            state = result
        }
    }

    /// Stops, and removes a finished video that isn't needed any more.
    func cancel() {
        // Photos is still reading the file. It is removed as soon as that is done.
        guard saving != .saving else {
            isCancelledAfterSaving = true
            return
        }
        stop()
        // The user's own copies are in Photos or wherever they were shared.
        try? FileManager.default.removeItem(at: folder)
        saving = .notSaved
        state = .idle
    }

    private func stop() {
        startsWhenCut = false
        jobNumber += 1
        job?.cancel()
        job = nil
        UIApplication.shared.isIdleTimerDisabled = false
    }

    // MARK: Leaving the app

    func leftApp() {
        guard case .working = state else { return }
        stop()
        state = .waiting
    }

    func cameBack() {
        if case .waiting = state { start() }
    }

    // MARK: Afterwards

    func save() async {
        guard case .finished(let file) = state, saving != .saving, saving != .saved else { return }
        saving = .saving
        let result: Saving
        do {
            try await saveToPhotos(file)
            result = .saved
        } catch is PhotoLibrary.NoAccess {
            result = .noAccess
        } catch {
            result = .failed(error.localizedDescription)
        }
        saving = result
        if isCancelledAfterSaving {
            isCancelledAfterSaving = false
            cancel()
        }
    }

    func waitUntilDone() async {
        await job?.value
    }

    var fileName: String {
        // The day where the phone is, as in the overlay. ISO 8601 is otherwise in GMT.
        let day = editor.filmedAt.formatted(Date.ISO8601FormatStyle(timeZone: .current).year().month().day())
        return ExportName.make(from: editor.exportNames + [settings.keepsDateAndPlace ? day : ""])
    }

    nonisolated static func freeBytesOnPhone() -> Int64? {
        let values = try? URL.temporaryDirectory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey])
        return values?.volumeAvailableCapacityForImportantUsage
    }
}
