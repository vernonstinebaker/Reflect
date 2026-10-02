import Testing
import SwiftUI
@testable import Reflect

@Suite("ThemeTokens")
struct ThemeTokenTests {
    @Test("light appearance matches the reference design tokens")
    func lightValues() {
        #expect(Theme.rgba(.surface, appearance: .light) == RGBA(hex: 0xFFFFFF))
        #expect(Theme.rgba(.surfaceSunken, appearance: .light) == RGBA(hex: 0xF9FAFB))
        #expect(Theme.rgba(.surfaceApp, appearance: .light) == RGBA(hex: 0xF8FAFA))
        #expect(Theme.rgba(.text, appearance: .light) == RGBA(hex: 0x111827))
        #expect(Theme.rgba(.textSecondary, appearance: .light) == RGBA(hex: 0x6B7280))
        #expect(Theme.rgba(.textMuted, appearance: .light) == RGBA(hex: 0x9CA3AF))
        #expect(Theme.rgba(.accent, appearance: .light) == RGBA(hex: 0x4F46E5))
        #expect(Theme.rgba(.accentSoft, appearance: .light) == RGBA(hex: 0xE0E7FF))
        #expect(Theme.rgba(.accentSoftText, appearance: .light) == RGBA(hex: 0x4338CA))
        #expect(Theme.rgba(.codeBackground, appearance: .light) == RGBA(hex: 0xF3F4F6))
        #expect(Theme.rgba(.graphEdge, appearance: .light) == RGBA(hex: 0xD1D5DB))
    }

    @Test("dark appearance matches the deep-navy canvas")
    func darkValues() {
        #expect(Theme.rgba(.surface, appearance: .dark) == RGBA(hex: 0x111827))
        #expect(Theme.rgba(.surfaceSunken, appearance: .dark) == RGBA(hex: 0x0B0F1A))
        #expect(Theme.rgba(.surfaceApp, appearance: .dark) == RGBA(hex: 0x0A0D14))
        #expect(Theme.rgba(.text, appearance: .dark) == RGBA(hex: 0xE5E7EB))
        #expect(Theme.rgba(.textSecondary, appearance: .dark) == RGBA(hex: 0x9CA3AF))
        #expect(Theme.rgba(.textMuted, appearance: .dark) == RGBA(hex: 0x6B7280))
        #expect(Theme.rgba(.accent, appearance: .dark) == RGBA(hex: 0x6366F1))
        #expect(Theme.rgba(.accentSoft, appearance: .dark) == RGBA(hex: 0x312E81))
        #expect(Theme.rgba(.accentSoftText, appearance: .dark) == RGBA(hex: 0xA5B4FC))
        #expect(Theme.rgba(.codeBackground, appearance: .dark) == RGBA(hex: 0x1F2937))
        #expect(Theme.rgba(.graphEdge, appearance: .dark) == RGBA(hex: 0x4B5563))
    }

    @Test("every semantic key resolves in both appearances")
    func exhaustive() {
        for key in ThemeColorKey.allCases {
            for appearance in [ColorScheme.light, .dark] {
                let value = Theme.rgba(key, appearance: appearance)
                #expect(value.red <= 255 && value.green <= 255 && value.blue <= 255)
            }
        }
        #expect(ThemeColorKey.allCases.count >= 11)
    }

    @Test("indigo ramp keeps brand anchors")
    func ramp() {
        #expect(RGBA(hex: 0x4F46E5).red == 0x4F)
        #expect(RGBA(hex: 0x6366F1).blue == 0xF1)
    }
}
