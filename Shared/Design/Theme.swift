import CoreText
import SwiftUI
import Synchronization
import UIKit

/// One colour with its light and dark value, as 0xRRGGBB.
nonisolated struct Tone: Sendable, Equatable {
    let light: UInt32
    let dark: UInt32

    init(_ light: UInt32, _ dark: UInt32) {
        self.light = light
        self.dark = dark
    }
}

/// Every colour a theme defines. Screens never use hex values: they use the tokens in `Palette`.
nonisolated struct ThemeTokens: Sendable {
    var canvas, surface, sunken: Tone
    var ink, inkSecondary, inkTertiary: Tone
    var brand, onBrand, brandWash: Tone
    var protein, carbs, fat, fibre, water, over: Tone
}

/// The colour themes the app can wear. Each keeps the data colours clear of its brand colour, so a
/// macro bar is never mistaken for a control.
nonisolated enum AppTheme: String, CaseIterable, Identifiable, Sendable {
    case evergreen, graphite, cobalt, clay, plum, volt

    var id: String { rawValue }

    var title: String {
        switch self {
        case .evergreen: "Evergreen"
        case .graphite: "Graphite"
        case .cobalt: "Cobalt"
        case .clay: "Clay"
        case .plum: "Plum"
        case .volt: "Volt"
        }
    }

    var summary: String {
        switch self {
        case .evergreen: "Warm paper and deep green"
        case .graphite: "Neutral greys, black and white"
        case .cobalt: "Cool white and strong blue"
        case .clay: "Cream and terracotta"
        case .plum: "Soft lilac and aubergine"
        case .volt: "Near black with a lime accent"
        }
    }

    var tokens: ThemeTokens {
        switch self {
        case .evergreen:
            ThemeTokens(
                canvas: Tone(0xF5F2EC, 0x0D0F0D), surface: Tone(0xFFFEFB, 0x181B18), sunken: Tone(0xEBE7DF, 0x232723),
                ink: Tone(0x17201A, 0xEEF0EA), inkSecondary: Tone(0x5A645C, 0xA6AEA6), inkTertiary: Tone(0x7C847D, 0x747C74),
                brand: Tone(0x1E5E43, 0x7FD1A6), onBrand: Tone(0xF7F4EC, 0x0C1A13), brandWash: Tone(0xDCE9E0, 0x1C2E25),
                protein: Tone(0xBF5A3C, 0xE8906F), carbs: Tone(0xC98E22, 0xE8BD5C), fat: Tone(0x4F7F9E, 0x86B4D1),
                fibre: Tone(0x6E9160, 0x9DBF8E), water: Tone(0x3E9DBB, 0x6FC3DD), over: Tone(0xA5432B, 0xF0876A)
            )
        case .graphite:
            ThemeTokens(
                canvas: Tone(0xF2F2F4, 0x000000), surface: Tone(0xFFFFFF, 0x161618), sunken: Tone(0xE6E6EA, 0x232326),
                ink: Tone(0x111113, 0xF4F4F6), inkSecondary: Tone(0x5C5C63, 0xA1A1A8), inkTertiary: Tone(0x85858C, 0x74747B),
                brand: Tone(0x18181B, 0xF4F4F6), onBrand: Tone(0xFFFFFF, 0x0B0B0C), brandWash: Tone(0xE4E4E8, 0x2A2A2E),
                protein: Tone(0xD2553A, 0xF0876A), carbs: Tone(0xD49A1E, 0xEBC060), fat: Tone(0x3F7FB5, 0x7FB6E6),
                fibre: Tone(0x5E9A55, 0x97C88C), water: Tone(0x2F9FC2, 0x6FC6E2), over: Tone(0xC0392B, 0xFF8A75)
            )
        case .cobalt:
            ThemeTokens(
                canvas: Tone(0xF3F5F9, 0x0A0D14), surface: Tone(0xFFFFFF, 0x141925), sunken: Tone(0xE6EAF2, 0x1E2533),
                ink: Tone(0x121826, 0xECF0F8), inkSecondary: Tone(0x55607A, 0xA3ADC2), inkTertiary: Tone(0x78839A, 0x717B92),
                brand: Tone(0x2447C9, 0x8FB0FF), onBrand: Tone(0xFFFFFF, 0x0A1230), brandWash: Tone(0xDDE5FB, 0x1B2647),
                protein: Tone(0xC4573A, 0xEA9070), carbs: Tone(0xC8901F, 0xE8BE5C), fat: Tone(0x8364B8, 0xB49BE0),
                fibre: Tone(0x5F9462, 0x98C49A), water: Tone(0x1E9C97, 0x62CFC8), over: Tone(0xB03A2E, 0xF2836D)
            )
        case .clay:
            ThemeTokens(
                canvas: Tone(0xF6F1EA, 0x100D0B), surface: Tone(0xFFFDF9, 0x1C1815), sunken: Tone(0xECE4D9, 0x28221E),
                ink: Tone(0x221A14, 0xF2ECE4), inkSecondary: Tone(0x665A50, 0xB0A69B), inkTertiary: Tone(0x8F8378, 0x7F756B),
                brand: Tone(0xA24A27, 0xEBA07C), onBrand: Tone(0xFFF8F0, 0x2A1206), brandWash: Tone(0xF1DFD2, 0x34221A),
                protein: Tone(0x2F7D6B, 0x6FC2AE), carbs: Tone(0xC4901F, 0xE6BD5E), fat: Tone(0x4F7FA6, 0x88B5D8),
                fibre: Tone(0x7A8F45, 0xAAC078), water: Tone(0x3E9DBB, 0x6FC3DD), over: Tone(0x9E2B3C, 0xF0808E)
            )
        case .plum:
            ThemeTokens(
                canvas: Tone(0xF5F3F7, 0x0F0C12), surface: Tone(0xFFFFFF, 0x1A161F), sunken: Tone(0xE9E5EE, 0x26202C),
                ink: Tone(0x1D1724, 0xF0ECF4), inkSecondary: Tone(0x5F566B, 0xADA4B8), inkTertiary: Tone(0x8A8196, 0x7A7186),
                brand: Tone(0x5E3A8C, 0xC8A8F0), onBrand: Tone(0xFBF8FF, 0x1C0F2E), brandWash: Tone(0xE8DEF5, 0x2B2040),
                protein: Tone(0xC25A45, 0xEC9278), carbs: Tone(0xC7922A, 0xE8BF62), fat: Tone(0x4A83A8, 0x86B8D8),
                fibre: Tone(0x6A9463, 0x9CC494), water: Tone(0x3A9DB8, 0x6EC4DC), over: Tone(0xB23A3A, 0xF28484)
            )
        case .volt:
            ThemeTokens(
                canvas: Tone(0xF4F5F1, 0x080907), surface: Tone(0xFFFFFF, 0x141612), sunken: Tone(0xE7E9E2, 0x1F221C),
                ink: Tone(0x14160F, 0xF1F3EA), inkSecondary: Tone(0x585C4E, 0xA6AB99), inkTertiary: Tone(0x84887A, 0x767A6E),
                brand: Tone(0x3D5C00, 0xC8F250), onBrand: Tone(0xF8FCEB, 0x131C00), brandWash: Tone(0xE0EBC4, 0x232B10),
                protein: Tone(0xD25A38, 0xF08C68), carbs: Tone(0xC9921E, 0xEBC25C), fat: Tone(0x4680B0, 0x82B6E2),
                fibre: Tone(0x4F9080, 0x8CCAB8), water: Tone(0x2F9FC0, 0x6CC6E2), over: Tone(0xB93A2A, 0xF6866E)
            )
        }
    }
}

