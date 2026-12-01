//
//  GoalProgressBlock.swift
//  billy
//

import SwiftUI

/// A savings goal: title, "saved of target", a progress bar and a short message.
/// The bar is a native `Gauge`, tinted with the accent from the environment.
struct GoalProgressBlock: View {
    let title: String
    let saved: Money
    let target: Money
    let message: LocalizedStringKey

    var body: some View {
        BlockCard {
            Content(title: title, saved: saved, target: target, message: message)
        }
    }

    /// Separate view so it can read the secondary color that `BlockCard` puts in the environment.
    private struct Content: View {
        let title: String
        let saved: Money
        let target: Money
        let message: LocalizedStringKey

        @Environment(\.blockSecondary) private var secondary
        @Environment(\.locale) private var locale

        /// Share of the target reached, 0...1. A ratio for the bar, not an amount of money.
        private var fraction: Double {
            guard target.cents > 0 else { return 0 }
            return min(max(Double(saved.cents) / Double(target.cents), 0), 1)
        }

        var body: some View {
            let savedText = saved.formattedCompact(locale: locale)
            let targetText = target.formattedCompact(locale: locale)
            let percent = Int((fraction * 100).rounded())

            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text(verbatim: title)
                        .font(.headline)
                    Spacer(minLength: 8)
                    Text("\(savedText) di \(targetText)", comment: "Goal progress: first is the saved amount, second the target, e.g. '€ 1.860 di € 3.000'.")
                        .font(.subheadline)
                        .monospacedDigit()
                        .foregroundStyle(secondary)
                }
                Gauge(value: fraction) {
                    Text(verbatim: title)
                }
                .gaugeStyle(.linearCapacity)
                .labelsHidden()
                .accessibilityValue(Text("\(percent)%", comment: "Goal progress percentage, read by VoiceOver."))

                Text(message)
                    .font(.subheadline)
                    .foregroundStyle(secondary)
            }
        }
    }
}

#if DEBUG

#Preview("GoalProgressBlock") {
    GoalProgressBlock(
        title: "Vacanza",
        saved: Money(cents: 186_000),
        target: Money(cents: 300_000),
        message: "Ci sei quasi, Gian: 62%"
    )
    .previewCanvas()
}

#endif
