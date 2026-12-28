import ShotMetricsCore
import Testing

@Suite("The height of a video above its tools")
struct PreviewHeightTests {
    private let upright = 9.0 / 16, sideways = 16.0 / 9

    @Test("an upright video fills most of the screen")
    func uprightVideo() {
        #expect(PreviewHeight.points(ratio: upright, width: 400, screen: 750, tools: 210) == 480)
    }

    @Test("a sideways video is as high as its width allows, and leaves the rest to the tools")
    func sidewaysVideo() {
        #expect(PreviewHeight.points(ratio: sideways, width: 400, screen: 750, tools: 210) == 225)
        // Room for handles that reach outside the picture.
        #expect(PreviewHeight.points(ratio: sideways, width: 400, screen: 750, tools: 210, margin: 28) == 281)
    }

    @Test("the tools keep their room on a small screen")
    func smallScreen() {
        #expect(PreviewHeight.points(ratio: upright, width: 375, screen: 500, tools: 210) == 290)
    }

    @Test("the video never disappears, also with a keyboard on the screen or before the sizes are known")
    func lowestHeight() {
        #expect(PreviewHeight.points(ratio: upright, width: 375, screen: 300, tools: 210) == 120)
        #expect(PreviewHeight.points(ratio: 0, width: 0, screen: 750, tools: 210) == 480)
        #expect(PreviewHeight.points(ratio: .nan, width: 400, screen: 0, tools: 210) == 120)
    }
}
