import AppKit
import CoreText
import SwiftUI

/// Standbar's theme, following the user's design system (~/projects/design-system):
/// colours by role, light and dark, and Figtree at the system's three weights.
///
/// Main action (`primary`): the logo blue. Selection and controls (`chrome`): a deep teal.
/// App roles: `progress` (the icon's teal, time toward a goal) and `extra` (the icon's light blue,
/// time past it).
enum Theme {
    // MARK: Colours

    static let bg              = dynamic(light: 0xF3F6FC, dark: 0x0C1222)
    static let surface         = dynamic(light: 0xFFFFFF, dark: 0x141C30)
    static let surfaceQuiet    = dynamic(light: 0xE8EEFA, dark: 0x1C2640)
    static let border          = dynamic(light: 0xD5DDEE, dark: 0x2A3552)

    static let text            = dynamic(light: 0x0F1A3A, dark: 0xE8EDF8)
    static let textSecondary   = dynamic(light: 0x2B3758, dark: 0xC3CCE0)
    static let textMuted       = dynamic(light: 0x56627F, dark: 0x95A0BC)
    static let link            = dynamic(light: 0x1B51DC, dark: 0x9DB8FA)

    static let primary         = dynamic(light: 0x1B51DC, dark: 0x7FA2F7)
    static let primaryEdge     = dynamic(light: 0x123A9E, dark: 0x4C70C8)
    static let primaryDisabled = dynamic(light: 0xA9BDF2, dark: 0x2C3E6E)
    static let onPrimary       = dynamic(light: 0xFFFFFF, dark: 0x0C1222)

    static let chrome          = dynamic(light: 0x0B7A64, dark: 0x3FD9B5)
    static let chromeEdge      = dynamic(light: 0x075646, dark: 0x23A585)
    static let onChrome        = dynamic(light: 0xFFFFFF, dark: 0x0C1222)

    static let danger          = dynamic(light: 0xC8312B, dark: 0xF2756E)

    static let sunTint         = dynamic(light: 0xFCEFD9, dark: 0x3A321C)
    static let warnIcon        = dynamic(light: 0x8A6D1F, dark: 0xD9B95C)

    static let progress        = dynamic(light: 0x2AD9B1, dark: 0x2AD9B1)
    static let extra           = dynamic(light: 0x4B84F5, dark: 0x7FA2F7)

    private static func dynamic(light: UInt32, dark: UInt32) -> Color {
        Color(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            return rgb(isDark ? dark : light)
        })
    }

    private static func rgb(_ hex: UInt32) -> NSColor {
        NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255,
                green: CGFloat((hex >> 8) & 0xFF) / 255,
                blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
    }

    // MARK: Type

    enum Weight: CGFloat {
        case regular = 500, bold = 700, heavy = 800
        var system: NSFont.Weight {
            switch self { case .regular: return .medium; case .bold: return .bold; case .heavy: return .heavy }
        }
    }

    /// Sizes from the scale: 14 caption, 16 body, 18 label, 22 heading, 36 hero.
    static func font(_ size: CGFloat, _ weight: Weight = .regular) -> Font {
        Font(nsFont(size, weight))
    }

    private static var fontCache: [String: NSFont] = [:]

    static func nsFont(_ size: CGFloat, _ weight: Weight) -> NSFont {
        let key = "\(size)-\(weight.rawValue)"
        if let f = fontCache[key] { return f }
        registerFonts()
        let f: NSFont
        if let base = NSFont(name: "Figtree", size: size) {
            // Figtree ships as one variable font: pick the weight on its wght axis.
            let wght = 0x7767_6874   // 'wght'
            let desc = base.fontDescriptor.addingAttributes([
                NSFontDescriptor.AttributeName(rawValue: kCTFontVariationAttribute as String): [wght: weight.rawValue],
            ])
            f = NSFont(descriptor: desc, size: size) ?? base
        } else {
            f = .systemFont(ofSize: size, weight: weight.system)   // font missing: fall back to the system font
        }
        fontCache[key] = f
        return f
    }

    private static var registered = false

    /// Registers the bundled Figtree (Contents/Resources/Fonts) for this process.
    static func registerFonts() {
        guard !registered else { return }
        registered = true
        var dirs: [URL] = []
        if let r = Bundle.main.resourceURL { dirs.append(r.appendingPathComponent("Fonts")) }
        if let d = ProcessInfo.processInfo.environment["STANDBAR_FONT_DIR"] { dirs.append(URL(fileURLWithPath: d)) }
        for dir in dirs {
            let url = dir.appendingPathComponent("Figtree.ttf")
            if FileManager.default.fileExists(atPath: url.path) {
                CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
                return
            }
        }
    }
}

