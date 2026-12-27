import XCTest

@MainActor
final class AppShellTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(language: String) -> XCUIApplication {
        let app = XCUIApplication()
        // The in-memory library keeps the tests apart from each other and from real sessions.
        app.launchArguments = ["-AppleLanguages", "(\(language))", "--in-memory-library"]
        app.launch()
        return app
    }

    func testStartsWithAnEmptyLibraryInBothOrientations() {
        let app = launch(language: "en")
        for orientation in [UIDeviceOrientation.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            XCTAssertTrue(app.staticTexts["No sessions yet"].waitForExistence(timeout: 10))
            XCTAssertTrue(app.buttons["about"].isHittable)
            attachScreenshot(named: "library-\(orientation.rawValue)")
        }
    }

    func testAboutShowsTheVersion() {
        let app = launch(language: "en")
        app.buttons["about"].tap()
        let version = app.staticTexts["version"]
        XCTAssertTrue(version.waitForExistence(timeout: 10))
        XCTAssertNotNil(version.label.firstMatch(of: /\d+\.\d+\.\d+/))
        attachScreenshot(named: "about")
    }

    func testIsTranslatedToSwedish() {
        let app = launch(language: "sv")
        XCTAssertTrue(app.staticTexts["Inga pass ännu"].waitForExistence(timeout: 10))
        attachScreenshot(named: "library-sv")
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
