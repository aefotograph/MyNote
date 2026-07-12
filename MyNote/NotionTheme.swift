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

extension Color {
    /// The page you write on (light: paper white / dark: JET black, easy on OLED eyes)
    static let notionPaper = dynamicColor(light: 0xFFFFFF, dark: 0x000000)
    /// The sidebar (light: Notion's warm gray / dark: barely-lifted black)
    static let notionSidebar = dynamicColor(light: 0xF7F6F3, dark: 0x0C0C0C)
    /// Gentle highlight for hovered/selected things
    static let notionHover = dynamicColor(light: 0xEFEFEE, dark: 0x1A1A1A)
    /// Hairline borders — visible but never loud
    static let notionBorder = dynamicColor(light: 0xE9E9E7, dark: 0x1F1F1F)
    /// Main text — charcoal in light, SOFT white in dark
    /// (never pure white on pure black: that glow strains eyes)
    static let notionText = dynamicColor(light: 0x37352F, dark: 0xDEDEDC)
    /// Quiet gray text
    static let notionSecondaryText = dynamicColor(light: 0x787774, dark: 0x8F8F8F)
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
