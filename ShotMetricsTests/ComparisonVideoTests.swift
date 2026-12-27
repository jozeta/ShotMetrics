import AVFoundation
import CoreImage
@testable import ShotMetricsCore
import Testing
import UIKit
@testable import ShotMetrics

/// Two made-up recordings in one picture. The first is blue. The second is green and turns red in its last half second.
final class ComparisonVideoTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "ComparisonVideoTests-\(UUID())")

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    private func movie(seconds: Double, size: (Int, Int) = (320, 240), colour: (Double) -> CIColor) async throws -> VideoSource {
        let url = root.appending(path: "\(UUID()).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: size.0, AVVideoHeightKey: size.1
        ])
        let sound = AVAssetWriterInput(mediaType: .audio, outputSettings: [
            AVFormatIDKey: kAudioFormatLinearPCM, AVSampleRateKey: 48_000, AVNumberOfChannelsKey: 1, AVLinearPCMBitDepthKey: 16,
            AVLinearPCMIsFloatKey: false, AVLinearPCMIsBigEndianKey: false, AVLinearPCMIsNonInterleaved: false
        ])
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
        writer.add(input)
        writer.add(sound)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        #expect(sound.append(try tone(seconds: seconds)))
        sound.markAsFinished()
        let context = CIContext()
        for frame in 0..<Int(seconds * 30) {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            var made: CVPixelBuffer?
            CVPixelBufferCreate(nil, size.0, size.1, kCVPixelFormatType_32BGRA, nil, &made)
            let buffer = try #require(made)
            let area = CGRect(x: 0, y: 0, width: size.0, height: size.1)
            context.render(CIImage(color: colour(Double(frame) / 30)).cropped(to: area), to: buffer)
            #expect(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)))
        }
        input.markAsFinished()
        writer.endSession(atSourceTime: CMTime(seconds: seconds, preferredTimescale: 600))
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return try await VideoSource(url)
    }

    private func tone(seconds: Double) throws -> CMSampleBuffer {
        let count = Int(seconds * 48_000)
        let samples = (0..<count).map { Int16(8_000 * sin(Double($0) * 2 * .pi * 440 / 48_000)) }
        var description = AudioStreamBasicDescription(
            mSampleRate: 48_000, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0
        )
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(
            allocator: nil, asbd: &description, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil,
            formatDescriptionOut: &format
        )
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(
            allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil, customBlockSource: nil, offsetToData: 0,
            dataLength: count * 2, flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block
        )
        let data = try #require(block)
        CMBlockBufferReplaceDataBytes(with: samples, blockBuffer: data, offsetIntoDestination: 0, dataLength: count * 2)
        var buffer: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(
            allocator: nil, dataBuffer: data, formatDescription: try #require(format), sampleCount: count,
            presentationTimeStamp: .zero, packetDescriptions: nil, sampleBufferOut: &buffer
        )
        return try #require(buffer)
    }

    /// The first starts a second before the second one, which goes on for longer.
    private func compared(sound: ComparisonDocument.Sound = .first) async throws -> (source: VideoSource, timeline: ComparisonTimeline) {
        let first = try await movie(seconds: 2) { _ in .blue }
        let second = try await movie(seconds: 2) { $0 < 1.5 ? .green : .red }
        let clips = BySide(first: 0.0...2.0, second: 0.0...2.0)
        let timeline = ComparisonTimeline(clips: clips, sync: BySide(first: 1, second: 0), offset: 0)
        return (try await .comparing(first, second, timeline: timeline, sound: sound), timeline)
    }

    private func layout(_ source: VideoSource, _ change: (inout ComparisonDocument) -> Void = { _ in }) -> FrameLayout {
        var document = ComparisonDocument(), settings = ExportSettings(preset: .messaging)
        settings.aspect = .original
        change(&document)
        return FrameLayout(comparing: source.pictures[0].layoutSize, source.pictures[1].layoutSize, document: document, settings: settings)
    }

    private func picture(_ source: VideoSource, _ layout: FrameLayout, at seconds: Double) async throws -> CGImage {
        let grabber = AVAssetImageGenerator(asset: source.asset)
        grabber.requestedTimeToleranceBefore = .zero
        grabber.requestedTimeToleranceAfter = .zero
        grabber.videoComposition = .overlay(on: source, layout: layout, framesPerSecond: 30, painting: nil)
        return try await grabber.image(at: CMTime(seconds: seconds, preferredTimescale: 48_000)).image
    }

    /// Its colours at a place, in parts of the picture from the top left.
    private func colour(_ image: CGImage, _ x: Double, _ y: Double) throws -> String {
        var bytes = [UInt8](repeating: 0, count: 4)
        let context = try #require(CGContext(
            data: &bytes, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        let across = (x * Double(image.width)).rounded(.down), down = (y * Double(image.height)).rounded(.down)
        let size = CGSize(width: image.width, height: image.height)
        context.draw(image, in: CGRect(origin: CGPoint(x: -across, y: down - size.height + 1), size: size))
        // A video never gives back exactly the colours that were put in it.
        let names = zip(["red", "green", "blue"], bytes).filter { $0.1 > 110 }.map(\.0)
        return names.isEmpty ? "black" : names.joined(separator: "+")
    }

    @Test func bothAreShownInTheirPlaces() async throws {
        let (source, _) = try await compared()
        let beside = try await picture(source, layout(source), at: 1.5)
        #expect(try colour(beside, 0.25, 0.5) == "blue" && colour(beside, 0.75, 0.5) == "green")
        let stacked = try await picture(source, layout(source) { $0.arrangement = .stacked }, at: 1.5)
        #expect(try colour(stacked, 0.5, 0.25) == "blue" && colour(stacked, 0.5, 0.75) == "green")
        let swapped = try await picture(source, layout(source) { $0.swapPlaces() }, at: 1.5)
        #expect(try colour(swapped, 0.25, 0.5) == "green" && colour(swapped, 0.75, 0.5) == "blue")
        let inset = try await picture(source, layout(source) {
            $0.arrangement = .pictureInPicture
            $0.insetCorner = .bottomLeading
        }, at: 1.5)
        #expect(try colour(inset, 0.2, 0.8) == "green" && colour(inset, 0.8, 0.2) == "blue" && colour(inset, 0.2, 0.2) == "blue")
        let ghost = try await picture(source, layout(source) {
            $0.arrangement = .ghost
            $0.ghost = GhostSettings(opacity: 0.5, x: 0.5)
        }, at: 1.5)
        #expect(try colour(ghost, 0.25, 0.5) == "blue" && colour(ghost, 0.75, 0.5) == "green+blue")
    }

    @Test func theShorterOneStandsStill() async throws {
        let (source, timeline) = try await compared()
        #expect(timeline.duration == 3 && abs(source.duration - 3) < 0.05)
        // Before the second one starts it shows its first picture, and after the first one has ended its last.
        let before = try await picture(source, layout(source), at: 0.2)
        #expect(try colour(before, 0.25, 0.5) == "blue" && colour(before, 0.75, 0.5) == "green")
        let after = try await picture(source, layout(source), at: 2.9)
        #expect(try colour(after, 0.25, 0.5) == "blue" && colour(after, 0.75, 0.5) == "red")
    }

    @Test(arguments: ComparisonArrangement.allCases)
    func everyArrangementCanBeExported(arrangement: ComparisonArrangement) async throws {
        let (source, timeline) = try await compared(sound: .both)
        let layout = layout(source) { $0.arrangement = arrangement }
        let file = root.appending(path: "export.mp4")
        try await VideoExporter(
            source: source, range: 0...timeline.duration, settings: ExportSettings(preset: .messaging), layout: layout, painting: nil
        ).write(to: file) { _ in }
        let exported = try await VideoSource(file)
        #expect(exported.size == CGSize(width: layout.width, height: layout.height) && abs(exported.duration - 3) < 0.1)
        let grabber = AVAssetImageGenerator(asset: exported.asset)
        let shown = try await grabber.image(at: CMTime(seconds: 1.5, preferredTimescale: 600)).image
        let expected = try await picture(source, layout, at: 1.5)
        for (across, down) in [(0.2, 0.2), (0.8, 0.2), (0.2, 0.8), (0.8, 0.8)] {
            #expect(try colour(shown, across, down) == colour(expected, across, down))
        }
    }

    @Test func theChosenSoundIsHeard() async throws {
        for (sound, count) in [(ComparisonDocument.Sound.none, 0), (.first, 1), (.second, 1), (.both, 2)] {
            let (source, _) = try await compared(sound: sound)
            #expect(try await source.asset.loadTracks(withMediaType: .audio).count == count)
            // Two at once are turned down, so that shots at the same time don't get distorted.
            #expect((source.audioMix != nil) == (sound == .both))
        }
    }
}
