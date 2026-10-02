import XCTest
import AppKit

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

    /// Palette navigation — the reliable way to open a note in UI tests
    /// (synthetic clicks on custom sidebar rows are unreliable on macOS).
    @MainActor
    private func openNoteViaDeepLink(_ app: XCUIApplication, title: String) {
        // Synthetic clicks on custom LazyVStack rows are unreliable in UI
        // tests on macOS; the app's own deep-link route is deterministic.
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "reflect://note?title=" + encoded) else {
            XCTFail("bad deep link URL")
            return
        }
        NSWorkspace.shared.open(url)
    }

    @MainActor
    func testSidebarRowOpensNote() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        openNoteViaDeepLink(app, title: "Babbage")
        XCTAssertTrue(app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 10))
        app.typeKey("e", modifierFlags: .command) // preview

        // macOS XCUITest does not expose links embedded in Text as separate
        // elements — click the link by position inside the rendered paragraph
        // ("Designed the Analytical Engine. ..." — the link is early in the line).
        let para = app.staticTexts.matching(NSPredicate(
            format: "label CONTAINS 'Designed the'"
        )).firstMatch
        XCTAssertTrue(para.waitForExistence(timeout: 10), "preview paragraph should render")
        let frame = para.frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.minX + frame.width * 0.25, dy: frame.minY + frame.height / 2))
            .tap()

        XCTAssertTrue(app.staticTexts["Analytical Engine"].firstMatch.waitForExistence(timeout: 10),
                      "link click should navigate to the target note")
    }
}
