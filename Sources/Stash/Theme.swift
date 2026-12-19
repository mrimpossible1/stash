import AppKit
import SwiftUI

/// A complete look for the popover and Settings. Views read every color, font
/// and layout choice from here (through `\.stashTheme`), so adding a theme is
/// one more instance below, not new branches in the views.
struct StashTheme: Identifiable {
    enum Divider { case none, dotted, hairline }
    enum Numbers { case ledger, shortcut }
    enum ButtonKind { case system, ink, pill }

    let id: String
    let label: String
    /// nil follows the system's light/dark setting.
    let scheme: ColorScheme?
    /// nil keeps the popover's own vibrant material and the system window background.
    let paper: Color?
    let paperHi: Color
    /// Popover backdrop when there's no `paper`: a near-opaque system fill over
    /// the thickest material, so text stays crisp over busy windows.
    let fill: Color?
    /// A warm wash in one corner of the popover (Editorial).
    let glow: Color?
    let ink: Color
    let ink2: Color
    let ink3: Color
    let accent: Color
    /// "Allowed" / healthy state.
    let live: Color
    let rule: Color
    let ruleSoft: Color
    let selection: Color
    let selectionRadius: CGFloat
    /// Horizontal inset of the selection, so a rounded highlight floats inside the list.
    let selectionInset: CGFloat
    let divider: Divider
    let numbers: Numbers
    let button: ButtonKind

    /// nil = SF Pro.
    let family: String?
    /// Small labels (meta, kbd, buttons); nil = `family`.
    let labelFamily: String?
    let metaItalic: Bool
    let metaCaps: Bool

    let brandHeader: Bool
    let searchUnderline: Bool
    let leadingKindIcon: Bool
    /// Content and metadata on one line (macOS); otherwise metadata sits under the content.
    let singleLine: Bool
    let previewLines: Int
    let rowPadding: CGFloat
    let thumbHeight: CGFloat
    let titleSize: CGFloat
    let metaSize: CGFloat
    /// When false the keyboard-hint footer only shows for the first few opens.
    let alwaysShowHints: Bool

    var appearance: NSAppearance? {
        switch scheme {
        case .light: return NSAppearance(named: .aqua)
        case .dark: return NSAppearance(named: .darkAqua)
        default: return nil
        }
    }

    func text(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        family.map { Font.custom($0, size: size).weight(weight) } ?? .system(size: size, weight: weight)
    }

    func label(_ size: CGFloat, _ weight: Font.Weight = .regular) -> Font {
        (labelFamily ?? family).map { Font.custom($0, size: size).weight(weight) } ?? .system(size: size, weight: weight)
    }

    func meta(_ size: CGFloat? = nil) -> Font {
        let s = size ?? metaSize
        if metaCaps { return label(s - 1, .semibold) }
        return metaItalic ? text(s).italic() : text(s)
    }

    /// Meta lines in Editorial are tracked small caps.
    func metaString(_ s: String) -> String { metaCaps ? s.uppercased() : s }
    var metaTracking: CGFloat { metaCaps ? 1.2 : 0 }

    static let all: [StashTheme] = [.macOS, .parchment, .editorial]
    static func named(_ id: String) -> StashTheme { all.first { $0.id == id } ?? .macOS }

    /// System material, SF, system colors; follows light and dark mode.
    static let macOS = StashTheme(
        id: "macos", label: "macOS", scheme: nil, paper: nil,
        paperHi: Color(nsColor: .controlBackgroundColor), fill: Color(nsColor: .windowBackgroundColor).opacity(0.94), glow: nil,
        ink: .primary, ink2: .secondary, ink3: Color(nsColor: .tertiaryLabelColor),
        accent: .accentColor, live: .green, rule: Color(nsColor: .separatorColor), ruleSoft: Color(nsColor: .separatorColor).opacity(0.6),
        selection: Color.accentColor.opacity(0.22), selectionRadius: 6, selectionInset: 6,
        divider: .none, numbers: .shortcut, button: .system,
        family: nil, labelFamily: nil, metaItalic: false, metaCaps: false,
        brandHeader: false, searchUnderline: false, leadingKindIcon: true, singleLine: true, previewLines: 1,
        rowPadding: 4, thumbHeight: 20, titleSize: 13, metaSize: 11, alwaysShowHints: false)

    /// Disk Atlas's Parchment: aged paper, ink, a red accent, ruled ledger. Light only.
    static let parchment = StashTheme(
        id: "parchment", label: "Parchment", scheme: .light, paper: Color(hex: 0xEDDFC0),
        paperHi: Color(hex: 0xF4E9D1), fill: nil, glow: nil,
        ink: Color(hex: 0x22180E), ink2: Color(hex: 0x4F3D29), ink3: Color(hex: 0x6B5639),
        accent: Color(hex: 0xB5321A), live: Color(hex: 0x2C7A64), rule: Color(hex: 0x22180E, opacity: 0.62), ruleSoft: Color(hex: 0x22180E, opacity: 0.2),
        selection: Color(hex: 0x22180E, opacity: 0.075), selectionRadius: 0, selectionInset: 0,
        divider: .dotted, numbers: .ledger, button: .ink,
        family: "Iowan Old Style", labelFamily: nil, metaItalic: true, metaCaps: false,
        brandHeader: true, searchUnderline: true, leadingKindIcon: false, singleLine: false, previewLines: 1,
        rowPadding: 5, thumbHeight: 32, titleSize: 14, metaSize: 12, alwaysShowHints: true)

