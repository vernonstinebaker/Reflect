import Foundation
import Testing
@testable import Reflect

@Suite("VersionDisplay")
struct VersionDisplayTests {
    @Test("formats the build date according to the locale")
    func localeFormatting() {
        let en = VersionDisplay.formatted(
            marketingVersion: "2026-10-03", commit: "71e5174", locale: Locale(identifier: "en_US"))
        #expect(en == "October 3, 2026 (71e5174)")

        let de = VersionDisplay.formatted(
            marketingVersion: "2026-10-03", commit: "71e5174", locale: Locale(identifier: "de_DE"))
        #expect(de == "3. Oktober 2026 (71e5174)")

        let jp = VersionDisplay.formatted(
            marketingVersion: "2026-10-03", commit: "71e5174", locale: Locale(identifier: "ja_JP"))
        #expect(jp == "2026年10月3日 (71e5174)")
    }

    @Test("displayed date is independent of the device time zone")
    func timeZoneStability() {
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        var la = Calendar(identifier: .gregorian)
        la.timeZone = TimeZone(identifier: "America/Los_Angeles")!

        let inUTC = VersionDisplay.formatted(
            marketingVersion: "2026-10-03", commit: "71e5174",
            locale: Locale(identifier: "en_US"), calendar: utc)
        let inLA = VersionDisplay.formatted(
            marketingVersion: "2026-10-03", commit: "71e5174",
            locale: Locale(identifier: "en_US"), calendar: la)
        // Same build version string must render as the same calendar date
        // everywhere (only the wording may localize).
        #expect(inUTC == inLA)
        #expect(inUTC == "October 3, 2026 (71e5174)")
    }

    @Test("unparseable version falls back to the raw string")
    func fallback() {
        let out = VersionDisplay.formatted(
            marketingVersion: "1.0", commit: "abc1234", locale: Locale(identifier: "en_US"))
        #expect(out == "1.0 (abc1234)")
    }

    @Test("empty commit omits the parentheses")
    func emptyCommit() {
        let out = VersionDisplay.formatted(
            marketingVersion: "2026-10-03", commit: "", locale: Locale(identifier: "en_US"))
        #expect(out == "October 3, 2026")
    }
}
