import XCTest

/// Compares two copies of the made-up recording, from the library to the exported video.
@MainActor
final class ComparisonTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    func testComparesTwoRunsAndExportsThem() {
        let app = launch()
        chooseBoth(app)
        layOut(app)
        lineUpAndPair(app)
        export(app)

        // It is saved, and can be opened again.
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 5))
        app.buttons["import"].tap()
        app.buttons["Compare runs"].tap()
        XCTAssertTrue(app.buttons["saved-comparison"].waitForExistence(timeout: 5))
        app.buttons["saved-comparison"].tap()
        XCTAssertTrue(app.buttons["Sync"].waitForExistence(timeout: 20))
        app.buttons["Sync"].tap()
        XCTAssertTrue(app.buttons["Remove the shift"].waitForExistence(timeout: 5))
    }

    private func chooseBoth(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["import"].waitForExistence(timeout: 10))
        app.buttons["import"].tap()
        app.buttons["Compare runs"].tap()

        let runs = app.buttons.matching(identifier: "choose-run")
        XCTAssertTrue(runs.element(boundBy: 1).waitForExistence(timeout: 5))
        XCTAssertFalse(app.buttons["compare"].isEnabled)
        runs.element(boundBy: 0).tap()
        runs.element(boundBy: 1).tap()
        keep(app, "compare-choose")
        app.buttons["compare"].tap()
    }

    private func layOut(_ app: XCUIApplication) {
        XCTAssertTrue(app.buttons["Ghost"].waitForExistence(timeout: 20))
        keep(app, "compare-layout")
        app.buttons["Stacked"].tap()
        keep(app, "compare-stacked")
        app.buttons["Ghost"].tap()
        XCTAssertTrue(app.sliders["Opacity"].waitForExistence(timeout: 5))
        keep(app, "compare-ghost")
        app.buttons["Side by side"].tap()
    }

    private func lineUpAndPair(_ app: XCUIApplication) {
        // The second one comes later, so it loses.
        app.buttons["Sync"].tap()
        app.buttons["+0.1"].tap()
        XCTAssertTrue(app.buttons["Remove the shift"].waitForExistence(timeout: 5))
        keep(app, "compare-sync")
        app.buttons["Shots"].tap()
        let pairs = app.descendants(matching: .any).matching(NSPredicate(format: "identifier BEGINSWITH 'pair-'"))
        XCTAssertTrue(pairs.element(boundBy: 0).waitForExistence(timeout: 5))
        XCTAssertTrue(pairs.element(boundBy: 0).label.contains("Equal"))
        pairs.element(boundBy: 1).press(forDuration: 1.2)
        app.buttons["Empty place before shot 2 of A"].tap()
        XCTAssertTrue(app.descendants(matching: .any).matching(NSPredicate(
            format: "identifier == 'pair-2' AND label CONTAINS 'No shot'"
        )).firstMatch.waitForExistence(timeout: 5))
        keep(app, "compare-shots")
        app.buttons["Undo"].tap()
        app.buttons["Result"].tap()
        XCTAssertTrue(app.staticTexts["Total time"].waitForExistence(timeout: 5) || app.cells.count > 3)
        keep(app, "compare-result")
    }

    private func export(_ app: XCUIApplication) {
        app.buttons["comparison-overlay"].tap()
        XCTAssertTrue(app.buttons["Templates"].waitForExistence(timeout: 5))
        keep(app, "compare-designer")
        app.buttons["Templates"].tap()
        XCTAssertTrue(app.buttons["Only the time"].waitForExistence(timeout: 5))
        keep(app, "compare-templates")
        app.buttons["Only the time"].tap()
        XCTAssertTrue(app.buttons["Done"].waitForExistence(timeout: 5))
        app.buttons["Done"].tap()

        app.buttons["comparison-export"].tap()
        XCTAssertTrue(app.buttons["export-video"].waitForExistence(timeout: 5))
        keep(app, "compare-export")
        app.buttons["export-video"].tap()
        XCTAssertTrue(app.buttons["share-video"].waitForExistence(timeout: 60))
        app.buttons["Close"].firstMatch.tap()
        XCTAssertTrue(app.buttons["comparison-export"].waitForExistence(timeout: 5))
        app.buttons["Close"].firstMatch.tap()
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov").path
        app.launchArguments = [
            "--in-memory-library", "--sample-video", sample, "--sample-video", sample, "-AppleLanguages", "(en)", "-AppleLocale", "en_US",
            "-NSQuitAlwaysKeepsWindows", "NO"
        ]
        app.launch()
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let attachment = XCTAttachment(screenshot: app.screenshot())
        attachment.name = name
        attachment.lifetime = .keepAlways
        add(attachment)
    }
}