    /// Disk Atlas's Editorial: a dark magazine spread, cream serif, amber accent,
    /// tracked sans small caps. Dark only, as in Disk Atlas.
    static let editorial = StashTheme(
        id: "editorial", label: "Editorial", scheme: .dark, paper: Color(hex: 0x0F0C0A),
        paperHi: Color(hex: 0x1C1612), fill: nil, glow: Color(red: 240 / 255, green: 120 / 255, blue: 60 / 255, opacity: 0.12),
        ink: Color(hex: 0xF3EADC), ink2: Color(hex: 0xC7B9A3), ink3: Color(hex: 0x9D8F7A),
        accent: Color(hex: 0xF0A44A), live: Color(hex: 0x7FD3A2), rule: Color(hex: 0xF3EADC, opacity: 0.14), ruleSoft: Color(hex: 0xF3EADC, opacity: 0.09),
        selection: Color(hex: 0xF0A44A, opacity: 0.14), selectionRadius: 2, selectionInset: 0,
        divider: .hairline, numbers: .shortcut, button: .pill,
        family: "Iowan Old Style", labelFamily: "Avenir Next", metaItalic: false, metaCaps: true,
        brandHeader: true, searchUnderline: true, leadingKindIcon: false, singleLine: false, previewLines: 1,
        rowPadding: 5, thumbHeight: 32, titleSize: 15, metaSize: 11, alwaysShowHints: true)
}

private struct ThemeKey: EnvironmentKey { static let defaultValue = StashTheme.macOS }
extension EnvironmentValues {
    var stashTheme: StashTheme {
        get { self[ThemeKey.self] }
        set { self[ThemeKey.self] = newValue }
    }
}

extension View {
    /// Puts `theme` in the environment and pins light/dark when the theme does.
    @ViewBuilder func stashTheme(_ theme: StashTheme) -> some View {
        let base = environment(\.stashTheme, theme)
        if let scheme = theme.scheme { base.environment(\.colorScheme, scheme) } else { base }
    }
}

extension Color {
    init(hex: UInt32, opacity: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: opacity)
    }
}

/// The line between rows: Parchment's dotted ledger rule or Editorial's hairline.
struct RowDivider: View {
    @Environment(\.stashTheme) private var t
    var body: some View {
        switch t.divider {
        case .none: EmptyView()
        case .hairline: Rectangle().fill(t.ruleSoft).frame(height: 1)
        case .dotted:
            Line().stroke(t.ruleSoft, style: StrokeStyle(lineWidth: 1, dash: [1, 3])).frame(height: 1)
        }
    }
    private struct Line: Shape {
        func path(in r: CGRect) -> Path { Path { $0.move(to: CGPoint(x: 0, y: 0.5)); $0.addLine(to: CGPoint(x: r.width, y: 0.5)) } }
    }
}

struct Kbd: View {
    @Environment(\.stashTheme) private var t
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text)
            .font(.system(size: t.family == nil ? 10 : 11))
            .foregroundStyle(t.family == nil ? t.ink2 : t.ink3)
            .padding(.horizontal, 4).padding(.vertical, 1)
            .background(t.family == nil ? RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: .quaternaryLabelColor).opacity(0.5)) : nil)
            .overlay(t.family == nil ? nil : RoundedRectangle(cornerRadius: t.selectionRadius).stroke(t.ruleSoft, lineWidth: 1))
    }
}

/// The theme's button: system bordered, Parchment's ink box, or Editorial's amber pill.
struct ThemedButtonStyle: PrimitiveButtonStyle {
    @Environment(\.stashTheme) private var t
    var primary = false

    func makeBody(configuration: Configuration) -> some View {
        switch t.button {
        case .system:
            if primary {
                Button(role: configuration.role, action: configuration.trigger) { configuration.label }
                    .buttonStyle(.borderedProminent).controlSize(.regular)
            } else {
                Button(role: configuration.role, action: configuration.trigger) { configuration.label }
                    .buttonStyle(.bordered).controlSize(.small)
            }
        case .ink:
            Button(role: configuration.role, action: configuration.trigger) { configuration.label }
                .buttonStyle(InkButtonStyle(theme: t, primary: primary))
        case .pill:
            Button(role: configuration.role, action: configuration.trigger) { configuration.label }
                .buttonStyle(PillButtonStyle(theme: t, primary: primary))
        }
    }
}

private struct InkButtonStyle: ButtonStyle {
    let theme: StashTheme
    let primary: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.text(13, primary ? .semibold : .regular))
            .foregroundStyle(primary ? (theme.paper ?? .white) : theme.ink)
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(primary ? theme.ink : Color.clear)
            .overlay(Rectangle().stroke(primary ? theme.ink : theme.rule, lineWidth: 1))
            .opacity(configuration.isPressed ? 0.7 : 1)
            .contentShape(Rectangle())
    }
}

private struct PillButtonStyle: ButtonStyle {
    let theme: StashTheme
    let primary: Bool
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(theme.label(11, .bold))
            .tracking(1.6)
            .textCase(.uppercase)
            .foregroundStyle(primary ? Color(hex: 0x1A120A) : theme.accent)
            .padding(.horizontal, primary ? 14 : 10).padding(.vertical, primary ? 8 : 4)
            .background(Capsule().fill(primary ? theme.accent : Color.clear))
            .overlay(Capsule().stroke(primary ? Color.clear : theme.accent.opacity(0.6), lineWidth: 1))
            .opacity(configuration.isPressed ? 0.75 : 1)
            .contentShape(Capsule())
    }
}
