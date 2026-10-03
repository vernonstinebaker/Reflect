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
        // Seed a deterministic three-note linked graph.
        let fm = FileManager.default
        try? fm.removeItem(at: graphFolder)
        let notes = graphFolder.appendingPathComponent("notes", isDirectory: true)
        try fm.createDirectory(at: notes, withIntermediateDirectories: true)

        try write("# Babbage\n\nDesigned the [[Analytical Engine]]. Wrote to [[Ada Lovelace]].\n\n#history\n",
                  to: notes.appendingPathComponent("babbage.md"))
        try write("# Ada Lovelace\n\nProgrammed the [[Analytical Engine]]. See [[Babbage]].\n\n#history\n",
                  to: notes.appendingPathComponent("ada-lovelace.md"))
        try write("# Analytical Engine\n\nThe machine by [[Babbage]] and programmed by [[Ada Lovelace]].\n\n#computing\n",
                  to: notes.appendingPathComponent("analytical-engine.md"))
    }

    private func write(_ text: String, to url: URL) throws {
        try text.write(to: url, atomically: true, encoding: .utf8)
    }

    /// Navigate by tapping the sidebar row — the same interaction a user
    /// performs.
    @MainActor
    private func openNoteViaSidebar(_ app: XCUIApplication, title: String) {
        let row = app.buttons[title].firstMatch
        XCTAssertTrue(row.waitForExistence(timeout: 10), "note row should exist: \(title)")
        row.tap()
    }

    @MainActor
    func testSidebarOpensNote() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        openNoteViaSidebar(app, title: "Babbage")
        // The synthetic tap on a custom LazyVStack row is unreliable on
        // macOS — retry once via coordinate if the editor didn't open.
        if !app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 5) {
            let row = app.buttons["Babbage"].firstMatch
            if row.exists {
                let frame = row.frame
                app.coordinate(withNormalizedOffset: .zero)
                    .withOffset(CGVector(dx: frame.midX, dy: frame.midY))
                    .tap()
            }
        }
        XCTAssertTrue(app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 10),
                      "editor should open the note")
    }

    @MainActor
    func testGraphPane() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        app.buttons["Graph"].firstMatch.tap()
        XCTAssertTrue(app.buttons["Ada Lovelace"].firstMatch.waitForExistence(timeout: 10),
                      "graph nodes should be exposed with the note title")
    }
}
