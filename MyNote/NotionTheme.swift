import SwiftUI
import AppKit

// MARK: - Notion's calm palette
// Warm paper white, soft gray sidebar, charcoal text, hairline borders.
// Every color has a light AND dark version — they switch automatically.

private func dynamicColor(light: UInt32, dark: UInt32) -> Color {
    Color(nsColor: NSColor(name: nil) { appearance in
        let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        return NSColor(hexValue: isDark ? dark : light)
    })
}

// MARK: - The hidden ROYAL side 👑
// Normal users never see this. Those who know the secret keys… do.

@MainActor
enum RoyalTheme {
    static var isOn = false
}

extension Color {
    /// The page you write on (royal: deep amethyst night)
    static var notionPaper: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x140B26))
            : dynamicColor(light: 0xFFFFFF, dark: 0x000000)
    }
    /// The sidebar (royal: velvet purple)
    static var notionSidebar: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x1D1136))
            : dynamicColor(light: 0xF7F6F3, dark: 0x0C0C0C)
    }
    /// Gentle highlight for hovered/selected things
    static var notionHover: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x2E1B52))
            : dynamicColor(light: 0xEFEFEE, dark: 0x1A1A1A)
    }
    /// Hairline borders
    static var notionBorder: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x3D2A66))
            : dynamicColor(light: 0xE9E9E7, dark: 0x1F1F1F)
    }
    /// Main text (royal: moonlit lavender white)
    static var notionText: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0xF0E7FF))
            : dynamicColor(light: 0x37352F, dark: 0xDEDEDC)
    }
    /// Quiet gray text (royal: soft amethyst)
    static var notionSecondaryText: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0xB9A6E0))
            : dynamicColor(light: 0x787774, dark: 0x8F8F8F)
    }

    /// Royal accents — only shine in god mode
    static let royalPurple = Color(red: 0.62, green: 0.40, blue: 1.0)
    static let royalGold = Color(red: 1.0, green: 0.85, blue: 0.40)
}

extension NSColor {
    convenience init(hexValue: UInt32) {
        self.init(
            red: CGFloat((hexValue >> 16) & 0xFF) / 255.0,
            green: CGFloat((hexValue >> 8) & 0xFF) / 255.0,
            blue: CGFloat(hexValue & 0xFF) / 255.0,
            alpha: 1.0
        )
    }
}
