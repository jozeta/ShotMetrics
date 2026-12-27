import Foundation

/// A timer's times laid over the shots of a recording. Worked out before anything is changed, so that the user can see what
/// will happen.
public struct TimerMatch: Hashable, Sendable {
    public enum Problem: Error, Hashable, Sendable {
        /// There is no beep, and too few sounds that fit to tell where it was.
        case noPlace
        case videoIsTooShort
    }

    /// How far a sound can be from its time. The timer and the recording agree within a hundredth or two. More than this
    /// means that the beep is wrong, and less than half of the fastest splits can't mix up two shots.
    static let tolerance = 0.05

    /// The markers with exactly the timer's times.
    public let track: MarkerTrack
    /// Shots that had a sound where the timer has a time. They keep their score.
    public let matched: Int
    public let added: Int
    /// How many of the times have a sound, also one that didn't count as a shot before.
    public let heard: Int
    public let removed: Int
    public let removedScored: Int
    /// Uncertain sounds that turned out not to be shots.
    public let ignoredSounds: Int
    public let movesBeep: Bool

    /// - Parameter otherSounds: that could be shots, also those that aren't in the track. They help to find the beep.
    /// - Parameter uncertainSounds: less like shots. Those that the timer doesn't know don't come back later.
    /// - Parameter end: the end of the video, which every shot has to be before.
    public init(
        _ timer: TimerTimes, to track: MarkerTrack, otherSounds: [AudioPosition] = [], uncertainSounds: [AudioPosition] = [],
        end: AudioPosition?
    ) throws(Problem) {
        let times = timer.times.map(\.seconds), sounds = track.shots.map { Self.seconds($0.marker.position) }
        let rate = (track.shots.first?.marker.position ?? otherSounds.first)?.sampleRate
        let all = Set(sounds + otherSounds.map(Self.seconds)).sorted()
        guard let last = times.last,
              let beep = Self.beep(of: track, times: times, sounds: sounds, all: all, rate: rate) else { throw .noPlace }
        let places = timer.times.compactMap { Self.position($0, after: beep) }
        guard places.count == times.count else { throw .noPlace }
        if let end, Self.seconds(beep) + last > Self.seconds(end) { throw .videoIsTooShort }

        let start = Self.seconds(beep)
        let pairs = Self.closestPairs(times.map { $0 + start }, sounds)
        var new = track
        // Placed by the user from now on, also when it stays where it is.
        new.setBeep(at: beep)
        let kept = Set(pairs.map(\.sound))
        for (index, shot) in track.shots.enumerated() where !kept.contains(index) { new.removeShot(shot.id) }
        for pair in pairs { new.moveShot(track.shots[pair.sound].id, to: places[pair.time]) }
        let known = Set(pairs.map(\.time))
        for (index, place) in places.enumerated() where !known.contains(index) { new.addShot(at: place) }
        // The timer has told how many shots there were, so nothing is uncertain any more.
        ignoredSounds = new.suggestions.count
        for sound in new.suggestions { new.dismissSuggestion(sound.id) }
        // Nor do the sounds that weren't in the track, for example before the old beep. Detection runs again after most edits.
        let used = new.shots.compactMap(\.marker.detectedPosition)
        // Outside this run they stay, since the video can have another one.
        let runEnd = max(start + last + 0.1, track.beep.map { Self.seconds($0.position) } ?? 0)
        new.dismissedDetections += (otherSounds + uncertainSounds).filter { sound in
            (start...max(start, runEnd)).contains(Self.seconds(sound))
                && !(used + new.dismissedDetections).contains { $0.isWithin(AudioPosition.sameSoundSeconds, of: sound) }
        }

        self.track = new
        matched = pairs.count
        added = times.count - pairs.count
        heard = Self.closestPairs(times.map { $0 + start }, all).count
        let lost = track.shots.enumerated().filter { !kept.contains($0.offset) }
        removed = lost.count
        removedScored = lost.count { $0.element.score != nil }
        movesBeep = beep != track.beep?.position
    }

    // MARK: Finding the beep

    private static func beep(of track: MarkerTrack, times: [Double], sounds: [Double], all: [Double], rate: Int?) -> AudioPosition? {
        let current = track.beep?.position
        let found = beep(now: current, times: times, sounds: sounds, rate: rate)
        // A beep that was found too late has no shots before it, only sounds. But among many sounds some fit by chance, so
        // they are only asked when most of the times have none.
        guard all.count > sounds.count, times.count > 1,
              found.map({ fit(times, all, from: seconds($0)).count * 2 < times.count }) ?? true,
              let other = beep(now: found, times: times, sounds: all, rate: rate),
              fit(times, all, from: seconds(other)).count * 2 >= times.count else { return found }
        return other
    }

