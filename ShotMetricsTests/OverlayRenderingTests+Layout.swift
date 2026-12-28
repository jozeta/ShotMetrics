import AVFoundation
import CoreImage
@testable import ShotMetricsCore
import Testing
import UIKit
@testable import ShotMetrics

extension OverlayRenderingTests {
    /// Slow motion is made from a copy of the tracks, which has no date of its own.
    @Test func dateAndPlaceAlsoFollowASlowVideo() async throws {
        let source = try await VideoSource(makeMovie(width: 320, height: 240, metadata: [
            item(.quickTimeMetadataCreationDate, "2026-05-01T12:00:00+0200"),
            item(.quickTimeMetadataLocationISO6709, "+59.3293+018.0686+028.000/")
        ]))
        var settings = ExportSettings(preset: .messaging)
        settings.keepsDateAndPlace = true
        let map = try TimeMap(segments: [.init(source: 0...0.5, speed: 1), .init(source: 0.5...1, speed: 0.5)])
        let cut = try await VideoCut.make(source, map, sound: .slowed), file = root.appending(path: "metadata-slow.mp4")
        try await VideoExporter(
            source: cut.source, range: cut.range, settings: settings, layout: Self.layout(of: source, settings), painting: nil
        ).write(to: file) { _ in }
        #expect(try await AVURLAsset(url: file).load(.metadata).count == 2)
    }

    /// An empty box over the picture says nothing.
    @Test func aBoxOnlyReachesAsFarAsItsText() throws {
        var element = OverlayElement(kind: .splitList, placement: .init(x: 0.5, y: 0.5, size: 0.05))
        element.isFeed = true
        element.style.background = .black
        let painting = Self.painting(OverlayTemplate(name: "", elements: [element]))
        let frame = CGSize(width: 1_000, height: 1_000)
        func covered(at seconds: Double) throws -> [Bool] {
            let scene = painting.scene(at: seconds, aspect: .square)
            let box = try #require(painting.renderer.boxes(of: scene, in: frame)[element.id])
            guard let image = painting.renderer.image(of: scene, in: frame) else { return [] }
            let white = CIImage(color: .white).cropped(to: CGRect(origin: .zero, size: frame))
            let picture = try #require(CIContext().createCGImage(image.composited(over: white), from: white.extent))
            let bytes = try pixels(picture)
            return (0..<4).map { row in
                // Just inside the right edge, where there is no text.
                let down = Int(box.centre.y - box.size.height / 2 + box.size.height * (Double(row) + 0.5) / 4)
                return bytes[(down * 1_000 + Int(box.centre.x + box.size.width / 2 - 4)) * 4] < 60
            }
        }
        #expect(try covered(at: 2) == [false, false, false, false])
        #expect(try covered(at: 2.8) == [true, true, false, false])
        #expect(try covered(at: 4) == [true, true, true, true])
    }

    /// It starts just outside the picture on the side it comes from, and ends in its place.
    @Test(arguments: [
        (OverlayElement.Animation.pushLeft, -1.0, 0.0), (.pushRight, 1, 0), (.pushTop, 0, -1), (.pushBottom, 0, 1)
    ])
    func aPushComesFromItsSide(animation: OverlayElement.Animation, across: Double, down: Double) throws {
        let frame = CGSize(width: 1_000, height: 1_000)
        var element = OverlayElement(kind: .text, placement: .init(x: 0.5, y: 0.5, size: 0.1))
        element.text = "Hello"
        element.showing = .fromBeep
        element.animation = animation
        element.style.hasShadow = false
        let painting = Self.painting(OverlayTemplate(name: "", elements: [element]))
        func middle(at seconds: Double) throws -> CGPoint {
            let extent = try #require(painting.renderer.image(of: painting.scene(at: seconds, aspect: .square), in: frame)).extent
            return CGPoint(x: extent.midX, y: 1_000 - extent.midY)
        }
        let start = try middle(at: 1), later = try middle(at: 1.1), end = try middle(at: 2)
        #expect(abs(end.x - 500) < 2 && abs(end.y - 500) < 2)
        // Outside to begin with, and on its way after a moment.
        #expect((start.x - 500) * across + (start.y - 500) * down > 499)
        let left = (later.x - 500) * across + (later.y - 500) * down
        #expect(left > 2 && left < 400)
        // The handles stay where the element belongs.
        let box = try #require(painting.renderer.boxes(of: painting.scene(at: 1, aspect: .square), in: frame)[element.id])
        #expect(abs(box.centre.x - 500) < 2 && abs(box.centre.y - 500) < 2)
    }

