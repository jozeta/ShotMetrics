import XCTest

/// Finding, describing, copying, playing and removing saved runs, and how they have changed.
@MainActor
final class LibraryTests: XCTestCase {
    override func setUp() async throws { continueAfterFailure = false }

    private func open(_ count: Int, withVideo: Bool = true) -> XCUIApplication {
        let sample = URL(filePath: #filePath).deletingLastPathComponent().deletingLastPathComponent()
            .appending(path: "Fixtures/Synthetic/sample.mov").path
        let app = XCUIApplication()
        app.launchArguments = [
            "-AppleLanguages", "(en)", "-AppleLocale", "en_US", "-librarySort", "newest", "--in-memory-library",
            "--generated-sessions", "\(count)"
        ] + (withVideo ? ["--video-for-generated", sample] : [])
        app.launch()
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 40))
        return app
    }

    private func keep(_ app: XCUIApplication, _ name: String) {
        let screenshot = XCTAttachment(screenshot: app.screenshot())
        screenshot.name = name
        screenshot.lifetime = .keepAlways
        add(screenshot)
    }

    private func choose(_ action: String, in app: XCUIApplication) {
        app.buttons.matching(identifier: "session-actions").firstMatch.tap()
        XCTAssertTrue(app.buttons[action].waitForExistence(timeout: 5))
        app.buttons[action].tap()
    }

    private func text(_ start: String, in app: XCUIApplication) -> XCUIElement {
        app.descendants(matching: .any).matching(NSPredicate(format: "label CONTAINS %@", start)).firstMatch
    }

    func testDescribesFindsCopiesAndDeletesARun() {
        let app = open(4)
        keep(app, "library")
        choose("Name and details", in: app)
        let name = app.textFields["session-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Best one")
        keep(app, "library-details")
        app.buttons["save-details"].tap()
        XCTAssertTrue(text("Best one", in: app).waitForExistence(timeout: 5))

        choose("Duplicate", in: app)
        XCTAssertTrue(text("Sessions: 5 of 5", in: app).waitForExistence(timeout: 5))

        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("best")
        XCTAssertTrue(text("Sessions: 2 of 5", in: app).waitForExistence(timeout: 5))
        choose("Delete", in: app)
        // Nothing happens until the question is answered.
        XCTAssertTrue(app.alerts.firstMatch.waitForExistence(timeout: 5))
        keep(app, "library-delete")
        app.alerts.buttons["Cancel"].tap()
        XCTAssertTrue(text("Sessions: 2 of 5", in: app).waitForExistence(timeout: 5))
        choose("Delete", in: app)
        XCTAssertTrue(app.alerts.buttons["Delete"].waitForExistence(timeout: 5))
        app.alerts.buttons["Delete"].tap()
        XCTAssertTrue(text("Sessions: 1 of 4", in: app).waitForExistence(timeout: 5))
    }

    func testGroupsStagesOfAMatch() {
        let app = open(4)
        app.buttons.matching(identifier: "session-actions").firstMatch.tap()
        app.buttons["Add to a match"].tap()
        app.buttons["New match…"].tap()
        let name = app.textFields["match-name"]
        XCTAssertTrue(name.waitForExistence(timeout: 5))
        name.tap()
        name.typeText("Spring Cup\n")
        app.buttons.matching(identifier: "add-to-match").firstMatch.tap()
        XCTAssertTrue(app.buttons.matching(identifier: "choose-stage").element(boundBy: 1).waitForExistence(timeout: 5))
        keep(app, "match-edit")
        app.buttons["save-match"].tap()

        let match = app.buttons["match"]
        XCTAssertTrue(match.waitForExistence(timeout: 5))
        XCTAssertTrue(text("Stage 1: Bill drill", in: app).exists && text("Stage 2: El Presidente", in: app).exists)
        keep(app, "library-match")
        match.tap()
        XCTAssertTrue(text("Stage 1: Bill drill", in: app).waitForNonExistence(timeout: 5))
        keep(app, "library-match-collapsed")
        // Everything that is found is shown, also in a collapsed match.
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("cup stage 2")
        XCTAssertTrue(text("Stage 2: El Presidente", in: app).waitForExistence(timeout: 5))
    }

    func testPlaysWithAndWithoutTheOverlay() {
        let app = open(1)
        choose("Play", in: app)
        let toggle = app.buttons["full-screen-overlay"], video = app.descendants(matching: .any)["full-screen-video"]
        XCTAssertTrue(video.waitForExistence(timeout: 20))
        // The controls hide after a few seconds of playing. Paused, they stay.
        let play = app.buttons["full-screen-play"]
        for _ in 0..<5 where !play.exists || play.label != "Play" {
            if !play.waitForExistence(timeout: 1) { video.tap() }
            if play.waitForExistence(timeout: 2), play.isHittable, play.label == "Pause" { play.tap() }
        }
        XCTAssertTrue(toggle.waitForExistence(timeout: 5))
        let before = toggle.value as? String
        toggle.tap()
        XCTAssertNotEqual(toggle.value as? String, before)
        keep(app, "library-player")
        app.buttons["full-screen-close"].tap()
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 5))
    }

    /// Scrolls until all of it can be seen.
    private func show(_ identifier: String, in app: XCUIApplication) {
        let element = app.descendants(matching: .any)[identifier].firstMatch
        for _ in 0..<12 where !element.exists || element.frame.maxY > app.frame.maxY - 60 { app.swipeUp(velocity: .slow) }
        XCTAssertTrue(element.exists, identifier)
    }

    func testStatisticsShowNumbersAndCharts() {
        let app = open(30)
        app.buttons["statistics"].tap()
        XCTAssertTrue(app.descendants(matching: .any)["glance"].firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(text("180", in: app).exists)
        keep(app, "statistics-1")
        for (index, chart) in ["shots-chart", "hits-chart", "first-shot-chart", "drills-chart", "fun-facts"].enumerated() {
            show(chart, in: app)
            keep(app, "statistics-\(index + 2)")
        }
    }

    func testTrendsAskForADrillAndOpenARun() {
        let app = open(30)
        app.buttons["statistics"].tap()
        show("trend-chart", in: app)
        app.buttons["trend-metric"].tap()
        app.buttons["Hit factor"].firstMatch.tap()
        // Hit factors of different drills say nothing together.
        XCTAssertTrue(app.buttons["Bill drill"].waitForExistence(timeout: 5))
        XCTAssertFalse(app.descendants(matching: .any)["trend-chart"].exists)
        app.buttons["Bill drill"].tap()
        let chart = app.descendants(matching: .any)["trend-chart"].firstMatch
        XCTAssertTrue(chart.waitForExistence(timeout: 5))
        show("trend-chart", in: app)
        chart.coordinate(withNormalizedOffset: CGVector(dx: 0.4, dy: 0.5)).tap()
        let run = app.buttons["selected-run"]
        XCTAssertTrue(run.waitForExistence(timeout: 5))
        keep(app, "library-trends")
        run.tap()
        XCTAssertTrue(app.otherElements["timeline"].waitForExistence(timeout: 20))
    }

    /// Scrolling, searching and sorting with a large library.
    func testManySessions() {
        let app = open(500)
        for _ in 0..<6 { app.swipeUp(velocity: .fast) }
        for _ in 0..<6 { app.swipeDown(velocity: .fast) }
        app.searchFields.firstMatch.tap()
        app.searchFields.firstMatch.typeText("robin presidente")
        XCTAssertTrue(app.cells.firstMatch.waitForExistence(timeout: 5))
        XCTAssertTrue(text("Robin", in: app).exists)
    }
}
