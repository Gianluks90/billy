//
//  AmountText.swift
//  billy
//

import SwiftUI

/// Formats a `Money` value for display: symbol, grouping, sign and color, always with the same rules.
/// The font and size are up to the caller; digits are monospaced and rounded.
struct AmountText: View {
    enum Style {
        /// Plain text in the inherited color; a "−" only if negative. Good for totals and prices.
        case plain
        /// Movement amounts: negatives in ink with "−", positives in green with "+".
        /// The sign is always there, so color is never the only cue.
        case signed
    }

    let money: Money
    var style: Style = .plain

    @Environment(\.locale) private var locale

    init(_ money: Money, style: Style = .plain) {
        self.money = money
        self.style = style
    }

    var body: some View {
        Text(verbatim: money.formattedCompact(signDisplay: style == .signed ? .always : .negativeOnly, locale: locale))
            .monospacedDigit()
            .fontDesign(.rounded)
            .foregroundStyle(isPositiveSigned ? AnyShapeStyle(Palette.positive) : AnyShapeStyle(.foreground))
            // VoiceOver reads the full localized amount instead of "euro sign, 1 8 6 0".
            .accessibilityLabel(Text(verbatim: money.formatted(locale: locale)))
    }

    private var isPositiveSigned: Bool {
        style == .signed && money.cents > 0
    }
}

#if DEBUG

#Preview("AmountText") {
    VStack(alignment: .leading, spacing: 8) {
        AmountText(Money(cents: 1_248_000)).font(.largeTitle.bold())
        AmountText(Money(cents: -4_850), style: .signed)
        AmountText(Money(cents: 190_000), style: .signed)
        AmountText(Money(cents: 12_345), style: .plain)
        AmountText(Money(cents: -4_850), style: .plain)
    }
    .font(.title3)
    .previewCanvas()
}

#endif
