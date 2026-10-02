import XCTest

/// Background UI verification: run via
///   xcodebuild -scheme UITests -destination "platform=macOS" test
/// The app launches with an isolated, test-seeded graph folder (see
/// GraphLocation.uiTestArgument), so tests are deterministic regardless of
/// the user's real notes.
final class ReflectUITests: XCTestCase {
    private var graphFolder: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("ReflectGraph-UITest", isDirectory: true)
    }

    override func setUpWithError() throws {
        continueAfterFailure = false
        // Seed a deterministic three-note graph with wiki links.
        let fm = FileManager.default
        try? fm.removeItem(at: graphFolder)
        let notes = graphFolder.appendingPathComponent("notes", isDirectory: true)
        try fm.createDirectory(at: notes, withIntermediateDirectories: true)

        try write("# Babbage\n\nDesigned the [[Analytical Engine]]. Wrote to [[Ada Lovelace]].\n\n#history\n",
                  to: notes.appendingPathComponent("babbage.md"))
        try write("# Ada Lovelace\n\nProgrammed the [[Analytical Engine]]. See [[Babbage]].\n\n#history\n",
                  to: notes.appendingPathComponent("ada-lovelace.md"))
        try write("# Analytical Engine\n\nThe general-purpose machine by [[Babbage]] and programmed by [[Ada Lovelace]].\n\n#computing\n",
                  to: notes.appendingPathComponent("analytical-engine.md"))
    }

    private func write(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    @MainActor
    func testDebugHierarchy() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()
        sleep(3)
        try? app.debugDescription.write(
            to: URL(fileURLWithPath: "/tmp/reflect-ui-hierarchy.txt"),
            atomically: true, encoding: .utf8)
    }

    @MainActor
    func testSidebarToNote() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        let row = app.buttons["Babbage"].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 5), "sidebar note row should be labeled")
        row.tap()

        XCTAssertTrue(app.staticTexts["Babbage // Charles Babbage"]
            .firstMatch.waitForExistence(timeout: 3), "editor should open the note")
    }

    @MainActor
    func testGraphPane() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        app.buttons["Graph"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Ada Lovelace"].firstMatch.waitForExistence(timeout: 5),
                      "graph nodes should be exposed with the note title")
    }

    @MainActor
    func testPreviewLinkNavigates() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        app.buttons["Babbage"].firstMatch.tap()
        XCTAssertTrue(app.staticTexts["Babbage"]
            .firstMatch.waitForExistence(timeout: 3))
        app.typeKey("e", modifierFlags: .command) // preview

        let link = app.links.matching(NSPredicate(
            format: "label CONTAINS 'Analytical Engine'"
        )).firstMatch
        XCTAssertTrue(link.waitForExistence(timeout: 5), "preview should expose the wiki link")
        link.tap()

        XCTAssertTrue(app.staticTexts["Analytical Engine"]
            .firstMatch.waitForExistence(timeout: 5), "link should navigate to the target note")
    }
}
