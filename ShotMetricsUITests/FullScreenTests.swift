import XCTest

/// The same video and controls from the editor, the designer and the export screen.
@MainActor
final class FullScreenTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }
    override func tearDown() async throws { XCUIDevice.shared.orientation = .portrait }

    private func looksInFullScreen(in app: XCUIApplication, named name: String) {
        // The screen behind has one too.
        app.buttons.matching(identifier: "full-screen").allElementsBoundByIndex.first(where: \.isHittable)?
            // At its edge, where a finger often lands.
            .coordinate(withNormalizedOffset: CGVector(dx: 0.08, dy: 0.5)).tap()
        let video = app.descendants(matching: .any)["full-screen-video"]
        XCTAssertTrue(video.waitForExistence(timeout: 5))
        // Up to the edges, also behind the clock.
        XCTAssertEqual(video.frame.height, app.windows.firstMatch.frame.height, accuracy: 1)
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)

        let place = app.sliders["full-screen-place"]
        place.adjust(toNormalizedSliderPosition: 0.1)
        let before = place.value as? String
        app.buttons["full-screen-play"].tap()
        let hasMoved = expectation(for: NSPredicate { _, _ in !place.exists || place.value as? String != before }, evaluatedWith: nil)
        wait(for: [hasMoved], timeout: 5)
        // The controls get out of the way by themselves, and a tap brings them back.
        XCTAssertTrue(place.waitForNonExistence(timeout: 8))
        video.tap()
        XCTAssertTrue(app.buttons["full-screen-close"].waitForExistence(timeout: 5))
        app.buttons["full-screen-close"].tap()
        XCTAssertTrue(video.waitForNonExistence(timeout: 5))
    }

    func testShowsEveryPreviewInFullScreen() {
        let app = openSample()
        looksInFullScreen(in: app, named: "full-screen-editor")
        app.buttons["design-overlay"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 10))
        looksInFullScreen(in: app, named: "full-screen-designer")
        app.buttons["Done"].tap()
        app.buttons["export"].tap()
        XCTAssertTrue(app.buttons["export-video"].waitForExistence(timeout: 10))
        looksInFullScreen(in: app, named: "full-screen-export")
    }

    func testFillsTheScreenSideways() {
        XCUIDevice.shared.orientation = .landscapeLeft
        looksInFullScreen(in: openSample(), named: "full-screen-sideways")
    }
}

extension XCTestCase {
    /// The editor with the small made-up movie.
    @MainActor
    func openSample(language: String = "en") -> XCUIApplication {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(\(language))", "-AppleLocale", language == "sv" ? "sv_SE" : "en_US", "--in-memory-library",
            "--sample-video", repository.appending(path: "Fixtures/Synthetic/sample.mov").path
        ]
        app.launch()
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 10))
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.otherElements["timeline"].waitForExistence(timeout: 20))
        return app
    }
}
