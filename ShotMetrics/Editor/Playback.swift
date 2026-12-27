import AVFoundation
import Combine
import Observation
import SwiftUI

/// Plays the video and tells the timeline where it is.
@MainActor
@Observable
final class Playback {
    static let speeds: [Float] = [0.25, 0.5, 1]

    /// Seconds into the video. Follows a seek at once, before the picture has caught up.
    private(set) var seconds = 0.0
    private(set) var isPlaying = false
    var speed: Float = 1 {
        didSet { if isPlaying { player.rate = speed } }
    }
    /// Plays this part again and again.
    var loop: ClosedRange<Double>?
    /// Playing stays inside this part.
    var trim: ClosedRange<Double>?

    /// What is drawn on top of the video, and its shape. A new one also redraws a paused picture.
    var composition: AVVideoComposition? {
        didSet { player.currentItem.map(applyComposition) }
    }
    /// The picture is shown over the whole screen instead of in its place.
    var isFullScreen = false
    /// Why there is no picture.
    private(set) var problem: (any Error)?

    let player = AVPlayer()
    private var observer: Any?
    private var endWatcher: Task<Void, Never>?
    private var statusWatcher: AnyCancellable?
    private var isSeeking = false
    private var target = 0.0

    func open(_ video: URL) {
        let item = AVPlayerItem(url: video)
        applyComposition(to: item)
        problem = nil
        statusWatcher = item.publisher(for: \.status).receive(on: DispatchQueue.main).sink { [weak self, weak item] status in
            MainActor.assumeIsolated { if status == .failed { self?.problem = item?.error } }
        }
        player.replaceCurrentItem(with: item)
        // The time updates stop just before the end, so they can't tell that it was reached.
        endWatcher?.cancel()
        endWatcher = Task { [weak self] in
            for await _ in NotificationCenter.default.notifications(named: AVPlayerItem.didPlayToEndTimeNotification, object: item)
                .map({ _ in () }) {
                self?.reachedEnd()
            }
        }
        player.actionAtItemEnd = .pause
        // Often enough for the waveform to move smoothly.
        observer = observer ?? player.addPeriodicTimeObserver(
            forInterval: CMTime(value: 1, timescale: 60), queue: .main
        ) { [weak self] time in
            MainActor.assumeIsolated { self?.moved(to: time.seconds) }
        }
    }

    func close() {
        pause()
        if let observer { player.removeTimeObserver(observer) }
        observer = nil
        endWatcher?.cancel()
        endWatcher = nil
        statusWatcher = nil
    }

    private func applyComposition(to item: AVPlayerItem) {
        // The simulator's player fails with any composition, also the system's own. `VideoPicture` helps out there.
        #if !targetEnvironment(simulator)
        item.videoComposition = composition
        #endif
    }

    func toggle() {
        if isPlaying { pause() } else { play() }
    }

    func play() {
        // Heard also when the phone is set to silent, since the sound is the point.
        try? AVAudioSession.sharedInstance().setCategory(.playback)
        let part = loop ?? trim
        let end = min(part?.upperBound ?? .infinity, player.currentItem?.duration.seconds ?? .infinity)
        if seconds >= end - 0.05 || seconds < (part?.lowerBound ?? 0) { seek(to: part?.lowerBound ?? 0) }
        isPlaying = true
        player.rate = speed
    }

    func pause() {
        isPlaying = false
        player.pause()
    }

    func seek(to newTime: Double) {
        guard newTime.isFinite else { return }
        target = max(0, newTime)
        seconds = target
        // While scrubbing, only the latest place matters. The others are skipped.
        if !isSeeking { seekToTarget() }
    }

    private func seekToTarget() {
        isSeeking = true
        let aim = target
        let time = CMTime(seconds: aim, preferredTimescale: 48_000)
        player.seek(to: time, toleranceBefore: .zero, toleranceAfter: .zero) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                if self.target == aim { self.isSeeking = false } else { self.seekToTarget() }
            }
        }
    }

    private func moved(to time: Double) {
        guard isPlaying, !isSeeking, time.isFinite else { return }
        seconds = time
        if let loop, time >= loop.upperBound {
            seek(to: loop.lowerBound)
        } else if loop == nil, let trim, time >= trim.upperBound {
            pause()
        } else if player.timeControlStatus == .paused {
            // Something else stopped it, such as a phone call.
            isPlaying = false
        }
    }

    private func reachedEnd() {
        guard isPlaying else { return }
        if let loop {
            seek(to: loop.lowerBound)
            // The player has stopped by itself.
            player.rate = speed
        } else {
            isPlaying = false
        }
    }
}
