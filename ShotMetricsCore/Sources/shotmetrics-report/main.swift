import Foundation
import ShotMetricsCore
import ShotMetricsMedia
import SyntheticAudio

// Prints how accurate detection is.
//
//   shotmetrics-report                     synthetic recordings only
//   shotmetrics-report <folder>            also the recordings in the folder that have a JSON file with times
//   shotmetrics-report <folder> --draft    prints what is detected in every recording, without comparing
//   ... --live                             also what the count on screen would say while filming
//   ... --settings                         also with the sliders for sensitivity and echo filter in other places
//   ... --candidates                       with every measurement, for tuning
//   shotmetrics-report --sample <file>     writes the small movie that the app's tests import

/// The correct times for one recording. The format is described in Fixtures/Range/README.md.
struct ReferenceTimes: Decodable {
    let file: String
    /// Seconds from the start of the file.
    let beep: Double?
    let shots: [Double]
    /// How the times were established, and if a person has checked them.
    let source: String
    let isConfirmed: Bool
}

let arguments = CommandLine.arguments.dropFirst()
if arguments.first == "--sample", let path = arguments.dropFirst().first {
    var movie = SyntheticMovie()
    movie.sound = .compressed
    let run = SyntheticRun(seed: 2_026, beepSeconds: 1, shotSeconds: [2.5, 2.75, 3.6, 3.85])
    try await movie.write(run.audio, to: URL(filePath: path))
    exit(0)
}
let showsCandidates = arguments.contains("--candidates")
let showsLive = arguments.contains("--live")
let isDraft = arguments.contains("--draft")
let comparesSettings = arguments.contains("--settings")
let folder = arguments.first { !$0.hasPrefix("--") }.map { URL(filePath: $0) }
let detector = SignalShotDetector()

func percent(_ value: Double) -> String {
    String(format: "%.1f%%", value * 100)
}

func describe(_ report: DetectionReport) -> String {
    let errors = report.timingErrors.map(abs).sorted()
    let median = errors.isEmpty ? 0 : errors[errors.count / 2]
    return "precision \(percent(report.precision)), recall \(percent(report.recall)) "
        + "(\(report.correctShots) correct, \(report.falseShots) false, \(report.missedShots) missed), "
        + String(format: "timing error median %.1f ms, worst %.1f ms", median * 1_000, report.largestTimingError * 1_000)
}

/// Every measurement, marked with whether it belongs to a real shot.
func printCandidates(_ analysis: SoundAnalysis, correct: [Double]) {
    for candidate in analysis.shotCandidates {
        let time = analysis.timeline.assetSeconds(of: candidate.position)
        print(String(
            format: "    %@ %.3f sharp %.0f bright %.0f ringing %.0f boom %.0f rise %.0f",
            correct.contains { abs($0 - time) < 0.03 } ? "SHOT" : " -  ",
            time, candidate.sharpness, candidate.brightness, candidate.ringing, candidate.boom, candidate.boomRise
        ))
    }
}

/// The made-up runs have splits down to 0.10 s, and this measures if they are heard. The app offers splits that fast
/// as uncertain shots.
func reportSynthetic(name: String, noisy: Bool) {
    let detector = SignalShotDetector(fastestSplit: 0)
    var report = DetectionReport()
    var beeps = 0
    let seeds = UInt64(1)...40
    for seed in seeds {
        let run = SyntheticRun.random(seed: seed * 1_000, noisy: noisy)
        let analysis = detector.analyse(run.audio)
        let result = detector.pickMarkers(from: analysis, settings: .init())
        let timeline = run.audio.timeline
        if showsCandidates && seed <= 3 {
            print("  seed \(seed): correct \(run.shotSeconds.map { String(format: "%.3f", $0) }.joined(separator: " "))")
            printCandidates(analysis, correct: run.shotSeconds)
        }
        report.add(
            detected: result.shots.map { timeline.assetSeconds(of: $0.position) }, correct: run.shotSeconds, tolerance: 0.02
        )
        if let beep = result.beep, let correct = run.beepSeconds,
           abs(timeline.assetSeconds(of: beep.position) - correct) < 0.005 {
            beeps += 1
        }
    }
    print("\(name): \(describe(report)); beep right in \(beeps) of \(seeds.count)")
}

