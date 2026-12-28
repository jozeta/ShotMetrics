import AVFoundation
import CoreImage
@testable import ShotMetricsCore
import ShotMetricsMedia
import Testing
import UIKit
@testable import ShotMetrics

/// Draws and exports the made-up recording, with a beep at 1 s and shots 1.50, 1.75, 2.60 and 2.85 s after it.
final class OverlayRenderingTests {
    let root = FileManager.default.temporaryDirectory.appending(path: "OverlayRenderingTests-\(UUID())")
    private let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        .appending(path: "Fixtures/Synthetic/sample.mov")

    init() throws { try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true) }
    deinit { try? FileManager.default.removeItem(at: root) }

    static func painting(
        _ template: OverlayTemplate, lastScore: ShotScore = .miss, names: OverlayRun.Names = .init(shooter: "Kim")
    ) -> OverlayPainting {
        let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        var document = SessionDocument()
        document.audio = audio
        document.markers.setBeep(at: audio.position(atAssetSeconds: 1))
        for (seconds, score) in zip([2.5, 2.75, 3.6, 3.85], [ShotScore.alpha, .charlie, .alpha, lastScore]) {
            let shot = document.markers.addShot(at: audio.position(atAssetSeconds: seconds))
            document.markers.setScore(score, for: shot)
        }
        let run = OverlayRun(document: document, names: names, division: .production, decimalSeparator: ".")
        return OverlayPainting(run: run, template: template, renderer: OverlayRenderer { _ in nil })
    }

    static func layout(of source: VideoSource, _ settings: ExportSettings) -> FrameLayout {
        FrameLayout(
            sourceWidth: source.size.width, sourceHeight: source.size.height, aspect: settings.aspect,
            fills: settings.fills, position: settings.position, shortSide: settings.resolution.shortSide
        )
    }

    /// A plain picture that is big enough to read text on, blue to the left and red to the right.
    func makeMovie(width: Int, height: Int, transform: CGAffineTransform = .identity, metadata: [AVMetadataItem] = [])
        async throws -> URL {
        let url = root.appending(path: "\(UUID()).mov")
        let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
        writer.metadata = metadata
        let input = AVAssetWriterInput(mediaType: .video, outputSettings: [
            AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height
        ])
        input.transform = transform
        let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: input)
        writer.add(input)
        #expect(writer.startWriting())
        writer.startSession(atSourceTime: .zero)
        var made: CVPixelBuffer?
        CVPixelBufferCreate(nil, width, height, kCVPixelFormatType_32BGRA, nil, &made)
        let buffer = try #require(made)
        let picture = CIImage(color: .red).cropped(to: CGRect(x: width / 2, y: 0, width: width / 2, height: height))
            .composited(over: CIImage(color: .blue).cropped(to: CGRect(x: 0, y: 0, width: width, height: height)))
        CIContext().render(picture, to: buffer)
        for frame in 0..<120 {
            while !input.isReadyForMoreMediaData { try await Task.sleep(for: .milliseconds(1)) }
            #expect(adaptor.append(buffer, withPresentationTime: CMTime(value: CMTimeValue(frame), timescale: 30)))
        }
        input.markAsFinished()
        await writer.finishWriting()
        #expect(writer.status == .completed)
        return url
    }

    private func frame(of asset: AVAsset, at seconds: Double, _ composition: AVVideoComposition? = nil) async throws -> CGImage {
        let grabber = AVAssetImageGenerator(asset: asset)
        grabber.requestedTimeToleranceBefore = .zero
        grabber.requestedTimeToleranceAfter = .zero
        grabber.appliesPreferredTrackTransform = true
        grabber.videoComposition = composition
        return try await grabber.image(at: CMTime(seconds: seconds, preferredTimescale: 48_000)).image
    }

    /// Four bytes for each pixel, row by row from the top.
    func pixels(_ image: CGImage) throws -> [UInt8] {
        var bytes = [UInt8](repeating: 0, count: image.width * image.height * 4)
        let context = try #require(CGContext(
            data: &bytes, width: image.width, height: image.height, bitsPerComponent: 8, bytesPerRow: image.width * 4,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        return bytes
    }

    private func meanDifference(_ first: CGImage, _ second: CGImage) throws -> Double {
        let (first, second) = (try pixels(first), try pixels(second))
        try #require(first.count == second.count)
        return zip(first, second).reduce(0.0) { $0 + abs(Double($1.0) - Double($1.1)) } / Double(first.count)
    }

    // MARK: Drawing

    @Test(arguments: OverlayStyle.Font.allCases)
    func digitsHaveTheSameWidth(font: OverlayStyle.Font) {
        var style = OverlayStyle()
        style.font = font
        for weight in OverlayStyle.Weight.allCases {
            style.weight = weight
            // Another font would be used without anyone noticing if a name is wrong.
            if let faces = font.faces { #expect(UIFont(name: faces.name(for: weight), size: 10) != nil) }
            let widths = (0...9).map { ("\($0)" as NSString).size(withAttributes: [.font: style.uiFont(size: 100)]).width }
            #expect((widths.max() ?? 0) - (widths.min() ?? 0) < 0.01)
        }
    }

    @Test func aLongNameStaysInsideThePicture() throws {
        var element = OverlayElement(kind: .text, placement: .init(x: 0.95, y: 0.99, size: 0.2, rotation: 30))
        element.text = String(repeating: "Long name ", count: 10)
        let painting = Self.painting(OverlayTemplate(name: "", elements: [element]))
        let frame = CGSize(width: 1_080, height: 1_920)
        let boxes = painting.renderer.boxes(of: painting.scene(at: 3, aspect: .tall), in: frame)
        let box = try #require(boxes[element.id])
        #expect(box.size.width <= 1_080)
        #expect(box.centre.x + box.size.width / 2 * cos(.pi / 6) <= 1_081)
    }

    @Test(arguments: BuiltInTemplate.allCases, OverlayAspect.allCases)
    func theTemplatesHaveRoomForEverything(template: BuiltInTemplate, aspect: OverlayAspect) {
        // Any of them can be the standard font.
        for font in OverlayStyle.Font.allCases { expectRoom(template, aspect, font) }
    }

    private func expectRoom(_ template: BuiltInTemplate, _ aspect: OverlayAspect, _ font: OverlayStyle.Font) {
        // The widest score there is.
        var design = template.template.using(OverlayFonts(numbers: font, texts: font))
        for index in design.elements.indices { design.elements[index].hasScore = true }
        let names = OverlayRun.Names(shooter: "Kim", drill: "Stage 4, Swedish Open Championship 2026", date: "27 December 2026")
        let painting = Self.painting(design, lastScore: .noShoot, names: names)
        let frame = CGSize(width: 1_000 * max(1, aspect.ratio), height: 1_000 * max(1, 1 / aspect.ratio))
        // Right after the last shot everything is visible.
        let boxes = painting.renderer.boxes(of: painting.scene(at: 4, aspect: aspect), in: frame)
        // The countdown is over.
        let expected = design.elements.filter { $0.kind != .countdown }
        #expect(expected.allSatisfy { boxes[$0.id] != nil })
        let areas = boxes.values.map {
            CGRect(x: $0.centre.x - $0.size.width / 2, y: $0.centre.y - $0.size.height / 2, width: $0.size.width, height: $0.size.height)
        }
        for (index, area) in areas.enumerated() {
            #expect(areas.dropFirst(index + 1).allSatisfy { !$0.intersects(area) }, "\(template) \(aspect) \(font)")
        }
    }

    // MARK: Preview and export

    /// One at a time, as in the app: many exports at once wait for each other's threads.
    @Test(.serialized, arguments: BuiltInTemplate.allCases)
    func previewAndExportShowTheSameOverlay(template: BuiltInTemplate) async throws {
        let source = try await VideoSource(makeMovie(width: 1_280, height: 720))
        var settings = ExportSettings(preset: .messaging)
        settings.aspect = template == .socialVertical ? .tall : .original
        settings.fills = false
        let layout = Self.layout(of: source, settings)
        let painting = Self.painting(template.template)
        let file = root.appending(path: "export.mp4")
        try await VideoExporter(source: source, range: 0...source.duration, settings: settings, layout: layout, painting: painting)
            .write(to: file) { _ in }

        for seconds in [0.5, 2.0, 2.6, 3.9] {
            let preview = try await frame(
                of: source.asset, at: seconds, .overlay(on: source, layout: layout, framesPerSecond: 30, painting: painting)
            )
            let bare = try await frame(
                of: source.asset, at: seconds, .overlay(on: source, layout: layout, framesPerSecond: 30, painting: nil)
            )
            let exported = try await frame(of: AVURLAsset(url: file), at: seconds)
            let difference = try meanDifference(preview, exported), overlay = try meanDifference(preview, bare)
            #expect(overlay > 0.3, "There has to be an overlay to compare.")
            #expect(difference < 1.5 && difference < overlay / 2, "\(template) at \(seconds): \(difference) against \(overlay)")
        }
    }

    /// Another time has to be told apart, or the test above says nothing.
    @Test func theComparisonNoticesAnotherTime() async throws {
        let source = try await VideoSource(makeMovie(width: 1_280, height: 720))
        let settings = ExportSettings(preset: .messaging)
        let composition = AVVideoComposition.overlay(
            on: source, layout: Self.layout(of: source, settings), framesPerSecond: 30,
            painting: Self.painting(BuiltInTemplate.splitList.template)
        )
        let first = try await frame(of: source.asset, at: 2.6, composition)
        let same = try await frame(of: source.asset, at: 2.6, composition)
        let later = try await frame(of: source.asset, at: 3.9, composition)
        #expect(try meanDifference(first, same) == 0)
        #expect(try meanDifference(first, later) > 0.1)
    }

    /// A phone held upright stores the picture lying down and says how to turn it.
    @Test func turnedVideosAreShownUpright() async throws {
        let turn = CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: 720, ty: 0)
        let source = try await VideoSource(makeMovie(width: 1_280, height: 720, transform: turn))
        #expect(source.size == CGSize(width: 720, height: 1_280))
        let layout = Self.layout(of: source, ExportSettings(preset: .messaging))
        let mine = try await frame(of: source.asset, at: 1, .overlay(on: source, layout: layout, framesPerSecond: 30, painting: nil))
        // What the system itself makes of the file.
        #expect(try await meanDifference(mine, frame(of: source.asset, at: 1)) < 3)
    }

    @Test func croppingKeepsTheChosenPart() async throws {
        let source = try await VideoSource(makeMovie(width: 1_280, height: 720))
        var settings = ExportSettings(preset: .social)
        for (position, isBlue) in [(0.0, true), (1.0, false)] {
            settings.position = position
            let layout = Self.layout(of: source, settings)
            let image = try await frame(of: source.asset, at: 1, .overlay(on: source, layout: layout, framesPerSecond: 30, painting: nil))
            let bytes = try pixels(image)
            let middle = (image.height / 2 * image.width + image.width / 2) * 4
            #expect((bytes[middle + 2] > 200) == isBlue && (bytes[middle] > 200) == !isBlue)
        }
    }

    // MARK: The file

    @Test(arguments: ExportSettings.Codec.allCases)
    func aTrimmedExportKeepsSoundAndPictureTogether(codec: ExportSettings.Codec) async throws {
        let before = try Data(contentsOf: sample)
        let source = try await VideoSource(sample)
        var settings = ExportSettings(preset: .messaging)
        settings.codec = codec
        let exporter = VideoExporter(
            source: source, range: 0.5...4.5, settings: settings, layout: Self.layout(of: source, settings),
            painting: Self.painting(BuiltInTemplate.minimal.template)
        )
        let file = root.appending(path: "trimmed.mp4")
        try await exporter.write(to: file) { _ in }

        let asset = AVURLAsset(url: file)
        #expect(abs(try await asset.load(.duration).seconds - 4) < 0.05)
        let track = try #require(try await asset.loadTracks(withMediaType: .video).first)
        let format = try #require(try await track.load(.formatDescriptions).first)
        #expect(format.mediaSubType == (codec == .hevc ? .hevc : .h264))
        // The beep and the shots are half a second earlier than in the recording.
        let analysis = SignalShotDetector().analyse(try await AudioFileReader().readAudio(from: file))
        let beep = try #require(analysis.beepCandidates.first)
        #expect(abs(analysis.timeline.assetSeconds(of: beep.position) - 0.5) < 0.01)
        #expect(try Data(contentsOf: sample) == before)
    }

    func item(_ identifier: AVMetadataIdentifier, _ value: String) -> AVMetadataItem {
        let item = AVMutableMetadataItem()
        item.identifier = identifier
        item.value = value as NSString
        item.dataType = kCMMetadataBaseDataType_UTF8 as String
        return item
    }

    @Test func dateAndPlaceOnlyFollowWhenAsked() async throws {
        let movie = try await makeMovie(width: 320, height: 240, metadata: [
            item(.quickTimeMetadataCreationDate, "2026-05-01T12:00:00+0200"),
            item(.quickTimeMetadataLocationISO6709, "+59.3293+018.0686+028.000/"), item(.quickTimeMetadataModel, "iPhone")
        ])
        let source = try await VideoSource(movie)
        try #require(await source.asset.load(.metadata).count >= 3)
        var settings = ExportSettings(preset: .messaging)
        for keeps in [false, true] {
            settings.keepsDateAndPlace = keeps
            let file = root.appending(path: "metadata-\(keeps).mp4")
            try await VideoExporter(
                source: source, range: 0...1, settings: settings, layout: Self.layout(of: source, settings), painting: nil
            ).write(to: file) { _ in }
            let metadata = try await AVURLAsset(url: file).load(.metadata)
            let bytes = try Data(contentsOf: file)
            var texts: [String] = []
            for item in metadata { texts.append(try await item.load(.stringValue) ?? "") }
            #expect(texts.contains { $0.hasPrefix("+59.3293") } == keeps)
            #expect(texts.contains { $0.hasPrefix("2026-05-01") } == keeps)
            #expect(metadata.count == (keeps ? 2 : 0) && bytes.range(of: Data("iPhone".utf8)) == nil)
            // Every header also has room for when the file was made and changed, after its version and flags.
            for header in ["mvhd", "tkhd", "mdhd"] {
                let start = try #require(bytes.range(of: Data(header.utf8))).upperBound + 4
                #expect(bytes[start..<start + 8].allSatisfy { $0 == 0 }, "\(header)")
            }
        }
    }

    @Test func aCancelledExportLeavesNothingBehind() async throws {
        let source = try await VideoSource(makeMovie(width: 1_280, height: 720))
        let settings = ExportSettings(preset: .messaging)
        let exporter = VideoExporter(
            source: source, range: 0...source.duration, settings: settings, layout: Self.layout(of: source, settings), painting: nil
        )
        let file = root.appending(path: "cancelled.mp4")
        let (started, signal) = AsyncStream.makeStream(of: Void.self)
        let task = Task { try await exporter.write(to: file) { _ in signal.yield() } }
        for await _ in started { break }
        task.cancel()
        await #expect(throws: CancellationError.self) { try await task.value }
        #expect(!FileManager.default.fileExists(atPath: file.path))
    }

    @Test func aFullPhoneIsRecognised() {
        let inner = NSError(domain: NSPOSIXErrorDomain, code: Int(ENOSPC))
        let outer = NSError(domain: AVFoundationErrorDomain, code: -11_800, userInfo: [NSUnderlyingErrorKey: inner])
        #expect(VideoExporter.problem(outer) as? VideoExporter.Problem == .diskFull)
        #expect(VideoExporter.problem(AVError(.diskFull)) as? VideoExporter.Problem == .diskFull)
        #expect(VideoExporter.problem(AVError(.unknown)) as? VideoExporter.Problem != .diskFull)
    }
}
