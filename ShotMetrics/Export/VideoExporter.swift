import AVFoundation
import ShotMetricsCore
import ShotMetricsMedia

/// Writes the finished video to a new file. The recording is only read.
struct VideoExporter: Sendable {
    enum Problem: Error, Equatable {
        case diskFull
        case failed(String)
    }

    let source: VideoSource
    /// The part of the recording to export, in seconds.
    let range: ClosedRange<Double>
    let settings: ExportSettings
    let layout: FrameLayout
    let painting: OverlayPainting?

    var estimatedBytes: Int64 {
        settings.estimatedBytes(
            seconds: range.upperBound - range.lowerBound, layout: layout, framesPerSecond: source.framesPerSecond
        )
    }

    /// - Parameter progress: from 0 to 1.
    func write(to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        do {
            try await withTaskExecutorPreference(WaitingQueue()) { try await copy(to: destination, progress: progress) }
        } catch {
            // Half a video is of no use to anyone.
            try? FileManager.default.removeItem(at: destination)
            throw error is CancellationError || Task.isCancelled ? CancellationError() : Self.problem(error)
        }
    }

    static func problem(_ error: any Error) -> any Error {
        var next: NSError? = error as NSError
        // The reason is often wrapped in a general error.
        while let current = next {
            let isFull = (current.domain == AVFoundationErrorDomain && current.code == AVError.diskFull.rawValue)
                || (current.domain == NSPOSIXErrorDomain && current.code == Int(ENOSPC))
                || (current.domain == NSCocoaErrorDomain && current.code == CocoaError.fileWriteOutOfSpace.rawValue)
            if isFull { return Problem.diskFull }
            next = current.userInfo[NSUnderlyingErrorKey] as? NSError
        }
        return error is Problem ? error : Problem.failed(error.localizedDescription)
    }

    // MARK: Reading and writing

    private func copy(to destination: URL, progress: @escaping @Sendable (Double) -> Void) async throws {
        let start = CMTime(seconds: range.lowerBound, preferredTimescale: 48_000)
        let end = CMTime(seconds: range.upperBound, preferredTimescale: 48_000)
        let reader = try AVAssetReader(asset: source.asset)
        reader.timeRange = CMTimeRange(start: start, end: end)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        // Lets a video start playing before all of it has been downloaded.
        writer.shouldOptimizeForNetworkUse = true
        // Date, place and phone model are only there if they are put there.
        if settings.keepsDateAndPlace { writer.metadata = try await dateAndPlace() }

        var copies = [try await picture(from: reader, to: writer)]
        if let sound = try await sound(from: reader, to: writer) { copies.append(sound) }
        defer {
            if reader.status == .reading { reader.cancelReading() }
            if writer.status == .writing { writer.cancelWriting() }
        }
        guard reader.startReading() else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        guard writer.startWriting() else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        writer.startSession(atSourceTime: start)
        try await Self.copyAll(copies, to: writer) { seconds in
            progress(min(max((seconds - range.lowerBound) / (range.upperBound - range.lowerBound), 0), 1))
        }
        // Reading stops in the same way at the end and at an error.
        guard reader.status == .completed else { throw reader.error ?? CocoaError(.fileReadUnknown) }
        writer.endSession(atSourceTime: end)
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
        // The writer adds when the export was made, which is often the day of the run.
        try MovieTimes.remove(from: destination)
        progress(1)
    }

    /// - Parameter reached: called with the time of every picture.
    private static func copyAll(_ copies: [TrackCopy], to writer: AVAssetWriter, reached: (Double) -> Void) async throws {
        while copies.contains(where: { !$0.isDone }) {
            try Task.checkCancellation()
            guard writer.status == .writing else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            guard let next = copies.first(where: { !$0.isDone && $0.input.isReadyForMoreMediaData }) else {
                try await Task.sleep(for: .milliseconds(2))
                continue
            }
            if let time = try next.copyNext(to: writer), next.input.mediaType == .video { reached(time) }
        }
    }

    /// One track on its way from the recording to the new file.
    private final class TrackCopy {
        let output: AVAssetReaderOutput
        let input: AVAssetWriterInput
        private(set) var isDone = false

        init(output: AVAssetReaderOutput, input: AVAssetWriterInput, reader: AVAssetReader, writer: AVAssetWriter) throws {
            self.output = output
            self.input = input
            output.alwaysCopiesSampleData = false
            input.expectsMediaDataInRealTime = false
            guard reader.canAdd(output), writer.canAdd(input) else { throw CocoaError(.featureUnsupported) }
            reader.add(output)
            writer.add(input)
        }

        /// - Returns: the time of what was copied, or `nil` when there is no more.
        func copyNext(to writer: AVAssetWriter) throws -> Double? {
            guard let sample = output.copyNextSampleBuffer() else {
                input.markAsFinished()
                isDone = true
                return nil
            }
            guard input.append(sample) else { throw writer.error ?? CocoaError(.fileWriteUnknown) }
            return CMSampleBufferGetPresentationTimeStamp(sample).seconds
        }
    }

    private func picture(from reader: AVAssetReader, to writer: AVAssetWriter) async throws -> TrackCopy {
        let rate = settings.framesPerSecond(source: source.framesPerSecond)
        let tracks = try await source.asset.loadTracks(withMediaType: .video).filter { track in
            source.pictures.contains { $0.track == track.trackID }
        }
        let output = AVAssetReaderVideoCompositionOutput(
            videoTracks: tracks, videoSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        )
        output.videoComposition = .overlay(on: source, layout: layout, framesPerSecond: rate, painting: painting)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: settings.codec == .hevc ? AVVideoCodecType.hevc : .h264,
            AVVideoWidthKey: layout.width, AVVideoHeightKey: layout.height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: settings.pictureBitsPerSecond(layout: layout, framesPerSecond: rate),
                AVVideoExpectedSourceFrameRateKey: rate, AVVideoMaxKeyFrameIntervalDurationKey: 2
            ] as [String: Any],
            AVVideoColorPropertiesKey: [
                AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2
            ]
        ])
        return try TrackCopy(output: output, input: input, reader: reader, writer: writer)
    }

    private func sound(from reader: AVAssetReader, to writer: AVAssetWriter) async throws -> TrackCopy? {
        // The same track as the times come from. A comparison only has the ones that are to be heard.
        let all = try await source.asset.loadTracks(withMediaType: .audio)
        let tracks = source.pictures.count == 1 && !source.hasVoice ? Array(all.prefix(1)) : all
        guard !tracks.isEmpty else { return nil }
        let output = AVAssetReaderAudioMixOutput(audioTracks: tracks, audioSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000,
            AVLinearPCMBitDepthKey: 16, AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false,
            AVLinearPCMIsNonInterleaved: false
        ])
        output.audioMix = source.audioMix
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatMPEG4AAC, AVNumberOfChannelsKey: 2, AVSampleRateKey: 48_000,
            AVEncoderBitRateKey: ExportSettings.soundBitsPerSecond
        ])
        return try TrackCopy(output: output, input: input, reader: reader, writer: writer)
    }

    private func dateAndPlace() async throws -> [AVMetadataItem] {
        let all = try await (source.recording ?? source.asset).load(.metadata)
        let wanted: [AVMetadataIdentifier] = [.commonIdentifierCreationDate, .commonIdentifierLocation]
        return wanted.compactMap { AVMetadataItem.metadataItems(from: all, filteredByIdentifier: $0).first }
    }
}
