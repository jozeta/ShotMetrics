import Foundation
import os
import ShotMetricsCore
import ShotMetricsMedia

/// What the editor needs to know about the sound of a recording.
struct SoundMeasurements: Sendable {
    let analysis: SoundAnalysis
    let peaks: WaveformPeaks
}

/// Measures the sound of a recording, or fetches earlier measurements.
struct RecordingAnalyser: Sendable {
    let cache: AnalysisCache

    static let standard = RecordingAnalyser(
        cache: AnalysisCache(folder: .cachesDirectory.appending(path: "Analysis"))
    )

    /// Not tied to the main actor, so the interface stays responsive.
    nonisolated func measure(_ video: URL, id: UUID) async throws -> SoundMeasurements {
        let savedAnalysis = cache.analysis(for: id)
        if let savedAnalysis, let peaks = cache.peaks(for: id) {
            return SoundMeasurements(analysis: savedAnalysis, peaks: peaks)
        }
        let audio = try await AudioFileReader().readAudio(from: video)
        try Task.checkCancellation()
        let measurements = SoundMeasurements(
            analysis: savedAnalysis ?? SignalShotDetector().analyse(audio), peaks: WaveformPeaks(audio)
        )
        do {
            try cache.save(measurements.analysis, for: id)
            try cache.save(measurements.peaks, for: id)
        } catch {
            // Only costs a few seconds the next time.
            Logger(subsystem: "app.shotmetrics", category: "analysis")
                .error("The analysis could not be cached: \(error.localizedDescription)")
        }
        return measurements
    }
}
