import Accelerate

/// Finds steady tones, such as the start signal of a shot timer.
struct BeepFinder {
    private let audio: MonoAudio
    private let analyser: SpectrumAnalyser
    /// Samples between two measurements, 5 ms apart.
    private let step: Int

    /// Timers sound at about 1.5 to 4 kHz. Lower tones are mostly voices and the ringing of a hall.
    private static let tones = (low: 1_400.0, high: 5_000.0)
    private static let shortestBeep = 0.15
    /// The share of the sound that must be in a single tone, to start a beep and to continue one.
    private static let purityToStart: Float = 0.6
    private static let purityToContinue: Float = 0.5
    /// How many measurements in a row may fail inside a beep.
    private static let allowedGap = 4

    init(audio: MonoAudio) {
        self.audio = audio
        analyser = SpectrumAnalyser(seconds: 0.0213, sampleRate: audio.timeline.sampleRate)
        step = max(1, audio.timeline.sampleRate / 200)
    }

    /// Best first.
    func candidates() -> [BeepCandidate] {
        let tones = measureTones()
        var candidates: [BeepCandidate] = []
        var frame = 0
        while frame < tones.count {
            guard tones[frame].purity >= Self.purityToStart else {
                frame += 1
                continue
            }
            let last = endOfTone(startingAt: frame, in: tones)
            if let candidate = candidate(for: tones[frame...last], firstFrame: frame) {
                candidates.append(candidate)
            }
            frame = last + 1
        }
        return Self.ranked(candidates)
    }

    /// The most likely first. Of signals that are about equally clear, the earliest one started the run. A later one
    /// is the par time, or the next shooter's start.
    private static func ranked(_ candidates: [BeepCandidate]) -> [BeepCandidate] {
        var ranked = candidates.sorted { $0.confidence > $1.confidence }
        guard let clearest = ranked.first?.confidence else { return [] }
        let start = ranked.indices
            .filter { ranked[$0].confidence >= clearest - 0.15 }
            .min { ranked[$0].position < ranked[$1].position }
        if let start {
            ranked.insert(ranked.remove(at: start), at: 0)
        }
        return ranked
    }

    private struct Tone {
        let bin: Int
        let purity: Float
    }

    private func measureTones() -> [Tone] {
        // Tones up to about 1 kHz are included in the comparison, so that a voice doesn't look like a pure tone.
        // Sound of low quality can't hold the highest tones, but most timers are below them.
        let highest = min(Self.tones.high, Double(audio.timeline.sampleRate) / 2)
        guard let compared = analyser.bins(from: 1_000, to: highest),
              let allowed = analyser.bins(from: Self.tones.low, to: highest) else { return [] }
        var powers = [Float](repeating: 0, count: analyser.windowLength / 2)
        return stride(from: 0, to: audio.samples.count, by: step).map { start in
            analyser.powers(of: audio.samples, from: start, into: &powers)
            let (strongest, _) = vDSP.indexOfMaximum(powers[allowed])
            let bin = allowed.lowerBound + Int(strongest)
            let around = max(compared.lowerBound, bin - 2)..<min(compared.upperBound, bin + 3)
            // The small constant keeps silence from looking like a pure tone.
            return Tone(bin: bin, purity: vDSP.sum(powers[around]) / (vDSP.sum(powers[compared]) + 1e-6))
        }
    }

    private func endOfTone(startingAt first: Int, in tones: [Tone]) -> Int {
        var last = first
        var frame = first + 1
        while frame < tones.count, frame - last <= Self.allowedGap {
            // A voice glides. A timer stays on its tone.
            if tones[frame].purity >= Self.purityToContinue, abs(tones[frame].bin - tones[first].bin) <= 1 {
                last = frame
            }
            frame += 1
        }
        return last
    }

    private func candidate(for tones: ArraySlice<Tone>, firstFrame: Int) -> BeepCandidate? {
        let duration = Double(tones.count * step) / Double(audio.timeline.sampleRate)
        guard duration >= Self.shortestBeep else { return nil }
        let bins = tones.map(\.bin).sorted()
        let frequency = Double(bins[bins.count / 2]) * analyser.binWidth
        let purity = Double(tones.map(\.purity).reduce(0, +)) / Double(tones.count)
        // Half a second counts as a full-length beep. Longer doesn't make it more likely.
        let confidence = min(1, purity) * min(1, duration / 0.5)
        return BeepCandidate(
            position: audio.position(exactStart(of: frequency, near: firstFrame * step)),
            durationSeconds: duration, frequency: frequency, confidence: confidence
        )
    }

    /// The sample where the tone reaches half its full strength.
    private func exactStart(of frequency: Double, near start: Int) -> Int {
        let rate = Double(audio.timeline.sampleRate)
        let first = max(0, start - Int(0.06 * rate))
        let end = min(audio.samples.count, start + Int(0.15 * rate))
        let averaging = max(1, Int(0.004 * rate))
        guard end - first > averaging * 2 else { return start }

        // Multiplying by the tone itself and averaging leaves only how strong that tone is at each moment.
        var cosines = [0.0], sines = [0.0]
        for index in first..<end {
            let phase = 2 * Double.pi * frequency * Double(index - first) / rate
            cosines.append(cosines[cosines.count - 1] + Double(audio.samples[index]) * cos(phase))
            sines.append(sines[sines.count - 1] + Double(audio.samples[index]) * sin(phase))
        }
        let strengths = (0...(end - first - averaging)).map {
            hypot(cosines[$0 + averaging] - cosines[$0], sines[$0 + averaging] - sines[$0])
        }
        let sorted = strengths.sorted()
        // At least the last third of the stretch is inside the beep, which gives its full strength.
        let fullStrength = sorted[sorted.count * 5 / 6]
        let inside = strengths.count * 5 / 6
        let lastWeak = strengths[...inside].lastIndex { $0 < fullStrength / 2 } ?? 0
        return first + lastWeak + averaging / 2
    }
}
