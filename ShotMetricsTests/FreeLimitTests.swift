import CoreImage
import Foundation
@testable import ShotMetricsCore
import Testing
import UIKit
@testable import ShotMetrics

/// What the free version counts, and the mark on its videos.
@MainActor
final class FreeLimitTests {
    private let root = FileManager.default.temporaryDirectory.appending(path: "FreeLimitTests-\(UUID())")
    private let store: SessionStore

    init() throws {
        store = try SessionStore(
            container: SessionStore.makeContainer(inMemory: true), folders: SessionFolders(root: root.appending(path: "Sessions"))
        )
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    deinit { try? FileManager.default.removeItem(at: root) }

    private func picture(_ colour: UIColor) throws -> Data {
        let made = UIGraphicsImageRenderer(size: CGSize(width: 40, height: 20)).image { context in
            colour.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 40, height: 20))
        }
        return try #require(made.pngData())
    }

    /// The same club logo in every video is one picture.
    @Test func theSamePictureIsKeptOnce() throws {
        let logos = LogoStore(folder: root.appending(path: "Logos"))
        let first = try logos.add(picture(.red))
        #expect(try logos.add(picture(.red)) == first)
        #expect(try logos.add(picture(.blue)) != first)
        #expect(try logos.known(picture(.red)) == first)
        #expect(try logos.known(picture(.green)) == nil)
    }

    @Test func picturesAreCountedWhereTheyAreUsed() throws {
        let logos = LogoStore(folder: root.appending(path: "Logos")), templates = TemplateStore(folder: root.appending(path: "Templates"))
        let inVideo = try logos.add(picture(.red)), inTemplate = try logos.add(picture(.blue)), unused = try logos.add(picture(.green))
        func overlay(_ id: UUID) -> OverlayTemplate {
            var element = OverlayElement(kind: .logo, placement: .init(x: 0.5, y: 0.5, size: 0.1))
            element.imageID = id
            return OverlayTemplate(name: "", elements: [element])
        }
        let file = root.appending(path: "sample.mov")
        try FileManager.default.copyItem(
            at: URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
                .appending(path: "Fixtures/Synthetic/sample.mov"), to: file
        )
        let session = try store.addVideo(file, filmedAt: nil)
        var document = try store.document(of: session)
        document.overlay = overlay(inVideo)
        try store.save(document, division: nil, names: RunNames(session), to: session)
        try templates.save(overlay(inTemplate), name: "Mine")
        let used = try store.picturesInUse(templates: templates.templates)
        #expect(used == [inVideo, inTemplate] && !used.contains(unused))
        // Changing the only one makes room for the new one, but not while a template still shows it.
        #expect(try store.picturesKept(replacing: nil, templates: templates.templates) == 2)
        #expect(try store.picturesKept(replacing: inVideo, templates: templates.templates) == 1)
        #expect(try store.picturesKept(replacing: inVideo, templates: [overlay(inVideo)]) == 1)
        // Another element in the same overlay can show it too.
        let twice = OverlayTemplate(name: "", elements: overlay(inTemplate).elements + overlay(inTemplate).elements)
        #expect(try store.picturesKept(replacing: inTemplate, templates: [twice]) == 2)
        document.overlay = nil
        try store.save(document, division: nil, names: RunNames(session), to: session)
        #expect(try store.picturesInUse(templates: templates.templates) == [inTemplate])
    }

    /// What shows only for a moment after a shot is easily missed in a long video.
    @Test func theMarkStaysClearOfWhatShowsBriefly() throws {
        var element = OverlayElement(kind: .text, placement: .init(x: 0.97, y: 0.98, size: 0.06))
        element.text = "Brief"
        element.showing = .afterShot(seconds: 0.3)
        let frame = CGSize(width: 1_920, height: 1_080)
        let painting = OverlayRenderingTests.painting(OverlayTemplate(name: "", elements: [element])).marked(true)
        let mark = try #require(painting.markPlace(seconds: 120, aspect: .wide, in: frame))
        let shown = stride(from: 0.0, through: 6, by: 0.05).flatMap {
            painting.renderer.boxes(of: painting.scene(at: $0, aspect: .wide), in: frame).values
        }
        #expect(!shown.isEmpty && shown.allSatisfy { !$0.reach.intersects(mark) })
    }

    /// In every template and shape it has a place of its own, or the times would be hard to read.
    @Test(arguments: [OverlayAspect.wide, .tall, .square])
    func theMarkStaysClearOfTheOverlay(aspect: OverlayAspect) throws {
        let frame = switch aspect {
        case .wide: CGSize(width: 1_920, height: 1_080)
        case .tall: CGSize(width: 1_080, height: 1_920)
        default: CGSize(width: 1_080, height: 1_080)
        }
        for template in BuiltInTemplate.inOrder {
            let painting = OverlayRenderingTests.painting(template.template).marked(true)
            let mark = try #require(painting.markPlace(seconds: 6, aspect: aspect, in: frame))
            #expect(CGRect(origin: .zero, size: frame).contains(mark))
            for time in stride(from: 0.0, through: 6, by: 0.5) {
                for box in painting.renderer.boxes(of: painting.scene(at: time, aspect: aspect), in: frame).values {
                    #expect(!box.reach.intersects(mark), "\(template) \(aspect) \(time)")
                }
            }
        }
        #expect(OverlayRenderingTests.painting(BuiltInTemplate.inOrder[0].template).markPlace(seconds: 6, aspect: aspect, in: frame) == nil)
    }
}
