import AppKit
import SwiftUI

/// Design tokens for the whole app.
///
/// Every view reads colours, radius, type and scale from here. To match a
/// website, edit a preset below (see docs/THEMING.md).
enum ThemePreset: String, CaseIterable, Identifiable, Codable {
    case noir, studio, midnight, paper, nordic, signal
    var id: String { rawValue }
    var label: String {
        switch self {
        case .noir: return "Noir"
        case .studio: return "Studio"
        case .midnight: return "Midnight"
        case .paper: return "Paper"
        case .nordic: return "Nordic"
        case .signal: return "Signal"
        }
    }

    /// (light, dark) hex pairs for each token.
    var palette: Palette {
        switch self {
        case .noir:
            // Editorial dark: pure black, hairline #2A2A2A rules, neutral greys.
            // The accent always comes from the user's colour (Preferences.accentHex).
            return Palette(background: ("#FFFFFF", "#000000"), surface: ("#FAFAFA", "#0A0A0A"),
                           surfaceRaised: ("#F0F0F0", "#141414"), border: ("#E2E2E2", "#2A2A2A"),
                           text: ("#000000", "#EDEDED"), textMuted: ("#5C5C5C", "#8A8A8A"),
                           accent: ("#FF8A00", "#FF8A00"), accentText: ("#000000", "#000000"))
        case .studio:
            return Palette(background: ("#FAFAFA", "#0A0A0B"), surface: ("#FFFFFF", "#141416"),
                           surfaceRaised: ("#F4F4F5", "#1C1C1F"), border: ("#E4E4E7", "#27272A"),
                           text: ("#09090B", "#FAFAFA"), textMuted: ("#71717A", "#A1A1AA"),
                           accent: ("#18181B", "#FAFAFA"), accentText: ("#FFFFFF", "#09090B"))
        case .midnight:
            return Palette(background: ("#F5F7FB", "#070B14"), surface: ("#FFFFFF", "#0E1424"),
                           surfaceRaised: ("#EEF2F9", "#151D33"), border: ("#DCE3F0", "#1F2A44"),
                           text: ("#0B1220", "#E8EEFC"), textMuted: ("#5B6782", "#8B97B5"),
                           accent: ("#3B82F6", "#60A5FA"), accentText: ("#FFFFFF", "#071022"))
        case .paper:
            return Palette(background: ("#F7F4EE", "#151412"), surface: ("#FFFDF9", "#1D1B18"),
                           surfaceRaised: ("#F0EBE1", "#26231F"), border: ("#E3DCCF", "#34302A"),
                           text: ("#1F1B16", "#F2EDE4"), textMuted: ("#7A7064", "#A89E90"),
                           accent: ("#C2410C", "#FB923C"), accentText: ("#FFFFFF", "#1A0F06"))
        case .nordic:
            return Palette(background: ("#F3F6F5", "#0C1211"), surface: ("#FFFFFF", "#121A19"),
                           surfaceRaised: ("#E9EFED", "#1A2422"), border: ("#D5DFDC", "#24312E"),
                           text: ("#0F1A18", "#E6F0ED"), textMuted: ("#5F716C", "#8FA39E"),
                           accent: ("#0F766E", "#2DD4BF"), accentText: ("#FFFFFF", "#04201C"))
        case .signal:
            return Palette(background: ("#FAFAF7", "#0B0B0A"), surface: ("#FFFFFF", "#151513"),
                           surfaceRaised: ("#F2F2EC", "#1E1E1B"), border: ("#E2E2D8", "#2C2C27"),
                           text: ("#111110", "#F5F5F0"), textMuted: ("#6E6E66", "#A3A39A"),
                           accent: ("#EAB308", "#FACC15"), accentText: ("#111110", "#111110"))
        }
    }
}

struct Palette {
    typealias Pair = (light: String, dark: String)
    var background: Pair, surface: Pair, surfaceRaised: Pair, border: Pair
    var text: Pair, textMuted: Pair, accent: Pair, accentText: Pair
}

struct Theme {
    var background: Color
    var surface: Color
    var surfaceRaised: Color
    var border: Color
    var text: Color
    var textMuted: Color
    var accent: Color
    var accentText: Color
    var success: Color = Color(nsColor: .systemGreen)
    var warning: Color = Color(nsColor: .systemOrange)
    var danger: Color = Color(red: 1.0, green: 0.23, blue: 0.27)
    var radius: CGFloat
    var fontDesign: Font.Design
    var compact: Bool
    /// UI scale (1 = default). The detail pane grows/shrinks this with the window.
    var scale: CGFloat = 1

    var spacing: CGFloat { (compact ? 10 : 16) * scale }
    var padding: CGFloat { (compact ? 12 : 20) * scale }
    var smallRadius: CGFloat { max(4, radius * 0.6) }

    static func make(from prefs: Preferences) -> Theme {
        let preset = ThemePreset(rawValue: prefs.themePreset) ?? .noir
        let p = preset.palette
        // One accent everywhere: the colour picked with the wheel in the top bar.
        let custom = NSColor(hex: prefs.accentHex) ?? NSColor(hex: p.accent.dark)!
        let accent = Color(nsColor: custom)
        let accentText: Color = custom.prefersDarkText ? .black : .white
        let design: Font.Design = {
            switch prefs.fontStyle {
            case .standard: return .default
            case .rounded: return .rounded
            case .monospaced: return .monospaced
            case .serif: return .serif
            }
        }()
        return Theme(background: .dynamic(p.background), surface: .dynamic(p.surface),
                     surfaceRaised: .dynamic(p.surfaceRaised), border: .dynamic(p.border),
                     text: .dynamic(p.text), textMuted: .dynamic(p.textMuted),
                     accent: accent, accentText: accentText, success: accent,
                     radius: prefs.cornerRadius, fontDesign: design, compact: prefs.compact)
    }