    /// The beep stays unless more shots fit another one. Then it is where the most shots fit, with the smallest error.
    private static func beep(now current: AudioPosition?, times: [Double], sounds: [Double], rate: Int?) -> AudioPosition? {
        // Every sound could belong to every time. To the millisecond, since many of them give the same place.
        let places = Set(sounds.flatMap { sound in times.map { ((sound - $0) * 1_000).rounded() } }).filter { $0 >= 0 }
        let best = places.map { place in (start: place / 1_000, fit: fit(times, sounds, from: place / 1_000)) }.min {
            ($1.fit.count, $0.fit.error, $0.start) < ($0.fit.count, $1.fit.error, $1.start)
        }
        guard let best else { return current }
        if let current {
            // Any single shot fits some beep, which says nothing.
            guard best.fit.count > max(1, fit(times, sounds, from: seconds(current)).count) else { return current }
        } else {
            guard best.fit.count >= min(2, times.count) else { return nil }
        }
        // It was placed by one of the shots. Now all of them have a say.
        let pairs = closestPairs(times.map { $0 + best.start }, sounds)
        let error = pairs.reduce(0) { $0 + sounds[$1.sound] - times[$1.time] - best.start } / Double(max(1, pairs.count))
        let average = max(0, best.start + error)
        // But not when it leaves one of them out.
        let start = fit(times, sounds, from: average).count < best.fit.count ? best.start : average
        guard let rate, let index = Int64(exactly: (start * Double(rate)).rounded()) else { return nil }
        return AudioPosition(sampleIndex: index, sampleRate: rate)
    }

    /// How many shots a beep at `start` would give the right time. Quick, because it is asked about many places.
    private static func fit(_ times: [Double], _ sounds: [Double], from start: Double) -> (count: Int, error: Double) {
        var sound = 0, count = 0, error = 0.0
        for time in times {
            while sound < sounds.count, sounds[sound] < time + start - tolerance { sound += 1 }
            guard sound < sounds.count else { break }
            let distance = abs(sounds[sound] - time - start)
            guard distance <= tolerance else { continue }
            count += 1
            error += distance
            sound += 1
        }
        return (count, error)
    }

    // MARK: Pairing

    /// As many pairs as possible, in order and each sound once. Of those, the ones with the smallest error.
    private static func closestPairs(_ times: [Double], _ sounds: [Double]) -> [(time: Int, sound: Int)] {
        // Best result for the first times and sounds, one row per time.
        var best = [[(count: Int, error: Double)]](
            repeating: Array(repeating: (0, 0), count: sounds.count + 1), count: times.count + 1
        )
        func isBetter(_ left: (count: Int, error: Double), _ right: (count: Int, error: Double)) -> Bool {
            left.count != right.count ? left.count > right.count : left.error < right.error
        }
        func paired(_ time: Int, _ sound: Int) -> (count: Int, error: Double)? {
            let distance = abs(times[time - 1] - sounds[sound - 1])
            guard distance <= tolerance else { return nil }
            let before = best[time - 1][sound - 1]
            return (before.count + 1, before.error + distance)
        }
        func skipped(_ time: Int, _ sound: Int) -> (count: Int, error: Double) {
            isBetter(best[time - 1][sound], best[time][sound - 1]) ? best[time - 1][sound] : best[time][sound - 1]
        }
        for time in times.indices.map({ $0 + 1 }) {
            for sound in sounds.indices.map({ $0 + 1 }) {
                let without = skipped(time, sound)
                best[time][sound] = paired(time, sound).flatMap { isBetter($0, without) ? $0 : nil } ?? without
            }
        }
        // Back through the table, to see which pairs led to the best result.
        var pairs: [(time: Int, sound: Int)] = [], time = times.count, sound = sounds.count
        while time > 0, sound > 0 {
            if let pair = paired(time, sound), isBetter(pair, skipped(time, sound)) {
                pairs.append((time - 1, sound - 1))
                time -= 1
                sound -= 1
            } else if isBetter(best[time - 1][sound], best[time][sound - 1]) {
                time -= 1
            } else {
                sound -= 1
            }
        }
        return pairs.reversed()
    }

    // MARK: Positions

    private static func seconds(_ position: AudioPosition) -> Double {
        Double(position.sampleIndex) / Double(position.sampleRate)
    }

    /// Whole-number arithmetic, so that the time is shown as exactly the same hundredths.
    private static func position(_ time: DisplayTime, after beep: AudioPosition) -> AudioPosition? {
        let samples = (Int64(time.hundredths) * Int64(beep.sampleRate) + 50) / 100
        let (index, isTooLarge) = beep.sampleIndex.addingReportingOverflow(samples)
        return isTooLarge ? nil : AudioPosition(sampleIndex: index, sampleRate: beep.sampleRate)
    }
}
