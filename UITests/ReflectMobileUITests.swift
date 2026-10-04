import XCTest

/// iOS smoke tests: launch with the isolated test-seeded graph
/// (-uitest-temp-graph, same fixture as the macOS suite: Babbage,
/// Ada Lovelace, Analytical Engine) and drive the flows a user performs.
final class ReflectMobileUITests: XCTestCase {
    override func setUpWithError() throws {
        continueAfterFailure = false
    }

    private func launch() -> XCUIApplication {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()
        return app
    }

    @MainActor
    func testTabsAndFixtureGraph() throws {
        let app = launch()
        for tab in ["Daily", "Notes", "Tasks", "Graph", "Settings"] {
            XCTAssertTrue(app.tabBars.buttons[tab].waitForExistence(timeout: 10),
                          "tab \(tab) should exist")
        }
        app.tabBars.buttons["Notes"].tap()
        XCTAssertTrue(app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 10),
                      "fixture note should appear in the Notes list")
    }

    @MainActor
    func testOpenExistingNoteOpensPreview() throws {
        let app = launch()
        app.tabBars.buttons["Notes"].tap()
        let row = app.staticTexts["Babbage"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        // Editor header shows the note; existing notes open in View mode
        // (pencil button offered to switch back to editing).
        XCTAssertTrue(app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 10),
                      "editor should show the note title")
        XCTAssertTrue(app.buttons["pencil"].firstMatch.waitForExistence(timeout: 10),
                      "existing notes open in View (preview) mode")
    }

    @MainActor
    func testPaletteSearchOpensNote() throws {
        let app = launch()
        let search = app.buttons["searchButton"].firstMatch
        XCTAssertTrue(search.waitForExistence(timeout: 10), "palette button should exist")
        search.tap()
        let field = app.searchFields.firstMatch
        XCTAssertTrue(field.waitForExistence(timeout: 10))
        field.tap()
        field.typeText("analytical")
        // Row labels concatenate title + subtitle — match with CONTAINS.
        let entry = app.buttons.containing(NSPredicate(
            format: "label BEGINSWITH 'Analytical Engine'"
        )).firstMatch
        XCTAssertTrue(entry.waitForExistence(timeout: 10), "palette should match the note")
        entry.tap()
        XCTAssertTrue(app.staticTexts["Analytical Engine"].firstMatch.waitForExistence(timeout: 10),
                      "palette selection should open the note")
    }

    @MainActor
    func testContextSheetShowsBacklinks() throws {
        let app = launch()
        app.tabBars.buttons["Notes"].tap()
        let row = app.staticTexts["Babbage"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10))
        row.tap()
        let context = app.buttons["contextButton"].firstMatch
        XCTAssertTrue(context.waitForExistence(timeout: 10), "context button should exist")
        context.tap()
        XCTAssertTrue(app.staticTexts["BACKLINKS"].firstMatch.waitForExistence(timeout: 10),
                      "context sheet should show backlinks")
        XCTAssertTrue(app.staticTexts["Analytical Engine"].firstMatch.waitForExistence(timeout: 10),
                      "Babbage's backlink should list Analytical Engine")
    }

    @MainActor
    func testDeepLinkOpensNote() throws {
        let app = launch()
        XCTAssertTrue(app.waitForExistence(timeout: 10))
        guard let url = URL(string: "reflect://note?title=Ada%20Lovelace") else {
            XCTFail("bad URL")
            return
        }
        XCUIDevice.shared.system.open(url)
        XCTAssertTrue(app.staticTexts["Ada Lovelace"].firstMatch.waitForExistence(timeout: 10),
                      "external deep link should open the note in-app")
    }
}
