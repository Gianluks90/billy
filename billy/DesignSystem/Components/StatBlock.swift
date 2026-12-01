//
//  StatBlock.swift
//  billy
//

import SwiftUI

/// A label, a big figure and a caption inside a `BlockCard` ("Totale", "€ 12.480", "su 4 conti").
struct StatBlock: View {
    let label: LocalizedStringKey
    let value: Money
    let caption: LocalizedStringKey
    var fill: BlockFill = .card
    /// Shows a chevron next to the label: the block is a way into another screen.
    var showsDisclosure = false

    /// Minimum height, so blocks side by side look equal; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var minHeight: CGFloat = 136

    var body: some View {
        BlockCard(fill: fill) {
            Content(label: label, value: value, caption: caption, showsDisclosure: showsDisclosure)
                .frame(maxWidth: .infinity, minHeight: minHeight - 2 * Metrics.blockPadding, alignment: .topLeading)
        }
    }

    /// Separate view so it can read the secondary color that `BlockCard` puts in the environment.
    private struct Content: View {
        let label: LocalizedStringKey
        let value: Money
        let caption: LocalizedStringKey
        let showsDisclosure: Bool

        @Environment(\.blockSecondary) private var secondary

        var body: some View {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(label)
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 4)
                    if showsDisclosure {
                        Image(systemName: "chevron.right")
                            .font(.footnote.weight(.semibold))
                            .accessibilityHidden(true)
                    }
                }
                .foregroundStyle(secondary)
                Spacer(minLength: 8)
                AmountText(value)
                    .font(.system(.title, design: .rounded, weight: .heavy))
                    .lineLimit(1)
                    .minimumScaleFactor(0.6)
                Text(caption)
                    .font(.subheadline)
                    .foregroundStyle(secondary)
            }
        }
    }
}

#if DEBUG

#Preview("StatBlock") {
    HStack(alignment: .top, spacing: Metrics.blockSpacing) {
        StatBlock(label: "Totale", value: Money(cents: 1_248_000), caption: "su 4 conti")
        StatBlock(label: "In arrivo", value: Money(cents: 78_000), caption: "Affitto, tra 3 giorni", fill: .soft)
    }
    .previewCanvas()
}

#endif
