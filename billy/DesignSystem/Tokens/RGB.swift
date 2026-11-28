//
//  RGB.swift
//  billy
//

import Foundation

/// An sRGB color with components in 0...1. Pure math with no UI framework, so the WCAG
/// contrast rules can be unit tested and used from anywhere.
nonisolated struct RGB: Hashable, Sendable {
    var red: Double
    var green: Double
    var blue: Double

    init(red: Double, green: Double, blue: Double) {
        self.red = red
        self.green = green
        self.blue = blue
    }

    /// `RGB(hex: 0x4B2FF0)`.
    init(hex: UInt32) {
        self.init(
            red: Double((hex >> 16) & 0xFF) / 255,
            green: Double((hex >> 8) & 0xFF) / 255,
            blue: Double(hex & 0xFF) / 255
        )
    }

    /// Parses "4B2FF0" or "#4B2FF0". Returns nil for anything else.
    init?(hexString: String) {
        let trimmed = hexString.trimmingCharacters(in: CharacterSet(charactersIn: "#"))
        guard trimmed.count == 6, let value = UInt32(trimmed, radix: 16) else { return nil }
        self.init(hex: value)
    }

    static let white = RGB(hex: 0xFFFFFF)
    /// The app's ink color (#16151A), the dark foreground used on light accents.
    static let ink = RGB(hex: 0x16151A)

    // MARK: WCAG 2.x

    /// Relative luminance as defined by WCAG 2.x.
    var relativeLuminance: Double {
        func linear(_ component: Double) -> Double {
            component <= 0.03928 ? component / 12.92 : pow((component + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * linear(red) + 0.7152 * linear(green) + 0.0722 * linear(blue)
    }

    /// Contrast ratio between two colors, from 1 (identical) to 21 (black on white).
    func contrastRatio(with other: RGB) -> Double {
        let first = relativeLuminance
        let second = other.relativeLuminance
        let lighter = max(first, second)
        let darker = min(first, second)
        return (lighter + 0.05) / (darker + 0.05)
    }

    /// White or ink, whichever has the higher contrast against this color.
    var readableForeground: RGB {
        contrastRatio(with: .white) >= contrastRatio(with: .ink) ? .white : .ink
    }

    // MARK: Blending

    /// Linear mix in sRGB: `amount` 0 returns `self`, 1 returns `other`.
    /// Same result as drawing `other` at `amount` opacity on top of `self`.
    func mixed(with other: RGB, amount: Double) -> RGB {
        RGB(
            red: red + (other.red - red) * amount,
            green: green + (other.green - green) * amount,
            blue: blue + (other.blue - blue) * amount
        )
    }
}
