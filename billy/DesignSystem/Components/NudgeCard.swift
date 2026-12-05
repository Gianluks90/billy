//
//  NudgeCard.swift
//  billy
//

import SwiftUI

/// A message from Billy on the accent background, with two answers (used for "exaggerations").
/// Buttons are the native `.borderedProminent` and `.bordered` capsules: on the accent background the
/// tint is flipped to `onAccent`, so they stay readable with every accent.
struct NudgeCard: View {
    /// Already written in the tone the user chose (see `BillyVoice`).
    let message: String
    let primaryTitle: LocalizedStringKey
    let secondaryTitle: LocalizedStringKey
    /// A third, quieter answer (for example "È una settimana speciale"). Optional.
    var tertiaryTitle: LocalizedStringKey?
    let primaryAction: () -> Void
    let secondaryAction: () -> Void
    var tertiaryAction: () -> Void = {}

    @Environment(ThemeStore.self) private var theme

    var body: some View {
        BlockCard(fill: .accent, radius: Metrics.heroRadius) {
            VStack(alignment: .leading, spacing: 16) {
                Label("Billy dice", systemImage: "sparkle")
                    .font(.subheadline.weight(.semibold))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .overlay(Capsule().strokeBorder(lineWidth: 1.5))

                Text(verbatim: message)
                    .font(.system(.title2, design: .rounded, weight: .bold))
                    .fixedSize(horizontal: false, vertical: true)

                // Side by side when they fit, stacked otherwise (long translations, big text sizes).
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { buttons }
                    VStack(spacing: 12) { buttons }
                }
                .buttonBorderShape(.capsule)
                .controlSize(.large)
                .tint(theme.onAccentColor)

                if let tertiaryTitle {
                    Button(action: tertiaryAction) {
                        Text(tertiaryTitle)
                            .frame(maxWidth: .infinity)
                            .foregroundStyle(theme.onAccentColor)
                    }
                    .buttonStyle(.borderless)
                    .controlSize(.large)
                }
            }
        }
    }

    @ViewBuilder
    private var buttons: some View {
        Button(action: primaryAction) {
            Text(primaryTitle)
                .frame(maxWidth: .infinity)
                // Prominent fill is onAccent, so its label takes the accent color.
                .foregroundStyle(theme.accentColor)
        }
        .buttonStyle(.borderedProminent)

        Button(action: secondaryAction) {
            Text(secondaryTitle)
                .frame(maxWidth: .infinity)
        }
        .buttonStyle(.bordered)
    }
}

#if DEBUG

#Preview("NudgeCard") {
    NudgeCard(
        message: "Ristorante: € 186 questa settimana, di solito sono € 90. Non starai esagerando?",
        primaryTitle: "Tienilo d'occhio",
        secondaryTitle: "Sto bene così",
        tertiaryTitle: "È una settimana speciale",
        primaryAction: {},
        secondaryAction: {},
        tertiaryAction: {}
    )
    .previewCanvas()
}

#endif
