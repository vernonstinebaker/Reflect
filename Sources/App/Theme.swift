import SwiftUI

enum Theme {
    static let indigo500 = Color(hex: 0x6366f1)
    static let indigo600 = Color(hex: 0x4f46e5)
    static let coolgray50 = Color(hex: 0xf9fafb)
    static let coolgray100 = Color(hex: 0xf3f4f6)
    static let coolgray200 = Color(hex: 0xe5e7eb)
    static let coolgray300 = Color(hex: 0xd1d5db)
    static let coolgray400 = Color(hex: 0x9ca3af)
    static let coolgray500 = Color(hex: 0x6b7280)
    static let coolgray600 = Color(hex: 0x4b5563)
    static let coolgray700 = Color(hex: 0x374151)
    static let coolgray800 = Color(hex: 0x1f2937)
    static let coolgray900 = Color(hex: 0x111827)
    static let surface = Color.white
    static let surfaceSunken = Color(hex: 0xf9fafb)
    static let surfaceApp = Color(hex: 0xf8fafa)
    static let text = Color(hex: 0x111827)
    static let textSecondary = Color(hex: 0x6b7280)
    static let textMuted = Color(hex: 0x9ca3af)
    static let border = Color(hex: 0xf3f4f6)
    static let accent = Color(hex: 0x4f46e5)
    static let accentSoft = Color(hex: 0xe0e7ff)
    static let accentSoftText = Color(hex: 0x4338ca)
    static let radius: CGFloat = 8
    static let radiusSm: CGFloat = 4
    static let radiusFull: CGFloat = 9999
}

extension Color {
    init(hex: UInt, opacity: Double = 1) {
        self.init(
            .sRGB,
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255,
            opacity: opacity
        )
    }
}
