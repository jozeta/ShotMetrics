/// Decides which candidates are shots, by comparing them with the clearest shots in the same recording.
///
/// The numbers below were chosen with real recordings, some from a phone and some from an action camera that
/// evens out the volume. Change them only with `shotmetrics-report` at hand.
struct ShotPicker {
    let analysis: SoundAnalysis
    let settings: DetectionSettings
    let fastestSplit: Double

    func pick(startingAt chosenBeep: AudioPosition?, ignoring dismissed: [AudioPosition], keeping kept: [Marker]) -> DetectionResult {
        let found = analysis.beepCandidates.map { DetectedSound(position: $0.position, confidence: $0.confidence) }
        let runStart = startOfRun(after: chosenBeep)

        let candidates = analysis.shotCandidates.filter { candidate in
            runStart.map { candidate.position > $0 } ?? true
        }
        // Deleted sounds are still part of the comparison, but no longer compete with the others.
        let judged = judge(candidates).filter { sound in
            !dismissed.contains { $0.isWithin(AudioPosition.sameSoundSeconds, of: sound.position) }
        }
        // At 0.5 a sound needs a confidence of 0.5.
        let limit = 0.95 - 0.9 * min(max(settings.sensitivity, 0), 1)
        let usual = withoutTooFastSplits(judged.filter { $0.confidence >= limit })
        // A shot before the beep has no time, and isn't one of those the user has counted. The same rule as in `RunTiming`.
        let beep = chosenBeep ?? found.first?.position
        let own = kept.count { shot in beep.map { shot.position > $0 } ?? true }
        let shots = settings.shotCount.map { count in
            mostLikely(DetectionSettings.possible(count) - own, usual: usual, of: judged, besides: kept)
        } ?? usual
        let counted = Set(shots.map(\.position))
        return DetectionResult(
            beep: found.first,
            otherBeeps: Array(found.dropFirst()),
            shots: shots,
            uncertainShots: judged.filter { !counted.contains($0.position) && $0.confidence >= limit * 0.3 }
        )
    }

    /// Less like a shot than this, a sound isn't added, however many are missing.
    private static let leastConfidence = 0.1

    /// Starts with what is found without a count, so that saying the same number changes nothing. The least likely of them go, or the
    /// most likely of the others are added. Asking for one more therefore never takes away another.
    /// - Returns: the shots to add to those that are kept, which can be too few.
    private func mostLikely(
        _ count: Int, usual: [DetectedSound], of sounds: [DetectedSound], besides kept: [Marker]
    ) -> [DetectedSound] {
        guard count > 0 else { return [] }
        // Where a kept shot is now, and the sound that it was found at.
        let taken = kept.flatMap { [$0.position, $0.detectedPosition].compactMap(\.self) }
        func isFree(_ sound: DetectedSound) -> Bool {
            !taken.contains { $0.isWithin(AudioPosition.sameSoundSeconds, of: sound.position) }
        }
        /// A shot also stands for the louder noise right after it.
        func likelihood(_ shot: DetectedSound) -> Double {
            sounds.filter { $0.position > shot.position && isTooFast(shot.position, $0.position) && isFree($0) }
                .map(\.confidence).reduce(shot.confidence, max)
        }
        // Several can be equally likely. Then the first ones count.
        var found = usual.filter(isFree)
            .map { (shot: $0, likelihood: likelihood($0)) }
            .sorted { ($1.likelihood, $0.shot.position) < ($0.likelihood, $1.shot.position) }
            .prefix(count).map(\.shot)
        let possible = sounds.filter { $0.confidence >= Self.leastConfidence }
        /// What comes right after a kept shot is a noise it caused. What comes right before it is the shot itself, unless the kept one
        /// has a sound of its own.
        func belongsToKept(_ sound: DetectedSound) -> Bool {
            kept.map(\.position).contains { shot in
                isTooFast(shot, sound.position) && (sound.position > shot || !possible.contains {
                    $0.position.isWithin(AudioPosition.sameSoundSeconds, of: shot)
                })
            }
        }
        var left = possible.filter { sound in
            isFree(sound) && !belongsToKept(sound) && !usual.contains { isTooFast($0.position, sound.position) }
        }
        while found.count < count, let best = left.max(by: { ($0.confidence, $1.position) < ($1.confidence, $0.position) }) {
            // A shot comes before the noises it causes, so an earlier sound that is almost as likely is the shot.
            let shot = left.first { sound in
                sound.position < best.position && isTooFast(sound.position, best.position)
                    && sound.confidence >= best.confidence * 0.75
            } ?? best
            found.append(shot)
            left.removeAll { isTooFast($0.position, shot.position) }
        }
        return found.sorted { $0.position < $1.position }
    }

