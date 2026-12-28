import AVFoundation
import Foundation
import ShotMetricsCore
import SyntheticAudio
import Testing
@testable import ShotMetricsMedia

final class ImportTests {
    private let folder = FileManager.default.temporaryDirectory.appending(path: "ImportTests-\(UUID())")
    private let run = SyntheticRun(seed: 4, shotSeconds: [2])

    init() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    deinit {
        try? FileManager.default.removeItem(at: folder)
    }

    @Test func acceptsAVideoWithSound() async throws {
        let url = folder.appending(path: "good.mov")
        try await SyntheticMovie().write(run.audio, to: url)
        let duration = try await VideoInspector().inspect(url).durationSeconds
        #expect(abs(duration - run.audio.durationSeconds) < 0.1)
    }

    @Test func explainsWhatIsWrongWithOtherFiles() async throws {
        let silent = folder.appending(path: "silent.mov")
        var movie = SyntheticMovie()
        movie.sound = .none
        try await movie.write(run.audio, to: silent)
        await #expect(throws: VideoInspector.Problem.noSound) { try await VideoInspector().inspect(silent) }

        let soundOnly = folder.appending(path: "sound.mov")
        movie = SyntheticMovie()
        movie.hasPicture = false
        try await movie.write(run.audio, to: soundOnly)
        await #expect(throws: VideoInspector.Problem.notAVideo) { try await VideoInspector().inspect(soundOnly) }

        let text = folder.appending(path: "text.mp4")
        try Data("hello".utf8).write(to: text)
        await #expect(throws: VideoInspector.Problem.notAVideo) { try await VideoInspector().inspect(text) }

        let long = folder.appending(path: "long.mov")
        try await SyntheticMovie().write(run.audio, to: long)
        await #expect(throws: VideoInspector.Problem.tooLong(maximumSeconds: 1)) {
            try await VideoInspector(maximumSeconds: 1).inspect(long)
        }
    }

    /// It would be empty as soon as the other file is gone, and could show a file that the user didn't choose.
    @Test func refusesAVideoWhosePictureAndSoundAreInAnotherFile() async throws {
        let whole = folder.appending(path: "whole.mov"), pointer = folder.appending(path: "pointer.mov")
        try await SyntheticMovie().write(run.audio, to: whole)
        let source = AVURLAsset(url: whole)
        let movie = try AVMutableMovie(settingsFrom: AVMovie(url: whole), options: nil)
        let all = CMTimeRange(start: .zero, duration: try await source.load(.duration))
        try movie.insertTimeRange(all, of: source, at: .zero, copySampleData: false)
        try movie.writeHeader(to: pointer, fileType: .mov, options: .addMovieHeaderToDestination)
        await #expect(throws: VideoInspector.Problem.notAVideo) { try await VideoInspector().inspect(pointer) }
    }

    @Test func theCacheReturnsWhatWasSaved() throws {
        let cache = AnalysisCache(folder: folder.appending(path: "Analysis"))
        let id = UUID()
        #expect(cache.analysis(for: id) == nil)
        let analysis = SignalShotDetector().analyse(run.audio)
        try cache.save(analysis, for: id)
        #expect(cache.analysis(for: id) == analysis)
        #expect(cache.analysis(for: UUID()) == nil)
    }

    /// The measurements can always be made again, so anything doubtful is ignored.
    @Test func aDamagedOrOutdatedCacheCountsAsEmpty() throws {
        let cache = AnalysisCache(folder: folder)
        let id = UUID()
        try cache.save(SignalShotDetector().analyse(run.audio), for: id)
        let file = try #require(try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).first)
        let saved = try String(contentsOf: file, encoding: .utf8)
        let outdated = saved.replacing("\"version\":\(AnalysisCache.version)", with: "\"version\":0")
        try outdated.write(to: file, atomically: true, encoding: .utf8)
        #expect(cache.analysis(for: id) == nil)
        try Data("{".utf8).write(to: file)
        #expect(cache.analysis(for: id) == nil)
    }
}
