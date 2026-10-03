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

    /// Deep-link navigation — synthetic clicks on custom LazyVStack rows are
    /// unreliable in UI tests on macOS; the app's own deep-link route is
    /// deterministic.
    @MainActor
    private func openNoteViaDeepLink(_ app: XCUIApplication, title: String) {
        guard let encoded = title.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed),
              let url = URL(string: "reflect://note?title=" + encoded) else {
            XCTFail("bad deep link URL")
            return
        }
        NSWorkspace.shared.open(url)
    }

    /// Failure diagnostics: what the UI actually exposed.
    @MainActor
    private func debugUI(_ app: XCUIApplication) -> String {
        app.debugDescription
            .split(separator: "\n")
            .filter { $0.contains("Button") || $0.contains("StaticText") }
            .prefix(30)
            .joined(separator: "\n")
    }

    @MainActor
    func testDeepLinkOpensNote() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        openNoteViaDeepLink(app, title: "Babbage")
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
    func testPreviewLinkNavigates() throws {
        let app = XCUIApplication()
        app.launchArguments += ["-uitest-temp-graph"]
        app.launch()

        openNoteViaDeepLink(app, title: "Babbage")
        XCTAssertTrue(app.staticTexts["Babbage"].firstMatch.waitForExistence(timeout: 10))
        let eyeBtn = app.buttons["eye"].firstMatch
        if !eyeBtn.exists {
            let dump = app.debugDescription
            let path = URL(fileURLWithPath: NSTemporaryDirectory())
                .appendingPathComponent("reflect-editor-a11y.txt")
            try? dump.write(to: path, atomically: true, encoding: .utf8)
            XCTFail("no eye button — dumped to \(path.path)")
            return
        }
        eyeBtn.tap() // preview
        sleep(2)

        // macOS XCUITest does not expose links embedded in Text as separate
        // elements — click the link by position inside the rendered paragraph
        // ("Designed the Analytical Engine. ..." — the link is early in the line).
        let para = app.descendants(matching: .any).matching(NSPredicate(
            format: "label CONTAINS 'Designed the'"
        )).firstMatch
        if !para.waitForExistence(timeout: 5) {
            let hierarchy = app.debugDescription
            let paths = [graphFolder.appendingPathComponent("preview-a11y.txt"),
                         URL(fileURLWithPath: "/tmp/reflect-preview-a11y.txt")]
            for path in paths {
                try? hierarchy.write(to: path, atomically: true, encoding: .utf8)
            }
        }
        if !para.waitForExistence(timeout: 10) {
            let hierarchy = app.debugDescription
            try? hierarchy.write(to: graphFolder.appendingPathComponent("preview-a11y.txt"),
                                 atomically: true, encoding: .utf8)
            XCTFail("STAGE2: preview paragraph not found — a11y dumped")
            return
        }
        let frame = para.frame
        app.coordinate(withNormalizedOffset: .zero)
            .withOffset(CGVector(dx: frame.minX + frame.width * 0.25, dy: frame.minY + frame.height / 2))
            .tap()

        if !app.staticTexts["Analytical Engine"].firstMatch.waitForExistence(timeout: 10) {
            XCTFail("STAGE3: link click did not navigate")
        }
    }
}
