import AVFoundation
import Foundation
import Observation
import ShotMetricsCore

// MARK: - What is shown

extension EditorModel {
    /// Shots that can't be timed, because there is no beep or because they came before it.
    var shotsWithoutTime: [Shot] {
        Self.shotsWithoutTime(in: document.markers)
    }

    /// Sounds that may be shots, and shots that have no time.
    var soundsToCheck: Int { document.markers.suggestions.count + shotsWithoutTime.count }

    static func shotsWithoutTime(in track: MarkerTrack) -> [Shot] {
        guard let timing = RunTiming(track) else { return track.shots }
        let early = Set(timing.shotsBeforeBeep)
        return track.shots.filter { early.contains($0.id) }
    }

    /// Other tones that could be the start signal.
    var otherBeeps: [BeepCandidate] {
        analysis?.beepCandidates.filter { $0.position != document.markers.beep?.position } ?? []
    }

    /// Marked in the timeline while the user looks for the right beep, because a steady tone hardly shows in the waveform.
    var beepsToShow: [BeepCandidate] {
        selection == .beep ? Array(otherBeeps.prefix(5)) : []
    }

    var scoreSummary: ScoreSummary { document.score(in: division) }

    var selectedSeconds: Double? {
        selection.flatMap(document.markers.position(of:)).map(seconds(of:))
    }

    /// Decide the scale of the waveform.
    var shotSeconds: [Double] { document.markers.shots.map { seconds(of: $0.marker.position) } }

    /// What to play when a shot is selected. The beep has none, since that is where the user starts to watch the run.
    func clip(_ around: PlayAround) -> Playback.Clip? {
        guard let selection, selection != .beep, let shot = selectedSeconds else { return nil }
        // A shot that is trimmed away can still be checked.
        let video = shownRange.contains(shot) ? shownRange : 0...max(duration, 0)
        return around.range(around: shot, in: video).map { Playback.Clip(range: $0, repeats: around.repeats) }
    }

    func shot(_ id: Shot.ID) -> Shot? {
        document.markers.shots.first { $0.id == id }
    }

    /// Seconds into the video.
    func seconds(of position: AudioPosition) -> Double {
        document.audio?.assetSeconds(of: position) ?? 0
    }

    func position(atSeconds seconds: Double) -> AudioPosition? {
        document.audio.map { insideVideo($0.position(atAssetSeconds: seconds)) }
    }

    func insideVideo(_ position: AudioPosition) -> AudioPosition {
        // The picture can start before the sound does.
        let start = AudioPosition(sampleIndex: 0, sampleRate: position.sampleRate)
        guard duration > 0, let end = document.audio?.position(atAssetSeconds: duration) else { return max(position, start) }
        return max(min(position, end), start)
    }

    /// What a timer's times would do to the shots. A long video has many sounds to try, so it is worked out in the background.
    func match(timerText: String) async -> Result<TimerMatch, TimerProblem> {
        let end = duration > 0 ? document.audio?.position(atAssetSeconds: duration) : nil
        // The timer decides how many there were.
        var settings = settings
        settings.shotCount = nil
        let (track, analysis, usual, detector) = (document.markers, analysis, settings, detector)
        return await Task.detached(priority: .userInitiated) {
            Self.match(timerText, to: track, end: end) {
                // In the whole video, also before the beep, where nothing counts as a shot.
                analysis.map {
                    let start = AudioPosition(sampleIndex: 0, sampleRate: $0.timeline.sampleRate)
                    return detector.pickMarkers(from: $0, settings: usual, startingAt: start)
                }
            }
        }.value
    }

    private nonisolated static func match(
        _ text: String, to track: MarkerTrack, end: AudioPosition?, sounds: () -> DetectionResult?
    ) -> Result<TimerMatch, TimerProblem> {
        do {
            let times = try TimerTimes(text: text), found = sounds()
            do {
                return .success(try TimerMatch(
                    times, to: track, otherSounds: found?.shots.map(\.position) ?? [],
                    uncertainSounds: found?.uncertainShots.map(\.position) ?? [], end: end
                ))
            } catch { return .failure(.match(error)) }
        } catch { return .failure(.text(error)) }
    }

    /// Only the first time for each run is counted.
    /// - Returns: what it takes, when nothing was changed.
    func apply(_ match: TimerMatch, with pro: ProStore) -> ProReason? {
        if document.hasTimerTimes != true, !hasCountedTimer {
            guard pro.entitlements.allowsOneMore(.timerRuns) else { return .limit(.timerRuns) }
            pro.count(.timerRuns)
            hasCountedTimer = true
        }
        apply(match)
        return nil
    }

    /// The next or previous marker, seen from the playhead.
    /// - Parameter playedAround: the video was played around the selected marker, so the playhead has gone past others.
    func step(forward: Bool, fromSeconds playhead: Double, playedAround: Bool = false) -> MarkerReference? {
        // The player doesn't stop exactly where it was told to, so close to the selected marker counts as on it.
        let isOnSelection = selectedSeconds.map { playedAround || abs($0 - playhead) < 0.02 } ?? false
        let start = isOnSelection ? selection.flatMap(document.markers.position(of:)) : position(atSeconds: playhead)
        guard let start else { return nil }
        return forward ? document.markers.marker(after: start) : document.markers.marker(before: start)
    }

    /// Where a marker lands when it is let go.
    func target(for marker: MarkerReference, near position: AudioPosition, within seconds: Double) -> AudioPosition {
        guard snaps, let analysis else { return position }
        // A sound that already is another shot can't be this one too.
        let sounds = marker == .beep ? analysis.beepCandidates.map(\.position) : analysis.shotCandidates.map(\.position).filter {
            guard let taken = document.markers.shot(at: $0) else { return true }
            return marker == .shot(taken)
        }
        return position.snapped(to: sounds, within: seconds)
    }

}
