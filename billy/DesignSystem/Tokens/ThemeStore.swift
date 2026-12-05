//
//  ThemeStore.swift
//  billy
//

import SwiftUI

/// The user's look choices: accent color and light/dark. Lives in the SwiftUI `Environment`
/// (like a theme service in Angular): put it on the root with `.themed(by:)`, read it with
/// `@Environment(ThemeStore.self)`.
///
/// Personal preferences are NOT part of the shared Core Data graph: they are saved in `UserDefaults`.
@Observable
final class ThemeStore {
    var accent: AccentPreset {
        didSet { save(accent.rawValue, forKey: Keys.accent) }
    }

    var appearance: Appearance {
        didSet { save(appearance.rawValue, forKey: Keys.appearance) }
    }

    /// How Billy talks (the words only, never the numbers).
    var tone: BillyTone {
        didSet { save(tone.rawValue, forKey: Keys.tone) }
    }

    @ObservationIgnored private let defaults: UserDefaults?

    private enum Keys {
        static let accent = "theme.accent"
        static let appearance = "theme.appearance"
        static let tone = BillyTone.storageKey
    }

    /// Pass `defaults` to load and persist the choices (the app does); leave it nil for previews and tests.
    init(
        accent: AccentPreset = .violet,
        appearance: Appearance = .system,
        tone: BillyTone = .amichevole,
        defaults: UserDefaults? = nil
    ) {
        self.defaults = defaults
        self.accent = defaults?.string(forKey: Keys.accent).flatMap(AccentPreset.init(rawValue:)) ?? accent
        self.appearance = defaults?.string(forKey: Keys.appearance).flatMap(Appearance.init(rawValue:)) ?? appearance
        self.tone = defaults?.string(forKey: Keys.tone).flatMap(BillyTone.init(rawValue:)) ?? tone
    }

    private func save(_ value: String, forKey key: String) {
        defaults?.set(value, forKey: key)
    }

    // MARK: Derived colors

    var accentColor: Color { Color(accent.rgb) }

    /// Readable foreground for text and icons on top of the accent.
    var onAccentColor: Color { Color(accent.onAccentRGB) }

    /// The accent at 20% (light) / 26% (dark) over the background, for secondary blocks.
    func softColor(for colorScheme: ColorScheme) -> Color {
        Color(accent.softRGB(isDark: colorScheme == .dark))
    }

    /// `nil` means "follow the system".
    var preferredColorScheme: ColorScheme? {
        switch appearance {
        case .system: nil
        case .light: .light
        case .dark: .dark
        }
    }
}

/// Injects the theme into a view tree and applies it to the native controls:
/// `.tint` makes buttons, gauges and toggles follow the accent.
struct ThemedModifier: ViewModifier {
    let theme: ThemeStore

    func body(content: Content) -> some View {
        content
            .environment(theme)
            .tint(theme.accentColor)
            .preferredColorScheme(theme.preferredColorScheme)
    }
}

extension View {
    /// Apply once on the root of the app (and of every preview).
    func themed(by theme: ThemeStore) -> some View {
        modifier(ThemedModifier(theme: theme))
    }
}
