import AVFoundation
import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

/// Slow motion and highlights of the made-up recording, with a beep at 1 s and shots at 2.50, 2.75, 3.60 and 3.85 s.
@MainActor
final class VideoCutTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "VideoCutTests-\(UUID())")
    private let store: SessionStore
    private let analyser: RecordingAnalyser
    private let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Synthetic/sample.mov")

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func session() throws -> Session {
        let copy = root.appending(path: "\(UUID()).mov")
        try FileManager.default.copyItem(at: sample, to: copy)
        return try store.addVideo(copy, filmedAt: nil)
    }

    private func exporting(_ editor: any VideoProject, _ change: (inout VideoEffects) -> Void) async -> ExportModel {
        let model = ExportModel(editor: editor, folder: root.appending(path: "Exports"), freeBytes: { nil }, saveToPhotos: { _ in })
        var effects = VideoEffects()
        change(&effects)
        model.settings.effects = effects
        await model.waitUntilCut()
        return model
    }

    private func opened() async throws -> EditorModel {
        let model = EditorModel(session: try session(), store: store, analyser: analyser)
        await model.load()
        return model
    }

    /// Where the shots are heard in an exported video, found in the same way as in a recording.
    private func heard(_ model: ExportModel) async throws -> (shots: [Double], duration: Double) {
        model.start()
        await model.waitUntilDone()
        guard case .finished(let file) = model.state else { throw CocoaError(.fileWriteUnknown) }
        let copy = root.appending(path: "\(UUID()).mp4")
        try FileManager.default.copyItem(at: file, to: copy)
        let duration = try await AVURLAsset(url: copy).load(.duration).seconds
        let result = EditorModel(session: try store.addVideo(copy, filmedAt: nil), store: store, analyser: analyser)
        await result.load()
        return (result.document.markers.shots.map { result.seconds(of: $0.marker.position) }, duration)
    }

    @Test func highlightsAreShortAndKeepTheSoundInPlace() async throws {
        let model = await exporting(try await opened()) {
            $0.isHighlights = true
            $0.secondsBefore = 2
            $0.secondsAfter = 0.3
        }
        // 0.5–4.15, where the shots are half a second earlier.
        #expect(abs(model.range.upperBound - 3.65) < 0.01)
        let (shots, duration) = try await heard(model)
        #expect(abs(duration - 3.65) < 0.1)
        #expect(shots.count == 4 && zip(shots, [2, 2.25, 3.1, 3.35]).allSatisfy { abs($0 - $1) < 0.03 }, "\(shots)")
    }

    @Test(arguments: VideoEffects.Sound.allCases) func slowMotionMovesWhatComesAfterIt(sound: VideoEffects.Sound) async throws {
        let editor = try await opened()
        let model = await exporting(editor) {
            $0.slowing = .part
            // Between the second and the third shot.
            $0.part = 3.0...3.4
            $0.speed = 0.25
            $0.sound = sound
        }
        #expect(abs(model.range.upperBound - editor.shownRange.upperBound - 1.2) < 0.01)
        let (shots, duration) = try await heard(model)
        #expect(abs(duration - editor.shownRange.upperBound - 1.2) < 0.1)
        #expect(shots.count == 4 && zip(shots, [2.5, 2.75, 4.8, 5.05]).allSatisfy { abs($0 - $1) < 0.03 }, "\(shots)")
    }

    /// Otherwise the next try would give the whole video at its usual speed.
    @Test func aCutThatFailedIsMadeBeforeTheNextExport() async throws {
        let editor = try await opened(), space = FreeSpace()
        let model = ExportModel(
            editor: editor, folder: root.appending(path: "Exports"), freeBytes: { space.bytes }, saveToPhotos: { _ in }
        )
        var effects = VideoEffects()
        effects.isHighlights = true
        effects.slowing = .aroundShots
        space.bytes = 1_000
        model.settings.effects = effects
        await model.waitUntilCut()
        guard case .failed(.diskFull) = model.state else { return #expect(Bool(false), "\(model.state)") }
        space.bytes = nil
        model.start()
        await model.waitUntilCut()
        await model.waitUntilDone()
        guard case .finished(let file) = model.state, let cut = model.cut else { return #expect(Bool(false), "\(model.state)") }
        let duration = try await AVURLAsset(url: file).load(.duration).seconds
        #expect(abs(duration - cut.map.outputDuration) < 0.1 && abs(duration - editor.shownRange.upperBound) > 0.2)
    }

    @MainActor private final class FreeSpace { var bytes: Int64? }

    @Test func aPictureThatIsTurnedIntoNothingIsRefused() {
        let size = CGSize(width: 1_920, height: 1_080)
        #expect(VideoSource.isUsable(size, .identity) && VideoSource.isUsable(size, CGAffineTransform(rotationAngle: .pi / 2)))
        #expect(!VideoSource.isUsable(size, CGAffineTransform(a: 0, b: 0, c: 0, d: 1, tx: 0, ty: 0)))
        #expect(!VideoSource.isUsable(size, CGAffineTransform(scaleX: .infinity, y: 1)))
    }

    /// A damaged file can say anything, and a number that is too large would end the app.
    @Test func aStrangePictureRateIsNotBelieved() async throws {
        for rate in [0, -5, .nan, .infinity] { #expect(VideoSource.usableRate(rate) == 30) }
        for rate in [0.000_01, 29.97, 240, 90_000_000] {
            let source = try await VideoSource(sample), usable = VideoSource.usableRate(rate)
            let layout = FrameLayout(sourceWidth: 64, sourceHeight: 64, aspect: .original, fills: true, position: 0.5, shortSide: 64)
            let composition = AVVideoComposition.overlay(on: source, layout: layout, framesPerSecond: usable, painting: nil)
            #expect(composition.frameDuration.isNumeric && composition.frameDuration.seconds > 0)
        }
        #expect(VideoSource.usableRate(29.97) == 29.97)
    }

    /// Each one waits for its pictures, which must not take the threads that make them.
    @Test func moreExportsAtOnceThanThereAreCores() async throws {
        let source = try await VideoSource(sample), folder = root
        let settings = ExportSettings(preset: .messaging)
        let layout = FrameLayout(
            sourceWidth: source.size.width, sourceHeight: source.size.height, aspect: .original, fills: true, position: 0.5, shortSide: 720
        )
        let exporter = VideoExporter(source: source, range: 0...1, settings: settings, layout: layout, painting: nil)
        let count = ProcessInfo.processInfo.activeProcessorCount + 4
        try await withThrowingTaskGroup(of: Void.self) { group in
            for number in 0..<count {
                group.addTask { try await exporter.write(to: folder.appending(path: "\(number).mp4")) { _ in } }
            }
            try await group.waitForAll()
        }
        #expect((0..<count).allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: "\($0).mp4").path) })
    }

    /// The preview is what is exported, and its clock shows real time.
    @Test func theOverlayFollowsRealTime() async throws {
        let editor = try await opened()
        let model = await exporting(editor) {
            $0.slowing = .part
            $0.part = 3.0...3.4
        }
        let cut = try #require(model.cut), painting = editor.painting.following(cut.map)
        for (output, real) in [(2.6, 2.6), (3.8, 3.2), (4.8, 3.6)] {
            #expect(painting.scene(at: output, aspect: .square) == editor.painting.scene(at: real, aspect: .square))
        }
        #expect(editor.preview(model.settings, cut: cut) != nil)
        model.settings.effects = nil
        #expect(model.cut == nil && model.range == editor.shownRange)
    }

    @Test func aComparisonIsSlowedAsOne() async throws {
        let sessions = [try session(), try session()]
        let comparison = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ))
        await comparison.load()
        comparison.change { $0.sound = .both }
        await comparison.waitUntilBuilt()
        #expect(comparison.moments.count == 8 && comparison.title(of: comparison.moments[0]) == "A 1")
        let model = await exporting(comparison) {
            $0.isHighlights = true
            $0.slowing = .aroundShots
        }
        let cut = try #require(model.cut)
        #expect(cut.source.pictures.count == 2)
        let tracks = try await cut.source.asset.load(.tracks)
        #expect(tracks.count == 4)
        for track in tracks {
            let range = try await track.load(.timeRange)
            #expect(abs(range.duration.seconds - model.range.upperBound) < 0.1)
        }
        let (_, duration) = try await heard(model)
        #expect(abs(duration - model.range.upperBound) < 0.1)
    }
}
