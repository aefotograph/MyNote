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
    /// The page you write on: warm cream by day, warm ember-black by night
    static var notionPaper: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x140B26))
            : dynamicColor(light: 0xFBF6EC, dark: 0x141110)
    }
    /// The sidebar: toasted cream / warm charcoal
    static var notionSidebar: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x1D1136))
            : dynamicColor(light: 0xF1E7D3, dark: 0x1C1714)
    }
    /// Gentle highlight for hovered/selected things
    static var notionHover: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x2E1B52))
            : dynamicColor(light: 0xE7DAC0, dark: 0x2A221C)
    }
    /// Hairline borders — like pencil lines on kraft paper
    static var notionBorder: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0x3D2A66))
            : dynamicColor(light: 0xD8C8A8, dark: 0x342A22)
    }
    /// Main text: warm espresso / warm parchment
    static var notionText: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0xF0E7FF))
            : dynamicColor(light: 0x3B2E24, dark: 0xEDE3D4)
    }
    /// Quiet text: faded brown ink
    static var notionSecondaryText: Color {
        RoyalTheme.isOn
            ? Color(nsColor: NSColor(hexValue: 0xB9A6E0))
            : dynamicColor(light: 0x8A7660, dark: 0xA3937F)
    }

    /// The signature burnt-orange accent (buttons, selection, toggles)
    static let retroAccent = dynamicColor(light: 0xC45830, dark: 0xE8712F)

    /// Royal accents — only shine in god mode
    static let royalPurple = Color(red: 0.62, green: 0.40, blue: 1.0)
    static let royalGold = Color(red: 1.0, green: 0.85, blue: 0.40)
}

// MARK: - Writing rules — gentle notebook lines on the paper
struct RuledLines: View {
    var spacing: CGFloat = 30

    var body: some View {
        GeometryReader { geo in
            Path { path in
                var y = spacing
                while y < geo.size.height {
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: geo.size.width, y: y))
                    y += spacing
                }
            }
            .stroke(Color.notionBorder.opacity(0.55), lineWidth: 1)
        }
        .allowsHitTesting(false)   // lines never block your clicks
        .accessibilityHidden(true)
    }
}

// MARK: - Retro stripes — the app's signature flourish
struct RetroStripes: View {
    private let colors: [Color] = [
        Color(nsColor: NSColor(hexValue: 0x7A3E2C)),
        Color(nsColor: NSColor(hexValue: 0xC45830)),
        Color(nsColor: NSColor(hexValue: 0xE8913A)),
        Color(nsColor: NSColor(hexValue: 0xF2BE54)),
        Color(nsColor: NSColor(hexValue: 0x3A7A76)),
    ]

    var body: some View {
        VStack(spacing: 0) {
            ForEach(0..<colors.count, id: \.self) { i in
                colors[i].frame(height: 3)
            }
        }
        .accessibilityHidden(true)
    }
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