    static let fallback = Theme.make(from: Preferences())

    func scaled(_ s: CGFloat) -> Theme { var t = self; t.scale = s; return t }

    // Type scale
    func font(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size * scale * (compact ? 0.92 : 1), weight: weight, design: fontDesign)
    }

    /// Oversized display type: tight tracking, heavy, the editorial headline.
    func display(_ size: CGFloat, _ weight: Font.Weight = .bold) -> Font {
        .system(size: size * scale, weight: weight, design: fontDesign == .monospaced ? .monospaced : .default)
    }

    /// Letter-spacing for display type (≈ -0.04 em).
    func tightTracking(_ size: CGFloat) -> CGFloat { -0.04 * size * scale }

    /// Corner radius of the macOS window itself, so overlays can sit concentric to it.
    static var windowCornerRadius: CGFloat {
        if #available(macOS 26, *) { return 16 }
        return 10
    }

    /// Monospaced type for labels, ASCII art and data.
    func mono(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        .system(size: size * scale * (compact ? 0.92 : 1), weight: weight, design: .monospaced)
    }
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = Theme.fallback }

extension EnvironmentValues {
    var theme: Theme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

// MARK: - Colour helpers

extension Color {
    /// A colour that follows the current light/dark appearance.
    static func dynamic(_ pair: Palette.Pair) -> Color {
        let light = NSColor(hex: pair.light) ?? .white
        let dark = NSColor(hex: pair.dark) ?? .black
        return Color(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? dark : light
        })
    }
}

extension NSColor {
    convenience init?(hex: String) {
        var s = hex.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        if s.hasPrefix("#") { s.removeFirst() }
        guard s.count == 6 || s.count == 8, let v = UInt64(s, radix: 16) else { return nil }
        let r, g, b, a: CGFloat
        if s.count == 8 {
            r = CGFloat((v >> 24) & 0xFF) / 255; g = CGFloat((v >> 16) & 0xFF) / 255
            b = CGFloat((v >> 8) & 0xFF) / 255; a = CGFloat(v & 0xFF) / 255
        } else {
            r = CGFloat((v >> 16) & 0xFF) / 255; g = CGFloat((v >> 8) & 0xFF) / 255
            b = CGFloat(v & 0xFF) / 255; a = 1
        }
        self.init(srgbRed: r, green: g, blue: b, alpha: a)
    }

    var hexString: String {
        guard let c = usingColorSpace(.sRGB) else { return "#000000" }
        return String(format: "#%02X%02X%02X", Int(round(c.redComponent * 255)),
                      Int(round(c.greenComponent * 255)), Int(round(c.blueComponent * 255)))
    }

    /// Relative luminance check used to pick readable text on top of a colour.
    var prefersDarkText: Bool {
        guard let c = usingColorSpace(.sRGB) else { return false }
        let l = 0.2126 * c.redComponent + 0.7152 * c.greenComponent + 0.0722 * c.blueComponent
        return l > 0.6
    }
}

// MARK: - Backdrop

/// Static artwork behind the UI: a faint accent glow and a dot grid.
/// Drawn by Canvas only when the size changes, so it costs nothing per frame.
struct Backdrop: View {
    @Environment(\.theme) private var theme

    var body: some View {
        Canvas { ctx, size in
            ctx.fill(Path(CGRect(origin: .zero, size: size)), with: .color(theme.background))
            let glow = Gradient(colors: [theme.accent.opacity(0.10), theme.accent.opacity(0)])
            ctx.fill(Path(CGRect(origin: .zero, size: size)),
                     with: .radialGradient(glow, center: CGPoint(x: size.width * 0.85, y: -40),
                                           startRadius: 0, endRadius: max(size.width, size.height) * 0.7))
            let step: CGFloat = 22
            var dots = Path()
            var y: CGFloat = step / 2
            while y < size.height {
                var x: CGFloat = step / 2
                while x < size.width {
                    dots.addRect(CGRect(x: x, y: y, width: 1, height: 1))
                    x += step
                }
                y += step
            }
            ctx.fill(dots, with: .color(theme.text.opacity(0.06)))
        }
        .ignoresSafeArea()
        .allowsHitTesting(false)
    }
}

// MARK: - Reusable styles

/// Glass-like card: translucent surface, hairline border with a soft top highlight.
struct CardModifier: ViewModifier {
    @Environment(\.theme) private var theme
    var raised = false
    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: theme.radius, style: .continuous)
        content
            .padding(theme.padding)
            .background((raised ? theme.surfaceRaised : theme.surface).opacity(0.86), in: shape)
            .overlay(shape.strokeBorder(theme.border))
            .overlay(shape.strokeBorder(LinearGradient(colors: [theme.text.opacity(0.08), .clear],
                                                       startPoint: .top, endPoint: .center)))
    }
}

extension View {
    func card(raised: Bool = false) -> some View { modifier(CardModifier(raised: raised)) }
}

struct AccentButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.font(13, .semibold))
            .padding(.horizontal, 14).padding(.vertical, 8)
            .foregroundStyle(theme.accentText)
            .background(theme.accent.opacity(configuration.isPressed ? 0.8 : 1),
                        in: RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
    }
}

struct QuietButtonStyle: ButtonStyle {
    @Environment(\.theme) private var theme
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.font(13, .medium))
            .padding(.horizontal, 12).padding(.vertical, 8)
            .foregroundStyle(theme.text)
            .background(theme.surfaceRaised.opacity(configuration.isPressed ? 0.6 : 1),
                        in: RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: theme.smallRadius, style: .continuous).strokeBorder(theme.border))
    }
}