    private func isTooFast(_ one: AudioPosition, _ other: AudioPosition) -> Bool {
        abs(Self.seconds(from: one, to: other)) < fastestSplit
    }

    /// Leaves out sounds that follow the last counted shot too closely. The first of them counts, because a shot comes
    /// before the noises it causes, unless the second one is clearly more like a shot.
    private func withoutTooFastSplits(_ sounds: [DetectedSound]) -> [DetectedSound] {
        var kept: [DetectedSound] = []
        for sound in sounds {
            if let last = kept.last, Self.seconds(from: last.position, to: sound.position) < fastestSplit {
                if sound.confidence > last.confidence + 0.25 {
                    kept[kept.count - 1] = sound
                }
                continue
            }
            kept.append(sound)
        }
        return kept
    }

    /// The beep's own start and end are sudden sounds too, so the run starts when the beep has ended.
    private func startOfRun(after chosenBeep: AudioPosition?) -> AudioPosition? {
        let beep = chosenBeep.map { chosen in
            analysis.beepCandidates.first { $0.position.isWithin(0.05, of: chosen) }
        } ?? analysis.beepCandidates.first
        if let beep {
            return Self.move(beep.position, bySeconds: beep.durationSeconds + 0.03)
        }
        // Placed by hand where no tone was found, so its length is unknown.
        return chosenBeep.map { Self.move($0, bySeconds: 0.1) }
    }

    private func judge(_ candidates: [ShotCandidate]) -> [DetectedSound] {
        guard let typical = TypicalShot(of: candidates) else { return [] }
        return candidates.enumerated().map { index, candidate in
            var confidence = typical.likeness(of: candidate)
            if isEcho(candidate, after: candidates[..<index], typical: typical) {
                confidence *= 0.2
            }
            return DetectedSound(position: candidate.position, confidence: Double(confidence))
        }
    }

    /// A much duller sound shortly after a clear shot. Two quick shots are about equally loud, so they stay.
    private func isEcho(
        _ candidate: ShotCandidate, after earlier: ArraySlice<ShotCandidate>, typical: TypicalShot
    ) -> Bool {
        let filter = min(max(settings.echoFilter, 0), 1)
        guard filter > 0 else { return false }
        let window = 0.6 * filter
        let allowedDrop = Float(20 - 16 * filter)
        return earlier.reversed()
            .prefix { Self.seconds(from: $0.position, to: candidate.position) <= window }
            .contains { $0.brightness - candidate.brightness > allowedDrop && typical.likeness(of: $0) >= 0.3 }
    }

    private static func seconds(from start: AudioPosition, to end: AudioPosition) -> Double {
        Double(end.sampleIndex - start.sampleIndex) / Double(start.sampleRate)
    }

    private static func move(_ position: AudioPosition, bySeconds seconds: Double) -> AudioPosition {
        let samples = Int64(seconds * Double(position.sampleRate))
        return AudioPosition(sampleIndex: position.sampleIndex + samples, sampleRate: position.sampleRate)
    }
}

/// How a clear shot sounds in one recording. It differs with the distance, the hall and the microphone.
private struct TypicalShot {
    private let brightness: Float
    private let boom: Float
    private let ringingLevel: Float
    private let echo: [Float]
    /// How much weaker than typical, in decibels, a shot's echo can be. At this point the confidence is one half.
    private let allowedMissingEcho: Float

