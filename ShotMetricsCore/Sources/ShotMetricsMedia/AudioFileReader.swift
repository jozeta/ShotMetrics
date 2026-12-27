import AVFoundation
import ShotMetricsCore

/// Reads the sound of a video or audio file, placed exactly on the file's own timeline.
public struct AudioFileReader: Sendable {
    public enum ReadingError: Error, Equatable {
        /// Not a video or audio file, or one that is damaged or protected.
        case unreadable
        case noSound
        /// The whole recording is held in memory, so there is a limit.
        case tooLong(maximumSeconds: Double)
    }

    /// 20 minutes, far more than any run.
    public static let defaultMaximumSeconds: Double = 20 * 60

    private let maximumSeconds: Double

    public init(maximumSeconds: Double = defaultMaximumSeconds) {
        self.maximumSeconds = maximumSeconds
    }

    public func readAudio(from url: URL) async throws -> MonoAudio {
        let asset = AVURLAsset(url: url, options: [AVURLAssetPreferPreciseDurationAndTimingKey: true])
        let track: AVAssetTrack
        let format: AudioStreamBasicDescription
        do {
            guard let firstTrack = try await asset.loadTracks(withMediaType: .audio).first else {
                throw ReadingError.noSound
            }
            guard let description = try await firstTrack.load(.formatDescriptions).first?.audioStreamBasicDescription else {
                throw ReadingError.unreadable
            }
            let duration = try await firstTrack.load(.timeRange).duration.seconds
            guard duration <= maximumSeconds else { throw ReadingError.tooLong(maximumSeconds: maximumSeconds) }
            track = firstTrack
            format = description
        } catch let error as ReadingError {
            throw error
        } catch is CancellationError {
            throw CancellationError()
        } catch {
            throw ReadingError.unreadable
        }
        // The rate and channel count come from the file, so they can be anything.
        guard (8_000...768_000).contains(format.mSampleRate), (1...64).contains(format.mChannelsPerFrame) else {
            throw ReadingError.unreadable
        }
        return try decode(
            track, of: asset, sampleRate: Int(format.mSampleRate), channels: Int(format.mChannelsPerFrame)
        )
    }

    private func decode(_ track: AVAssetTrack, of asset: AVAsset, sampleRate: Int, channels: Int) throws -> MonoAudio {
        guard let reader = try? AVAssetReader(asset: asset) else { throw ReadingError.unreadable }
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: sampleRate, AVNumberOfChannelsKey: channels,
            AVLinearPCMBitDepthKey: 32, AVLinearPCMIsFloatKey: true, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        output.alwaysCopiesSampleData = false
        guard reader.canAdd(output) else { throw ReadingError.unreadable }
        reader.add(output)
        guard reader.startReading() else { throw ReadingError.unreadable }

        var samples: [Float] = []
        var trackStart: Double?
        while let buffer = output.copyNextSampleBuffer() {
            try Task.checkCancellation()
            // The output time already accounts for padding that the compression added at the start.
            let time = buffer.outputPresentationTimeStamp.seconds
            guard buffer.numSamples > 0, time.isFinite else { continue }
            let start = trackStart ?? time
            trackStart = start

            // A gap in the sound becomes silence and an overlap is dropped, so later sounds stay in place.
            let expected = Int(((time - start) * Double(sampleRate)).rounded())
            guard expected <= Int(maximumSeconds * Double(sampleRate)) else {
                throw ReadingError.tooLong(maximumSeconds: maximumSeconds)
            }
            if expected > samples.count {
                samples.append(contentsOf: repeatElement(0, count: expected - samples.count))
            }
            let mono = try Self.mixToMono(buffer, channels: channels)
            samples.append(contentsOf: mono.dropFirst(samples.count - expected))
        }
        guard reader.status == .completed else { throw ReadingError.unreadable }
        guard let trackStart, !samples.isEmpty else { throw ReadingError.noSound }
        return MonoAudio(
            samples: samples, timeline: AudioTimeline(sampleRate: sampleRate, trackStartSeconds: trackStart)
        )
    }

    private static func mixToMono(_ buffer: CMSampleBuffer, channels: Int) throws -> [Float] {
        guard let block = buffer.dataBuffer else { throw ReadingError.unreadable }
        let bytes = try block.dataBytes()
        return bytes.withUnsafeBytes { raw in
            let values = raw.bindMemory(to: Float.self)
            let frames = values.count / channels
            guard channels > 1 else { return Array(values) }
            return (0..<frames).map { frame in
                var sum: Float = 0
                for channel in 0..<channels {
                    sum += values[frame * channels + channel]
                }
                return sum / Float(channels)
            }
        }
    }
}
