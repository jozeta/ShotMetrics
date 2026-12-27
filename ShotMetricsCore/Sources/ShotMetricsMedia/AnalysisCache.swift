import Foundation
import ShotMetricsCore

/// Keeps the measurements of each recording, so that opening a session again is immediate.
///
/// Everything here can be made again from the video, so the system may empty the folder at any time.
public struct AnalysisCache: Sendable {
    /// Raise this when the measurements change, so that old ones are made again.
    static let version = 2

    private struct Entry: Codable {
        let version: Int
        let analysis: SoundAnalysis
    }

    private let folder: URL

    public init(folder: URL) {
        self.folder = folder
    }

    /// `nil` when there is nothing usable.
    public func analysis(for id: UUID) -> SoundAnalysis? {
        guard let data = try? Data(contentsOf: file(for: id)),
              let entry = try? JSONDecoder().decode(Entry.self, from: data),
              entry.version == Self.version else { return nil }
        return entry.analysis
    }

    public func save(_ analysis: SoundAnalysis, for id: UUID) throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try JSONEncoder().encode(Entry(version: Self.version, analysis: analysis)).write(to: file(for: id), options: .atomic)
    }

    private func file(for id: UUID) -> URL {
        folder.appending(path: "\(id.uuidString).json")
    }
}
