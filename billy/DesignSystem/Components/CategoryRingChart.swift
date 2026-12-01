//
//  CategoryRingChart.swift
//  billy
//

import Charts
import SwiftUI

/// Where the money went in a month: a ring (a donut, not a pie) with one slice per category, the total in the
/// middle, and under it a list with name, amount and percent, so the colors are never the only cue.
/// Touch or hover a slice and the middle shows that category.
///
/// Meant to live inside a `BlockCard` (it reads the card's secondary text color).
struct CategoryRingChart: View {
    let slices: [ChartData.CategorySlice]
    let currencyCode: String

    /// The angle under the finger, in the same units as the slice values (a running sum).
    @State private var selectedAngle: Double?

    @Environment(\.locale) private var locale
    @Environment(\.blockSecondary) private var secondary

    private var totalCents: Int64 { slices.reduce(0) { $0 + $1.cents } }

    /// The slice under `selectedAngle`: slices are laid out in order, so find where the running sum passes it.
    private var selected: ChartData.CategorySlice? {
        guard let selectedAngle else { return nil }
        var running = 0.0
        for slice in slices {
            running += plotValue(slice.cents)
            if selectedAngle <= running { return slice }
        }
        return nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            ring
                .frame(height: 220)
            VStack(spacing: 10) {
                ForEach(slices) { slice in
                    row(for: slice)
                }
            }
        }
    }

    // MARK: Ring

    private var ring: some View {
        Chart(slices) { slice in
            SectorMark(
                angle: .value("Importo", plotValue(slice.cents)),
                innerRadius: .ratio(0.62),
                angularInset: 2
            )
            .cornerRadius(5)
            .foregroundStyle(Color(slice.category.tintRGB))
            .opacity(selected == nil || selected?.id == slice.id ? 1 : 0.35)
            .accessibilityLabel(Text(slice.category.title))
            .accessibilityValue(Text(verbatim: spoken(slice)))
        }
        .chartAngleSelection(value: $selectedAngle)
        .chartBackground { proxy in
            GeometryReader { geometry in
                if let frame = proxy.plotFrame {
                    let rect = geometry[frame]
                    center
                        .frame(width: rect.width * 0.55)
                        .position(x: rect.midX, y: rect.midY)
                }
            }
        }
    }

    /// The total, or the category under the finger.
    private var center: some View {
        VStack(spacing: 2) {
            if let selected {
                Text(selected.category.title)
                    .font(.subheadline)
                    .foregroundStyle(secondary)
                AmountText(Money(cents: selected.cents, currencyCode: currencyCode))
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            } else {
                Text("Spese del mese")
                    .font(.subheadline)
                    .foregroundStyle(secondary)
                    .multilineTextAlignment(.center)
                AmountText(Money(cents: totalCents, currencyCode: currencyCode))
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .minimumScaleFactor(0.6)
                    .lineLimit(1)
            }
        }
        .accessibilityHidden(true) // the list below says the same
    }

    // MARK: List

    private func row(for slice: ChartData.CategorySlice) -> some View {
        HStack(spacing: 12) {
            CategoryIcon(slice.category)
            Text(slice.category.title)
                .font(.body)
            Spacer(minLength: 8)
            Text(verbatim: "\(ChartData.percent(slice.cents, of: totalCents))%")
                .font(.subheadline)
                .monospacedDigit()
                .foregroundStyle(secondary)
            AmountText(Money(cents: slice.cents, currencyCode: currencyCode))
                .font(.system(.body, design: .rounded, weight: .semibold))
                .fixedSize()
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(slice.category.title))
        .accessibilityValue(Text(verbatim: spoken(slice)))
    }

    // MARK: Helpers

    /// The chart needs a number to plot; it is only used for drawing (the amounts shown as text are `Money`).
    private func plotValue(_ cents: Int64) -> Double {
        Double(cents) / 100
    }

    private func spoken(_ slice: ChartData.CategorySlice) -> String {
        let amount = Money(cents: slice.cents, currencyCode: currencyCode).formatted(locale: locale)
        return "\(amount), \(ChartData.percent(slice.cents, of: totalCents))%"
    }
}

#if DEBUG

#Preview("CategoryRingChart") {
    BlockCard {
        CategoryRingChart(
            slices: [
                .init(category: .casa, cents: 78_000),
                .init(category: .cibo, cents: 41_500),
                .init(category: .finanziamenti, cents: 12_000),
                .init(category: .shopping, cents: 14_000),
                .init(category: .svago, cents: 9_000),
                .init(category: .altro, cents: 3_500)
            ],
            currencyCode: "EUR"
        )
    }
    .previewCanvas()
}

#endif