    /// So that columns of text stay lined up while their numbers grow.
    @Test func anElementCanKeepItsEdge() throws {
        let frame = CGSize(width: 1_000, height: 1_000)
        for (anchor, side) in [(OverlayStyle.Alignment.leading, -0.5), (.trailing, 0.5)] {
            var element = OverlayElement(kind: .text, placement: .init(x: 0.4, y: 0.5, size: 0.05))
            element.anchor = anchor
            for text in ["1", "A longer text"] {
                element.text = text
                let painting = Self.painting(OverlayTemplate(name: "", elements: [element]))
                let box = try #require(painting.renderer.boxes(of: painting.scene(at: 3, aspect: .square), in: frame)[element.id])
                #expect(abs(box.centre.x + box.size.width * side - 400) < 0.5)
            }
        }
    }

    /// Where there is ink on a row of its own, from the left edge of the box.
    private func inkStart(of lines: [OverlayScene.Line], _ style: OverlayStyle) throws -> Int {
        let layout = TextLayout(lines: lines, style: style, height: 100)
        let width = Int(layout.box.width) + 1, height = Int(layout.box.height) + 1
        let context = try #require(CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        layout.draw(in: context, from: .zero)
        let bytes = try pixels(try #require(context.makeImage()))
        return try #require((0..<width).first { column in (0..<height).contains { bytes[($0 * width + column) * 4] > 128 } })
    }

    /// The clock keeps room for more digits, which must not show as an indent.
    @Test func hiddenDigitsDoNotIndentALine() throws {
        var style = OverlayStyle()
        style.alignment = .leading
        let digits = OverlayScene.Piece(text: "4.30", colour: nil), room = OverlayScene.Piece(text: "0", colour: nil, isHidden: true)
        let plain = try inkStart(of: [.init(pieces: [digits])], style)
        #expect(try inkStart(of: [.init(pieces: [room, digits])], style) == plain)
        // In a table the columns are what matters.
        #expect(try inkStart(of: [.init(pieces: [room, digits]), .init(pieces: [room, digits])], style) > plain + 20)
    }

    /// Rows from 10 on have no hidden digit, and still belong in the same columns.
    @Test func aCentredTableKeepsItsColumns() throws {
        var style = OverlayStyle()
        style.alignment = .center
        func row(_ number: String, hidden: Bool, shown: Bool) -> OverlayScene.Line {
            .init(pieces: [
                .init(text: number, colour: nil, isHidden: true), .init(text: "0", colour: nil, isHidden: hidden),
                .init(text: "4.30", colour: nil, isHidden: !shown)
            ])
        }
        // Only the time of one row is drawn, once with a hidden digit before it and once without.
        let blank = row("1", hidden: true, shown: false)
        let single = try inkStart(of: [row("1", hidden: true, shown: true), blank], style)
        let left = OverlayStyle.Alignment.leading
        style.alignment = left
        #expect(try inkStart(of: [row("1", hidden: true, shown: true), blank], style) == single)
    }

    /// The standard overlay is what most videos get, also those for Instagram.
    @Test func theStandardOverlayStaysClearOfTheAppsButtons() {
        var design = BuiltInTemplate.splitList.template
        for index in design.elements.indices { design.elements[index].hasScore = true }
        let painting = Self.painting(design), area = SafeArea(for: .tall)
        let boxes = painting.renderer.boxes(of: painting.scene(at: 4, aspect: .tall), in: CGSize(width: 1_080, height: 1_920))
        #expect(boxes.count == 3)
        for box in boxes.values {
            #expect(box.centre.x - box.size.width / 2 >= 1_080 * area.leading)
            #expect(box.centre.x + box.size.width / 2 <= 1_080 * (1 - area.trailing))
            #expect(box.centre.y - box.size.height / 2 >= 1_920 * area.top)
            #expect(box.centre.y + box.size.height / 2 <= 1_920 * (1 - area.bottom))
        }
    }

    @Test func scoreTagsAreAsWideAsEachOther() {
        let widths = [ShotScore.alpha, .noShoot, .steel].map { score in
            let piece = OverlayScene.Piece(text: score.letters, colour: .white, role: .score)
            return TextLayout(lines: [.init(pieces: [piece])], style: OverlayStyle(), height: 100).box.width
        }
        #expect(Set(widths).count == 1)
    }
}
