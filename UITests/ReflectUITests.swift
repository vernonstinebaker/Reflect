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
        // Synthetic taps on custom LazyVStack rows don't register in the
        // SSH automation session (they do in real sessions) — skip headless
        // runs; execute with REFLECT_UI_FOREGROUND=1 on a real session.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["REFLECT_UI_FOREGROUND"] != nil,
                          "sidebar-row tap needs a real (foreground) session")
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        openNoteViaSidebar(app, title: "Babbage")
        // The synthetic tap on a custom LazyVStack row is unreliable on
        // macOS — retry via an element-relative coordinate if the editor
        // didn't open (absolute frame math breaks on unrealized rows).
        if !app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 5) {
            let row = app.buttons["Babbage"].firstMatch
            if row.exists {
                row.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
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

    @MainActor
    private func openNoteViaDeepLink(_ app: XCUIApplication, title: String) {
        // Sidebar row taps are flaky for the automation session; the app's
        // own deep-link route is deterministic and exercises the same
        // in-window navigation a wiki-link click uses.
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "reflect://note?title=" + encoded) else {
            XCTFail("bad deep link URL")
            return
        }
        XCTAssertTrue(app.waitForExistence(timeout: 10))
        NSWorkspace.shared.open(url)
    }

    @MainActor
    func testPreviewLinkNavigates() throws {
        // Headless runs skip this: synthetic clicks on Text-embedded
        // AttributedString links don't register over the SSH automation
        // session, and SwiftUI's a11y link rotor makes subtree queries
        // pathological (see PLAN Phase 40). The navigation route itself is
        // covered by the deep-link tests. Run in a foreground session with
        // REFLECT_UI_PREVIEW_LINK=1 to exercise the click-through.
        try XCTSkipUnless(ProcessInfo.processInfo.environment["REFLECT_UI_FOREGROUND"] != nil,
                          "preview-link click-through needs a foreground session")
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        openNoteViaDeepLink(app, title: "Babbage")
        XCTAssertTrue(app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 10))

        // ⌘E does not reach the app through the automation HID path here —
        // toggle preview with the eye button via an element-relative
        // coordinate tap (absolute synthetic taps on custom header buttons
        // don't register in the SSH session).
        let eyeBtn = app.buttons["eye"].firstMatch
        XCTAssertTrue(eyeBtn.waitForExistence(timeout: 5), "eye button should exist")
        eyeBtn.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.5)).tap()
        sleep(2)

        // macOS XCUITest does not expose links embedded in a Text's
        // AttributedString as separate elements — click the link by position.
        // Subtree queries are pathological once linked Texts exist (SwiftUI
        // resolves the a11y link rotor for every text walked), and
        // app.windows frames can be INFINITY for invisible a11y windows, so
        // anchor geometry to three cheap, known-valid element frames: the
        // header title (pane left, 24pt padding), the paperclip button (pane
        // right, 24pt padding), and the eye button (header bottom). The
        // content column is centered with maxWidth 736 + 24pt padding; the
        // first paragraph sits ~78pt below the header. The link "Analytical
        // Engine" starts ~95pt into "Designed the " and spans ~125pt, so
        // +150pt lands mid-link.
        let title = app.staticTexts["Babbage"].firstMatch
        let clip = app.buttons["paperclip"].firstMatch
        let titleFrame = title.frame
        let clipFrame = clip.frame
        let eyeFrame = eyeBtn.frame
        guard titleFrame.minX.isFinite, clipFrame.maxX.isFinite, eyeFrame.maxY.isFinite else {
            XCTFail("anchor frames invalid: title=\(titleFrame) clip=\(clipFrame) eye=\(eyeFrame)")
            return
        }
        let paneLeft = titleFrame.minX - 24
        let paneWidth = (clipFrame.maxX + 24) - paneLeft
        let columnWidth = min(736, paneWidth - 48)
        let columnLeft = paneLeft + (paneWidth - columnWidth) / 2 + 24
        // app.coordinate() is unusable here (the application element's own
        // frame reads INFINITY in this state) — extrapolate the tap point
        // from the title element's frame instead, which is valid.
        let dx = (columnLeft + 150 - titleFrame.minX) / max(titleFrame.width, 1)
        let dy = (eyeFrame.maxY + 78 - titleFrame.minY) / max(titleFrame.height, 1)
        title.coordinate(withNormalizedOffset: CGVector(dx: dx, dy: dy)).tap()

        // One long poll — each a11y pass over linked texts is slow.
        XCTAssertTrue(app.staticTexts["Analytical Engine"].firstMatch.waitForExistence(timeout: 60),
                      "link click should navigate to the target note")
    }
}