    /// `nil` when nothing in the recording resembles a shot.
    init?(of candidates: [ShotCandidate]) {
        let clear = candidates.filter { $0.sharpness >= 15 && $0.ringing >= 5 }
        guard !clear.isEmpty else { return nil }
        // Slightly above the middle, so that quieter shots from the next bay don't set the standard.
        brightness = Self.upperMiddle(clear.map(\.brightness))
        boom = Self.upperMiddle(clear.map(\.boom))
        ringingLevel = Self.upperMiddle(clear.map(\.ringingLevel))
        let echo = (clear.first?.echo ?? []).indices.map { band in
            let levels = clear.map { $0.echo[band] }.sorted()
            return levels[levels.count / 2]
        }
        self.echo = echo
        // A phone keeps shots and other noises far apart, but lets the shots differ in level. A camera that evens
        // out the volume does the opposite. So the limit follows how far below a shot the other noises are.
        let noises = candidates.filter { $0.sharpness < 15 || $0.ringing < 5 }
        let missing = noises.map { Self.missingEcho(of: $0, comparedWith: echo) }.sorted()
        // With hardly any noises there is nothing to measure, and also little that could be mistaken for a shot.
        allowedMissingEcho = missing.count < 5 ? 6 : min(max(0.25 * missing[missing.count * 3 / 4], 2.5), 6)
    }

    /// 0 to 1. Every property has to fit, so the weakest one decides.
    func likeness(of candidate: ShotCandidate) -> Float {
        // An overloaded microphone leaves little room to jump while an earlier shot rings. A sound as bright as a
        // typical shot therefore needs a smaller jump.
        let fullyBright = Self.ramp(candidate.brightness, from: brightness - 5, to: brightness - 1)
        let isSudden = Self.ramp(candidate.sharpness, from: 7 - 3 * fullyBright, to: 17 - 7 * fullyBright)
        // The second of two quick shots starts while the first still rings, so it adds little. Its ringing is then as
        // loud as that of any other shot.
        let ringsOn = max(
            Self.ramp(candidate.ringing, from: 0, to: 8),
            Self.ramp(candidate.ringingLevel, from: ringingLevel - 9, to: ringingLevel - 3)
        )
        // The first shot after a pause can start less bright, but then it rises far above what was there before.
        let standsOut = Self.ramp(candidate.boomRise, from: 8, to: 18)
        let allowedDrop = 4 + 8 * standsOut
        let isBright = Self.ramp(
            candidate.brightness, from: brightness - allowedDrop - 10, to: brightness - allowedDrop
        )
        let isHeavy = max(Self.ramp(candidate.boom, from: boom - 16, to: boom - 6), standsOut)
        // Every shot sets off much the same echo in the same place.
        let missing = Self.missingEcho(of: candidate, comparedWith: echo)
        let fillsThePlace = Self.ramp(-missing, from: -1.5 * allowedMissingEcho, to: -0.5 * allowedMissingEcho)
        return min(isSudden, ringsOn, isBright, isHeavy, fillsThePlace)
    }

    /// How much weaker the echo is than a typical shot's, on average over the bands. A stronger echo is no reason
    /// for doubt, since an earlier shot may still be ringing.
    private static func missingEcho(of candidate: ShotCandidate, comparedWith echo: [Float]) -> Float {
        guard !echo.isEmpty else { return 0 }
        let missing = zip(echo, candidate.echo).map { max(0, $0 - $1) }
        return missing.reduce(0, +) / Float(echo.count)
    }

    private static func upperMiddle(_ values: [Float]) -> Float {
        let sorted = values.sorted()
        return sorted[(sorted.count - 1) * 2 / 3]
    }

    /// 0 up to `low`, 1 from `high`, and evenly in between.
    private static func ramp(_ value: Float, from low: Float, to high: Float) -> Float {
        min(max((value - low) / (high - low), 0), 1)
    }
}
