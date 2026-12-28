import Foundation
import Observation
import os
import ShotMetricsCore

/// The user's own templates, one file each, so that a damaged one can't take the others with it.
@MainActor
@Observable
final class TemplateStore {
    struct EmptyName: Error {}

    /// Sorted by name.
    private(set) var templates: [OverlayTemplate] = []
    private let folder: URL
    private let log = Logger(subsystem: "app.shotmetrics", category: "templates")

    init(folder: URL = .applicationSupportDirectory.appending(path: "Templates")) {
        self.folder = folder
        // There is no folder until the first one is saved.
        let files = (try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)) ?? []
        for file in files where file.pathExtension == "json" {
            do {
                templates.append(try JSONDecoder().decode(OverlayTemplate.self, from: Data(contentsOf: file)))
            } catch {
                // Left where it is. A later version may be able to read it.
                log.error("A template could not be read: \(error.localizedDescription)")
            }
        }
        sort()
    }

    /// Saves a copy under a new name.
    @discardableResult
    func save(_ template: OverlayTemplate, name: String) throws -> OverlayTemplate {
        var copy = template
        copy.id = UUID()
        copy.name = try Self.checked(name)
        try write(copy)
        templates.append(copy)
        sort()
        return copy
    }

    /// Saves a design as it is shown in a video. For a comparison whose runs have swapped places, it is turned back first.
    @discardableResult
    func save(_ template: OverlayTemplate, name: String, from editor: any VideoProject) throws -> OverlayTemplate {
        var design = Self.arranged(template, editor).withoutMoments
        if editor.sideNames != nil { design.isMadeForComparisons = true }
        return try save(design, name: name)
    }

    /// Those that suit a video, with each run's texts where the run is. A design for two runs says too little about one, and the
    /// other way round.
    func templates(for editor: any VideoProject) -> [OverlayTemplate] {
        templates.filter { $0.isForComparisons == (editor.sideNames != nil) }.map { Self.arranged($0, editor) }
    }

    /// Doing it twice changes nothing.
    private static func arranged(_ template: OverlayTemplate, _ editor: any VideoProject) -> OverlayTemplate {
        (editor as? ComparisonModel)?.document.arranged(template) ?? template
    }

    @discardableResult
    func duplicate(_ template: OverlayTemplate, name: String) throws -> OverlayTemplate {
        try save(template, name: name)
    }

    func rename(_ template: OverlayTemplate, to name: String) throws {
        guard let index = templates.firstIndex(where: { $0.id == template.id }) else { return }
        var renamed = templates[index]
        renamed.name = try Self.checked(name)
        try write(renamed)
        templates[index] = renamed
        sort()
    }

    /// Videos whose overlay was changed have a copy of their own. The others follow the one chosen in Settings.
    func delete(_ template: OverlayTemplate) throws {
        try FileManager.default.removeItem(at: file(template))
        templates.removeAll { $0.id == template.id }
    }

    private static func checked(_ name: String) throws -> String {
        let name = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { throw EmptyName() }
        return String(name.prefix(RunNames.longest))
    }

    private func write(_ template: OverlayTemplate) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(template).write(to: file(template), options: .atomic)
    }

    private func file(_ template: OverlayTemplate) -> URL {
        folder.appending(path: "\(template.id.uuidString).json")
    }

    private func sort() {
        templates.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
}
