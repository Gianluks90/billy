//
//  Palette.swift
//  billy
//

import SwiftUI
#if canImport(UIKit)
import UIKit
#elseif canImport(AppKit)
import AppKit
#endif

/// Raw values of the semantic colors, kept free of UI types so they can be used in contrast math and tests.
nonisolated enum PaletteRGB {
    static let bgLight = RGB(hex: 0xF5F2EC)
    static let bgDark = RGB(hex: 0x0F1117)
    static let cardLight = RGB(hex: 0xFFFFFF)
    static let cardDark = RGB(hex: 0x181B25)
    static let inkLight = RGB.ink
    static let inkDark = RGB(hex: 0xF3F4F8)
    static let mutedLight = RGB(hex: 0x5E5B66)
    static let mutedDark = RGB(hex: 0xA3A8B8)
    static let lineLight = RGB(hex: 0xE6E1D8)
    static let lineDark = RGB(hex: 0x2B3040)
    /// Positive amounts. The light value is the brief's green; the dark one is a lighter green that stays readable on dark cards.
    static let positiveLight = RGB(hex: 0x0B7A43)
    static let positiveDark = RGB(hex: 0x4CD694)
    /// "Tight" verdicts and warnings: a dark amber (light) and a lighter one (dark), readable as text on cards.
    static let cautionLight = RGB(hex: 0x8A5A00)
    static let cautionDark = RGB(hex: 0xF5B84A)
    /// "No" verdicts and problems: a deep red (light) and a soft one (dark). Always next to words and a symbol.
    static let negativeLight = RGB(hex: 0xB3261E)
    static let negativeDark = RGB(hex: 0xFF8A80)
}

/// Semantic colors that follow light/dark. Use these instead of raw hex values in views.
enum Palette {
    static let bg = Color(light: PaletteRGB.bgLight, dark: PaletteRGB.bgDark)
    static let card = Color(light: PaletteRGB.cardLight, dark: PaletteRGB.cardDark)
    static let ink = Color(light: PaletteRGB.inkLight, dark: PaletteRGB.inkDark)
    static let muted = Color(light: PaletteRGB.mutedLight, dark: PaletteRGB.mutedDark)
    static let line = Color(light: PaletteRGB.lineLight, dark: PaletteRGB.lineDark)
    static let positive = Color(light: PaletteRGB.positiveLight, dark: PaletteRGB.positiveDark)
    static let caution = Color(light: PaletteRGB.cautionLight, dark: PaletteRGB.cautionDark)
    static let negative = Color(light: PaletteRGB.negativeLight, dark: PaletteRGB.negativeDark)
}

extension Color {
    /// A fixed sRGB color.
    init(_ rgb: RGB) {
        self.init(.sRGB, red: rgb.red, green: rgb.green, blue: rgb.blue, opacity: 1)
    }

    /// A color that resolves to `light` or `dark` depending on the current appearance
    /// (like a color set in the asset catalog, but defined in code).
    init(light: RGB, dark: RGB) {
        #if canImport(UIKit)
        self.init(uiColor: UIColor { traits in
            traits.userInterfaceStyle == .dark ? platformColor(dark) : platformColor(light)
        })
        #elseif canImport(AppKit)
        self.init(nsColor: NSColor(name: nil) { appearance in
            appearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? platformColor(dark) : platformColor(light)
        })
        #endif
    }
}

#if canImport(UIKit)
private nonisolated func platformColor(_ rgb: RGB) -> UIColor {
    UIColor(red: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
}
#elseif canImport(AppKit)
private nonisolated func platformColor(_ rgb: RGB) -> NSColor {
    NSColor(srgbRed: rgb.red, green: rgb.green, blue: rgb.blue, alpha: 1)
}
#endif
