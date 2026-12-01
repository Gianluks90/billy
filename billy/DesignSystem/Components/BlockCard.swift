//
//  BlockCard.swift
//  billy
//

import SwiftUI

/// Background of a `BlockCard`.
enum BlockFill {
    case card
    case accent
    case soft
}

extension EnvironmentValues {
    /// Color for secondary text inside a `BlockCard` (captions, labels). It changes with the card fill
    /// so the contrast stays above 4.5:1 on every background.
    @Entry var blockSecondary: Color = Palette.muted
}

/// The "widget" container used by every block of the app: padding, very rounded continuous corners,
/// and a `card`, `accent` or `soft` background with a readable foreground.
struct BlockCard<Content: View>: View {
    var fill: BlockFill = .card
    var radius: CGFloat = Metrics.blockRadius
    @ViewBuilder var content: Content

    @Environment(ThemeStore.self) private var theme
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        content
            .padding(Metrics.blockPadding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(foreground)
            .environment(\.blockSecondary, secondary)
            .background(background, in: .rect(cornerRadius: radius, style: .continuous))
    }

    private var background: Color {
        switch fill {
        case .card: Palette.card
        case .accent: theme.accentColor
        case .soft: theme.softColor(for: colorScheme)
        }
    }

    private var foreground: Color {
        switch fill {
        case .card, .soft: Palette.ink
        case .accent: theme.onAccentColor
        }
    }

    private var secondary: Color {
        switch fill {
        case .card: Palette.muted
        // Ink at 75% keeps 4.5:1 over every soft tint (checked in the tests).
        case .soft: Palette.ink.opacity(0.75)
        case .accent: theme.onAccentColor.opacity(0.85)
        }
    }
}

#if DEBUG

#Preview("BlockCard") {
    VStack(spacing: Metrics.blockSpacing) {
        BlockCard {
            Text("Su fondo card")
        }
        BlockCard(fill: .soft) {
            Text("Su fondo soft")
        }
        BlockCard(fill: .accent, radius: Metrics.heroRadius) {
            Text("Su fondo accento")
        }
    }
    .font(.headline)
    .previewCanvas()
}

#endif