// MARK: - Button styles

/// The one main action: a big pill on a solid darker edge that sinks in when pressed.
struct PrimaryButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    private let edge: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        return configuration.label
            .font(Theme.font(22, .heavy))
            .foregroundStyle(Theme.onPrimary)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(Capsule().fill(isEnabled ? Theme.primary : Theme.primaryDisabled))
            .background(Capsule().fill(isEnabled ? Theme.primaryEdge : .clear).offset(y: pressed ? 0 : edge))
            .offset(y: pressed ? edge : 0)
            .padding(.bottom, edge)
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

/// A compact move-to-height button. Prominent is the screen's one primary action; the other
/// is a quiet surface button. Both sit on a solid edge and sink when pressed.
struct MoveButtonStyle: ButtonStyle {
    var prominent: Bool
    @Environment(\.isEnabled) private var isEnabled
    private let edge: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed && isEnabled
        let fill: Color = prominent ? (isEnabled ? Theme.primary : Theme.primaryDisabled) : Theme.surface
        let edgeColor: Color = prominent ? (isEnabled ? Theme.primaryEdge : .clear) : Theme.border
        return configuration.label
            .font(Theme.font(18, .heavy))
            .foregroundStyle(prominent ? Theme.onPrimary : Theme.text)
            .opacity(!prominent && !isEnabled ? 0.45 : 1)
            .frame(maxWidth: .infinity, minHeight: 44)
            .background(Capsule().fill(fill))
            .overlay(prominent ? nil : Capsule().strokeBorder(Theme.border, lineWidth: 2))
            .background(Capsule().fill(edgeColor).offset(y: pressed ? 0 : edge))
            .offset(y: pressed ? edge : 0)
            .padding(.bottom, edge)
            .contentShape(Capsule())
            .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

/// A bare icon button (Save): no background, just the icon, with a full-height tap area.
/// Turns link-coloured on hover and fades while pressed.
struct IconButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    @State private var hovered = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .foregroundStyle(hovered && isEnabled ? Theme.link : Theme.textMuted)
            .frame(width: 32, height: 44)
            .contentShape(Rectangle())
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.6 : 1)
            .onHover { hovered = $0 }
    }
}

/// Selection and controls (play/pause): a chrome circle on its edge.
struct ChromeCircleButtonStyle: ButtonStyle {
    var size: CGFloat = 48
    private let edge: CGFloat = 4

    func makeBody(configuration: Configuration) -> some View {
        let pressed = configuration.isPressed
        return configuration.label
            .foregroundStyle(Theme.onChrome)
            .frame(width: size, height: size)
            .background(Circle().fill(Theme.chrome))
            .background(Circle().fill(Theme.chromeEdge).offset(y: pressed ? 0 : edge))
            .offset(y: pressed ? edge : 0)
            .padding(.bottom, edge)
            .contentShape(Circle())
            .animation(.easeOut(duration: 0.12), value: pressed)
    }
}

/// Text buttons and links.
struct TextButtonStyle: ButtonStyle {
    var color: Color = Theme.link
    var size: CGFloat = 14
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(Theme.font(size, .bold))
            .foregroundStyle(color)
            .padding(.vertical, 6)
            .padding(.horizontal, 4)
            .contentShape(Rectangle())
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.6 : 1)
    }
}

/// A white card with a hairline border; not pressable, so no edge.
struct Card<Content: View>: View {
    var padding: EdgeInsets = EdgeInsets(top: 16, leading: 16, bottom: 16, trailing: 16)
    @ViewBuilder let content: Content

    var body: some View {
        content
            .padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: 20).fill(Theme.surface))
            .overlay(RoundedRectangle(cornerRadius: 20).strokeBorder(Theme.border))
    }
}