/// The typefaces the app can be set in. The two system faces need no files; the others are bundled
/// open-licence fonts in four weights.
nonisolated enum AppTypeface: String, CaseIterable, Identifiable, Sendable {
    case system, rounded, manrope, dmSans, outfit, figtree, geist, jakarta, bricolage, spaceGrotesk

    var id: String { rawValue }

    var title: String {
        switch self {
        case .system: "San Francisco"
        case .rounded: "SF Rounded"
        case .manrope: "Manrope"
        case .dmSans: "DM Sans"
        case .outfit: "Outfit"
        case .figtree: "Figtree"
        case .geist: "Geist"
        case .jakarta: "Plus Jakarta Sans"
        case .bricolage: "Bricolage Grotesque"
        case .spaceGrotesk: "Space Grotesk"
        }
    }

    /// The first part of the bundled files' PostScript names, e.g. "Manrope" in "Manrope-SemiBold".
    var stem: String? {
        switch self {
        case .system, .rounded: nil
        case .manrope: "Manrope"
        case .dmSans: "DMSans"
        case .outfit: "Outfit"
        case .figtree: "Figtree"
        case .geist: "Geist"
        case .jakarta: "PlusJakartaSans"
        case .bricolage: "BricolageGrotesque"
        case .spaceGrotesk: "SpaceGrotesk"
        }
    }

    /// Evens out how large each face looks at the same point size, so layouts hold across faces.
    var scale: CGFloat {
        switch self {
        case .system, .rounded, .figtree, .dmSans, .geist: 1
        case .manrope, .jakarta, .outfit: 0.97
        case .bricolage, .spaceGrotesk: 0.98
        }
    }

    /// The PostScript name of the bundled face for a weight, or nil for the system faces.
    func faceName(_ weight: Font.Weight) -> String? {
        guard let stem else { return nil }
        let suffix = switch weight {
        case .ultraLight, .thin, .light, .regular: "Regular"
        case .medium: "Medium"
        case .semibold: "SemiBold"
        default: "Bold"
        }
        return "\(stem)-\(suffix)"
    }

    /// A Dynamic Type font for a text style. `numeric` marks figures, which the system face sets in
    /// its rounded design.
    func font(_ style: Font.TextStyle, weight: Font.Weight? = nil, numeric: Bool = false) -> Font {
        let weight = weight ?? (style == .headline ? .semibold : .regular)
        guard let name = faceName(weight), AppearanceStore.bundledFontsAvailable else {
            let design: Font.Design = (self == .rounded || numeric) ? .rounded : .default
            return Font.system(style, design: design, weight: weight)
        }
        return Font.custom(name, size: (Self.pointSize(style) * scale).rounded(), relativeTo: style)
    }

    /// The UIKit equivalent, for navigation bars and other system chrome.
    func uiFont(_ style: UIFont.TextStyle, size: CGFloat, weight: UIFont.Weight) -> UIFont {
        let value = weight.rawValue
        let swiftWeight: Font.Weight = value >= UIFont.Weight.bold.rawValue ? .bold
            : value >= UIFont.Weight.semibold.rawValue ? .semibold
            : value >= UIFont.Weight.medium.rawValue ? .medium : .regular
        if let name = faceName(swiftWeight), let font = UIFont(name: name, size: (size * scale).rounded()) {
            return UIFontMetrics(forTextStyle: style).scaledFont(for: font)
        }
        let base = UIFont.systemFont(ofSize: size, weight: weight)
        if self == .rounded, let descriptor = base.fontDescriptor.withDesign(.rounded) {
            return UIFontMetrics(forTextStyle: style).scaledFont(for: UIFont(descriptor: descriptor, size: size))
        }
        return UIFontMetrics(forTextStyle: style).scaledFont(for: base)
    }

    /// The system's point size for each text style at the default text size.
    static func pointSize(_ style: Font.TextStyle) -> CGFloat {
        switch style {
        case .largeTitle: 34
        case .title: 28
        case .title2: 22
        case .title3: 20
        case .headline, .body: 17
        case .callout: 16
        case .subheadline: 15
        case .footnote: 13
        case .caption: 12
        case .caption2: 11
        default: 17
        }
    }
}

