import Foundation
import os
import ShotMetricsCore
import ShotMetricsMedia

/// Measures the sound of a recording, or fetches earlier measurements.
struct RecordingAnalyser: Sendable {
    let cache: AnalysisCache

    static let standard = RecordingAnalyser(
        cache: AnalysisCache(folder: .cachesDirectory.appending(path: "Analysis"))
    )

    /// Not tied to the main actor, so the interface stays responsive.
    nonisolated func analysis(of video: URL, id: UUID) async throws -> SoundAnalysis {
        if let saved = cache.analysis(for: id) {
            return saved
        }
        let audio = try await AudioFileReader().readAudio(from: video)
        try Task.checkCancellation()
        let analysis = SignalShotDetector().analyse(audio)
        do {
            try cache.save(analysis, for: id)
        } catch {
            // Only costs a few seconds the next time.
            Logger(subsystem: "app.shotmetrics", category: "analysis")
                .error("The analysis could not be cached: \(error.localizedDescription)")
        }
        return analysis
    }
}