func describe(_ sounds: [DetectedSound], _ timeline: AudioTimeline) -> String {
    sounds.map { String(format: "%.2f(%.0f)", timeline.assetSeconds(of: $0.position), $0.confidence * 100) }
        .joined(separator: " ")
}

/// Feeds the sound in small pieces, as a microphone does.
func reportLive(_ audio: MonoAudio, fullCount: Int) {
    var live = LiveDetector(sampleRate: audio.timeline.sampleRate)
    var last: LiveRun?
    var slowest = Duration.zero, total = Duration.zero
    for start in stride(from: 0, to: audio.samples.count, by: 1_024) {
        let piece = Array(audio.samples[start..<min(start + 1_024, audio.samples.count)])
        let time = ContinuousClock().measure { last = live.append(piece) ?? last }
        slowest = max(slowest, time)
        total += time
    }
    let share = total / .seconds(audio.durationSeconds)
    print("  live: \(last?.shots.count ?? 0) shots (\(fullCount) afterwards), \(percent(share)) of real time, slowest \(slowest)")
}

/// As when the user has said how many shots there were.
func addCounted(_ analysis: SoundAnalysis, _ times: ReferenceTimes, to report: inout DetectionReport) {
    let shots = detector.pickMarkers(from: analysis, settings: .init(shotCount: times.shots.count)).shots
    report.add(
        detected: shots.map { analysis.timeline.assetSeconds(of: $0.position) }, correct: times.shots, tolerance: 0.03
    )
}

func reportRange(_ folder: URL) async throws {
    let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
    var total = DetectionReport()
    let steps = [0, 0.25, 0.5, 0.75, 1]
    let others = steps.flatMap { sensitivity in steps.map { DetectionSettings(sensitivity: sensitivity, echoFilter: $0) } }
    var totals = others.map { _ in DetectionReport() }
    var counted = DetectionReport()
    for file in files where ["mov", "mp4", "m4v", "wav", "m4a"].contains(file.pathExtension.lowercased()) {
        let reference = file.deletingPathExtension().appendingPathExtension("json")
        let times = try? JSONDecoder().decode(ReferenceTimes.self, from: Data(contentsOf: reference))
        guard isDraft || times != nil else { continue }

        let audio = try await AudioFileReader().readAudio(from: file)
        let analysis = detector.analyse(audio)
        let result = detector.pickMarkers(from: analysis, settings: .init())
        let timeline = audio.timeline
        print("\n\(file.lastPathComponent)")
        print("  beep \(result.beep.map { describe([$0], timeline) } ?? "none")")
        if showsCandidates || isDraft {
            print("  shots \(describe(result.shots, timeline))")
            print("  uncertain \(describe(result.uncertainShots, timeline))")
        }
        if showsLive { reportLive(audio, fullCount: result.shots.count) }
        guard let times else { continue }
        let detected = result.shots.map { timeline.assetSeconds(of: $0.position) }
        var report = DetectionReport()
        report.add(detected: detected, correct: times.shots, tolerance: 0.03)
        total.add(detected: detected, correct: times.shots, tolerance: 0.03)
        print("  \(describe(report))")
        addCounted(analysis, times, to: &counted)
        if comparesSettings {
            for (index, settings) in others.enumerated() {
                let shots = detector.pickMarkers(from: analysis, settings: settings).shots
                totals[index].add(
                    detected: shots.map { timeline.assetSeconds(of: $0.position) }, correct: times.shots, tolerance: 0.03
                )
            }
        }
        print("  reference: \(times.source)\(times.isConfirmed ? "" : " (NOT confirmed by a person)")")
        if showsCandidates {
            printCandidates(analysis, correct: times.shots)
        }
    }
    print("\nRange recordings with reference times: \(describe(total))")
    print("The same, when told how many shots there were: \(describe(counted))")
    guard comparesSettings else { return }
    for (settings, report) in zip(others, totals) {
        print("  sensitivity \(percent(settings.sensitivity)), echo filter \(percent(settings.echoFilter)): "
            + "\(report.correctShots) correct, \(report.falseShots) false, \(report.missedShots) missed")
    }
}

print("Synthetic recordings. Good results here do not prove real-world accuracy.")
reportSynthetic(name: "  clean", noisy: false)
reportSynthetic(name: "  noisy", noisy: true)
if let folder {
    try await reportRange(folder)
}
