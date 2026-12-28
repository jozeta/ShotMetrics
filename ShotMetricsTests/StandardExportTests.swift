import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import Testing
@testable import ShotMetrics

@MainActor
final class StandardExportTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "StandardExportTests-\(UUID())")

    deinit { try? FileManager.default.removeItem(at: root) }

    @Test func theChoiceIsRemembered() throws {
        let defaults = try #require(UserDefaults(suiteName: "StandardExportTests-\(UUID())"))
        #expect(StandardExport.chosen(in: defaults) == ExportSettings(preset: .messaging))
        var settings = ExportSettings(preset: .social)
        settings.resolution = .hd720
        settings.codec = .hevc
        settings.fills = false
        StandardExport.choose(settings, in: defaults)
        #expect(StandardExport.chosen(in: defaults) == settings)
        // Something unreadable must not stop anybody from exporting.
        defaults.set(Data("no".utf8), forKey: StandardExport.key)
        #expect(StandardExport.chosen(in: defaults) == ExportSettings(preset: .messaging))
    }

    @Test func videosFollowItUntilTheyHaveSettingsOfTheirOwn() throws {
        let store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        let sessions = try [store.createSession(), store.createSession()]
        let analyser = RecordingAnalyser(cache: AnalysisCache(folder: root.appending(path: "Analysis")))
        let run = EditorModel(session: sessions[0], store: store, analyser: analyser)
        let comparison = try #require(ComparisonModel(
            record: store.compare(sessions[0], with: sessions[1]), sessions: sessions, store: store, analyser: analyser
        ))
        // Nothing is awaited until it is put back, so no other test sees it.
        let before = UserDefaults.standard.data(forKey: StandardExport.key)
        defer { UserDefaults.standard.set(before, forKey: StandardExport.key) }
        StandardExport.choose(ExportSettings(preset: .youTube))
        #expect(run.exportSettings == ExportSettings(preset: .youTube))
        #expect(comparison.exportSettings == ExportSettings(preset: .youTube))
        comparison.setExport(ExportSettings(preset: .social))
        StandardExport.choose(ExportSettings(preset: .messaging))
        #expect(run.exportSettings == ExportSettings(preset: .messaging))
        #expect(comparison.exportSettings == ExportSettings(preset: .social))
    }
}
