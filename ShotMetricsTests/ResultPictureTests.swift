import CoreImage
import Foundation
import ShotMetricsCore
import Testing
import UIKit
@testable import ShotMetrics

struct ResultPictureTests {
    private static func run(shots count: Int) -> OverlayRun {
        let audio = AudioTimeline(sampleRate: 48_000, trackStartSeconds: 0)
        var document = SessionDocument()
        document.audio = audio
        document.markers.setBeep(at: audio.position(atAssetSeconds: 0.2))
        for number in 1...count {
            let shot = document.markers.addShot(at: audio.position(atAssetSeconds: 0.2 + Double(number) * 0.1))
            document.markers.setScore(.noShoot, for: shot)
        }
        let names = OverlayRun.Names(shooter: "Kim Berg", drill: "Stage 4, Swedish Open Championship 2026")
        return OverlayRun(document: document, names: names, division: .production, decimalSeparator: ",")
    }

    @Test(arguments: [1, 7, 32]) func everythingHasRoom(shots: Int) {
        let picture = ResultPicture(run: Self.run(shots: shots), showsScores: true, source: nil), size = ResultPicture.size
        let areas = OverlayRenderer.standard.boxes(of: picture.scene, in: size).values.map { box in
            CGRect(
                x: box.centre.x - box.size.width / 2, y: box.centre.y - box.size.height / 2,
                width: box.size.width, height: box.size.height
            )
        }
        #expect(areas.count >= 5)
        for (index, area) in areas.enumerated() {
            #expect(CGRect(origin: .zero, size: size).contains(area))
            #expect(areas.dropFirst(index + 1).allSatisfy { !$0.intersects(area) })
        }
    }

    /// The result is the same whichever part of the video is kept.
    @Test func aTrimLeavesNothingOut() {
        var trimmed = Self.run(shots: 3)
        let whole = ResultPicture(run: trimmed, showsScores: true, source: nil).scene.items.count
        trimmed.follow([20...30])
        #expect(ResultPicture(run: trimmed, showsScores: true, source: nil).scene.items.count == whole)
    }

    @Test func theVideoCanBeBehind() async throws {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let source = try await VideoSource(repository.appending(path: "Fixtures/Synthetic/sample.mov"))
        let run = Self.run(shots: 3)
        let plain = try await ResultPicture(run: run, showsScores: false, source: nil).jpeg()
        let filmed = try await ResultPicture(run: run, showsScores: false, source: source).jpeg()
        for data in [plain, filmed] {
            let image = try #require(UIImage(data: data)?.cgImage)
            #expect(image.width == 1_080 && image.height == 1_350)
        }
        #expect(plain != filmed)
    }

    /// Snow or a white sky behind white text.
    @Test func aBrightPictureIsDarkEnoughToReadOn() throws {
        let area = CGRect(x: 0, y: 0, width: 4, height: 4)
        let shaded = ResultPicture.darkened(CIImage(color: .white).cropped(to: area))
        var pixel = [UInt8](repeating: 0, count: 4)
        CIContext().render(
            shaded, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 1, y: 1, width: 1, height: 1), format: .RGBA8,
            colorSpace: CGColorSpace(name: CGColorSpace.sRGB)
        )
        #expect(pixel[0] < 118, "White text needs a contrast of 4.5 to 1.")
    }
}
