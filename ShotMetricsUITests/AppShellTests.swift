import XCTest

@MainActor
final class AppShellTests: XCTestCase {
    override func setUp() async throws {
        continueAfterFailure = false
    }

    override func tearDown() async throws {
        XCUIDevice.shared.orientation = .portrait
    }

    private func launch(language: String, with arguments: [String] = []) -> XCUIApplication {
        let app = XCUIApplication()
        // The in-memory library keeps the tests apart from each other and from real sessions.
        // The region decides the decimal separator.
        let region = language == "sv" ? "sv_SE" : "en_US"
        app.launchArguments = ["-AppleLanguages", "(\(language))", "-AppleLocale", region, "--in-memory-library"] + arguments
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

    func testShowsTheTimesOfAnImportedVideo() {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = repository.appending(path: "Fixtures/Synthetic/sample.mov").path
        let app = launch(language: "en", with: ["--sample-video", sample])
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
        app.cells.firstMatch.tap()
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].waitForExistence(timeout: 20))
        XCTAssertTrue(app.buttons["Shot 4, 2.85 seconds, split 0.25"].exists)
        attachScreenshot(named: "results")

        app.buttons["Shot 2, 1.75 seconds, split 0.25"].swipeLeft()
        app.buttons["Delete"].tap()
        XCTAssertTrue(app.buttons["Shot 2, 2.60 seconds, split 1.10"].waitForExistence(timeout: 5))

        XCUIDevice.shared.orientation = .landscapeLeft
        XCTAssertTrue(app.buttons["Shot 1, 1.50 seconds, split 1.50"].waitForExistence(timeout: 5))
        attachScreenshot(named: "results-landscape")
    }

    func testFilmsARunAndShowsItsTimes() {
        let repository = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
        let sample = repository.appending(path: "Fixtures/Synthetic/sample.mov").path
        let app = launch(language: "en", with: ["--fake-camera", sample])
        XCTAssertTrue(app.buttons["record-run"].waitForExistence(timeout: 10))
        app.buttons["record-run"].tap()
        XCTAssertTrue(app.buttons["record"].waitForExistence(timeout: 10))
        attachScreenshot(named: "recorder")
        app.buttons["record"].tap()
        let numbers = app.descendants(matching: .any)["live-numbers"]
        XCTAssertTrue(numbers.waitForExistence(timeout: 5))
        let counted = expectation(for: NSPredicate(format: "label CONTAINS 'Shots: 4'"), evaluatedWith: numbers)
        wait(for: [counted], timeout: 10)
        attachScreenshot(named: "recording")
        app.buttons["record"].tap()
        XCTAssertTrue(app.buttons["Shot 4, 2.85 seconds, split 0.25"].waitForExistence(timeout: 15))
    }

    private func attachScreenshot(named name: String) {
        let attachment = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
