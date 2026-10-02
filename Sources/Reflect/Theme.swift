import SwiftUI

#if canImport(UIKit)
import UIKit
#else
import AppKit
#endif

public enum ThemeColorKey: CaseIterable {
    case surface
    case surfaceSunken
    case surfaceApp
    case text
    case textSecondary
    case textMuted
    case border
    case accent
    case accentSoft
    case accentSoftText
    case codeBackground
    case graphEdge
}

public struct RGBA: Equatable {
    public let red: UInt8
    public let green: UInt8
    public let blue: UInt8

    public init(hex: UInt32) {
        red = UInt8((hex >> 16) & 0xFF)
        green = UInt8((hex >> 8) & 0xFF)
        blue = UInt8(hex & 0xFF)
    }

    public init(red: UInt8, green: UInt8, blue: UInt8) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    public var color: Color {
        Color(.sRGB, red: Double(red) / 255, green: Double(green) / 255, blue: Double(blue) / 255, opacity: 1)
    }
}

public enum Theme {
    // Semantic tokens from the reference design system: light mirrors the
    // near-white canvas with indigo-600 brand; dark is the deep-navy canvas
    // with indigo-500 as the dark-mode brand.
    public static func rgba(_ key: ThemeColorKey, appearance: ColorScheme) -> RGBA {
        let dark = appearance == .dark
        switch key {
        case .surface:
            return dark ? RGBA(hex: 0x111827) : RGBA(hex: 0xFFFFFF)
        case .surfaceSunken:
            return dark ? RGBA(hex: 0x0B0F1A) : RGBA(hex: 0xF9FAFB)
        case .surfaceApp:
            return dark ? RGBA(hex: 0x0A0D14) : RGBA(hex: 0xF8FAFA)
        case .text:
            return dark ? RGBA(hex: 0xE5E7EB) : RGBA(hex: 0x111827)
        case .textSecondary:
            return dark ? RGBA(hex: 0x9CA3AF) : RGBA(hex: 0x6B7280)
        case .textMuted:
            return dark ? RGBA(hex: 0x6B7280) : RGBA(hex: 0x9CA3AF)
        case .border:
            return dark ? RGBA(hex: 0x1F2937) : RGBA(hex: 0xF3F4F6)
        case .accent:
            return dark ? RGBA(hex: 0x6366F1) : RGBA(hex: 0x4F46E5)
        case .accentSoft:
            return dark ? RGBA(hex: 0x312E81) : RGBA(hex: 0xE0E7FF)
        case .accentSoftText:
            return dark ? RGBA(hex: 0xA5B4FC) : RGBA(hex: 0x4338CA)
        case .codeBackground:
            return dark ? RGBA(hex: 0x1F2937) : RGBA(hex: 0xF3F4F6)
        case .graphEdge:
            // The reference draws graph lines in raw coolgray-300 (#d1d5db);
            // that vanishes on the dark canvas, so dark mode uses coolgray-600.
            return dark ? RGBA(hex: 0x4B5563) : RGBA(hex: 0xD1D5DB)
        }
    }

    public static let surface = dynamic(.surface)
    public static let surfaceSunken = dynamic(.surfaceSunken)
    public static let surfaceApp = dynamic(.surfaceApp)
    public static let text = dynamic(.text)
    public static let textSecondary = dynamic(.textSecondary)
    public static let textMuted = dynamic(.textMuted)
    public static let border = dynamic(.border)
    public static let accent = dynamic(.accent)
    public static let accentSoft = dynamic(.accentSoft)
    public static let accentSoftText = dynamic(.accentSoftText)
    public static let codeBackground = dynamic(.codeBackground)

    // Legacy names kept for existing call sites.
    public static let indigo500 = RGBA(hex: 0x6366F1).color
    public static let indigo600 = RGBA(hex: 0x4F46E5).color
    public static let coolgray100 = dynamic(.codeBackground)
    public static let coolgray300 = dynamic(.graphEdge)
    public static let coolgray800 = dynamic(.text)

    public static let radius: CGFloat = 8
    public static let radiusSm: CGFloat = 4
    public static let radiusFull: CGFloat = 9999

    private static func dynamic(_ key: ThemeColorKey) -> Color {
        #if canImport(UIKit)
        Color(UIColor { trait in
            let scheme: ColorScheme = trait.userInterfaceStyle == .dark ? .dark : .light
            return UIColor(rgba(key, appearance: scheme).color)
        })
        #else
        Color(NSColor(name: nil) { appearance in
            let best = appearance.bestMatch(from: [.darkAqua, .aqua]) ?? .aqua
            let scheme: ColorScheme = best == .darkAqua ? .dark : .light
            return NSColor(rgba(key, appearance: scheme).color)
        })
        #endif
    }
}
