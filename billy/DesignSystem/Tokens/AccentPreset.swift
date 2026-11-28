//
//  AccentPreset.swift
//  billy
//

import Foundation

/// Accent colors the user can pick from. Each one derives its own readable foreground (`onAccent`).
nonisolated enum AccentPreset: String, CaseIterable, Identifiable, Sendable {
    case violet
    case orange
    case pink
    case lime

    var id: String { rawValue }

    var hex: UInt32 {
        switch self {
        case .violet: 0x4B2FF0
        case .orange: 0xFF6A2B
        case .pink: 0xFF3D8B
        case .lime: 0xB6F03C
        }
    }

    /// "4B2FF0": how a person's color is saved in the database.
    var hexString: String { String(format: "%06X", hex) }

    var rgb: RGB { RGB(hex: hex) }

    /// Text/icon color to put on top of the accent: white or ink, whichever passes WCAG contrast best.
    var onAccentRGB: RGB { rgb.readableForeground }

    /// Share of accent mixed into the background for "soft" blocks.
    static func softAmount(isDark: Bool) -> Double { isDark ? 0.26 : 0.20 }

    /// The accent at 20% (light) / 26% (dark) over the app background, as a solid color.
    func softRGB(isDark: Bool) -> RGB {
        let background = isDark ? PaletteRGB.bgDark : PaletteRGB.bgLight
        return background.mixed(with: rgb, amount: Self.softAmount(isDark: isDark))
    }

    var title: LocalizedStringResource {
        switch self {
        case .violet: "Viola"
        case .orange: "Arancio"
        case .pink: "Rosa"
        case .lime: "Lime"
        }
    }
}

/// How the app picks light or dark.
nonisolated enum Appearance: String, CaseIterable, Identifiable, Sendable {
    case system
    case light
    case dark

    var id: String { rawValue }

    var title: LocalizedStringResource {
        switch self {
        case .system: "Sistema"
        case .light: "Chiaro"
        case .dark: "Scuro"
        }
    }
}
