import CoreImage
import ShotMetricsCore
import Testing
@testable import ShotMetrics

struct DisqualifiedPlateTests {
    private let frame = CGSize(width: 360, height: 640)

    private func item(_ change: (inout OverlayElement) -> Void = { _ in }) -> OverlayScene {
        var element = OverlayElement.new(.disqualified)
        change(&element)
        let run = OverlayRun(document: SessionDocument(), names: .init(), division: nil, decimalSeparator: ".")
        return OverlayScene(at: 10, run: run, template: OverlayTemplate(name: "", elements: [element]), aspect: .tall)
    }

    /// Red, green, blue and opacity.
    private func pixel(_ image: CIImage, x: Double, y: Double) -> [Int] {
        var found = [UInt8](repeating: 0, count: 4)
        CIContext().render(
            image, toBitmap: &found, rowBytes: 4, bounds: CGRect(x: x, y: y, width: 1, height: 1), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
        return found.map(Int.init)
    }

    @Test func isARedPlateOnADarkerVideo() throws {
        let scene = item(), image = try #require(OverlayRenderer.standard.image(of: scene, in: frame))
        let box = try #require(OverlayRenderer.standard.boxes(of: scene, in: frame).values.first)
        let left = box.centre.x - box.size.width / 2, top = frame.height - box.centre.y + box.size.height / 2
        // Beside the letters, and in the strip under them.
        let plate = pixel(image, x: left + 8, y: top - 20), strip = pixel(image, x: left + 4, y: top - box.size.height + 6)
        #expect(plate[0] > 180 && plate[1] < 60 && plate[3] == 255, "\(plate)")
        #expect(strip[0] < 40 && strip[3] == 255, "\(strip)")
        let corner = pixel(image, x: 2, y: 2), beside = pixel(image, x: 180, y: 180)
        #expect(corner[3] > beside[3] && beside[3] > 100 && corner[3] < 250, "\(corner) \(beside)")
        let plain = try #require(OverlayRenderer.standard.image(of: item { $0.darkensVideo = false }, in: frame))
        #expect(pixel(plain, x: 2, y: 2)[3] == 0)
    }

    @Test func alwaysFitsInTheVideo() throws {
        let reasons = ["", "Disqualified", String(repeating: "Unsafe gun handling ", count: 12)]
        for frame in [frame, CGSize(width: 640, height: 360)] {
            for reason in reasons {
                let scene = item {
                    $0.text = reason
                    $0.setPlacement(OverlayPlacement(x: 0.9, y: 0.95, size: 1), for: .tall)
                }
                let box = try #require(OverlayRenderer.standard.boxes(of: scene, in: frame).values.first)
                let area = CGRect(
                    x: box.centre.x - box.size.width / 2, y: box.centre.y - box.size.height / 2,
                    width: box.size.width, height: box.size.height
                )
                #expect(CGRect(origin: .zero, size: frame).insetBy(dx: -1, dy: -1).contains(area) && area.height > 60, "\(area) \(reason)")
            }
        }
    }
}