/// The chosen theme and typeface. Colours are resolved by the renderer off the main thread, so this
/// is a lock-protected value type and nothing here is main-actor isolated.
nonisolated enum AppearanceStore {
    private struct Choice {
        var theme: AppTheme
        var typeface: AppTypeface
    }

    private static let themeKey = "appTheme"
    private static let typefaceKey = "appTypeface"
    // The same App Group suite as `AppStore.defaults`, so widgets follow the app's choice.
    private static var defaults: UserDefaults { UserDefaults(suiteName: "group.health.neffs.app") ?? .standard }

    private static let choice = Mutex<Choice>(load())

    /// Whether the bundled fonts could be registered in this process. The widget extension does not
    /// carry them and falls back to the system face.
    static let bundledFontsAvailable: Bool = registerBundledFonts()

    static var theme: AppTheme {
        get { choice.withLock { $0.theme } }
        set {
            choice.withLock { $0.theme = newValue }
            defaults.set(newValue.rawValue, forKey: themeKey)
        }
    }

    static var typeface: AppTypeface {
        get { choice.withLock { $0.typeface } }
        set {
            choice.withLock { $0.typeface = newValue }
            defaults.set(newValue.rawValue, forKey: typefaceKey)
        }
    }

    /// Writes a pick to the shared defaults without changing the live theme, so a pick made in Settings
    /// survives a relaunch and reaches widgets before the app redraws.
    static func save(_ theme: AppTheme) { defaults.set(theme.rawValue, forKey: themeKey) }
    static func save(_ typeface: AppTypeface) { defaults.set(typeface.rawValue, forKey: typefaceKey) }

    private static func load() -> Choice {
        var theme = defaults.string(forKey: themeKey).flatMap(AppTheme.init) ?? .evergreen
        var typeface = defaults.string(forKey: typefaceKey).flatMap(AppTypeface.init) ?? .system
        #if DEBUG
        // `-theme cobalt -typeface manrope` on the launch line, for screenshots.
        if let override = UserDefaults.standard.string(forKey: "theme").flatMap(AppTheme.init) { theme = override }
        if let override = UserDefaults.standard.string(forKey: "typeface").flatMap(AppTypeface.init) { typeface = override }
        #endif
        return Choice(theme: theme, typeface: typeface)
    }

    private static func registerBundledFonts() -> Bool {
        guard let urls = Bundle.main.urls(forResourcesWithExtension: "ttf", subdirectory: nil), !urls.isEmpty else { return false }
        for url in urls {
            CTFontManagerRegisterFontsForURL(url as CFURL, .process, nil)
        }
        return true
    }
}
