//
//  MonthlyBarChart.swift
//  billy
//

import Charts
import SwiftUI

/// One bar per month, the highlighted month in the accent color, and a dashed line with the average.
/// Touch or hover a bar to highlight that month; without a selection the highlighted month is the current one.
///
/// Meant to live inside a `BlockCard` (it reads the card's secondary text color).
struct MonthlyBarChart: View {
    let totals: [ChartData.MonthlyTotal]
    /// The average of the completed months, drawn as a dashed line. Nil draws no line.
    let averageCents: Int64?
    let currencyCode: String

    @State private var selectedMonth: Date?

    @Environment(ThemeStore.self) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.blockSecondary) private var secondary

    /// Bars that are not highlighted: muted ink, still 3:1 against the card.
    private var neutralBar: Color { Palette.muted.opacity(0.75) }

    /// The month the summary above the chart talks about.
    private var highlighted: ChartData.MonthlyTotal? {
        if let selectedMonth,
           let match = totals.first(where: { Calendar.current.isDate($0.month, equalTo: selectedMonth, toGranularity: .month) }) {
            return match
        }
        return totals.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            chart
                .frame(height: 220)
        }
    }

    // MARK: Summary (the same information as the chart, in text)

    private var summary: some View {
        HStack(alignment: .lastTextBaseline) {
            if let highlighted {
                VStack(alignment: .leading, spacing: 2) {
                    Text(highlighted.month, format: .dateTime.month(.wide).year())
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                    AmountText(Money(cents: highlighted.cents, currencyCode: currencyCode))
                        .font(.system(.title, design: .rounded, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            Spacer(minLength: 8)
            if let averageCents {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Media mensile")
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                    AmountText(Money(cents: averageCents, currencyCode: currencyCode))
                        .font(.system(.title3, design: .rounded, weight: .bold))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Chart

    private var chart: some View {
        Chart {
            ForEach(totals) { total in
                BarMark(
                    x: .value("Mese", total.month, unit: .month),
                    y: .value("Importo", plotValue(total.cents))
                )
                .foregroundStyle(total.id == highlighted?.id ? theme.accentColor : neutralBar)
                .cornerRadius(6)
                .accessibilityLabel(Text(total.month, format: .dateTime.month(.wide).year()))
                .accessibilityValue(Text(verbatim: spoken(total.cents)))
            }

            if let averageCents {
                RuleMark(y: .value("Media", plotValue(averageCents)))
                    .lineStyle(StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                    .foregroundStyle(Palette.ink.opacity(0.7))
                    .accessibilityLabel(Text("Media mensile"))
                    .accessibilityValue(Text(verbatim: spoken(averageCents)))
            }
        }
        .chartXSelection(value: $selectedMonth)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: totals.count > 6 ? .dateTime.month(.narrow) : .dateTime.month(.abbreviated))
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 4)) { value in
                AxisGridLine()
                AxisValueLabel {
                    if let amount = value.as(Double.self) {
                        Text(amount, format: .number.notation(.compactName))
                    }
                }
            }
        }
    }

    // MARK: Helpers

    /// The chart needs a number to plot; it is only used for drawing (the amounts shown as text are `Money`).
    private func plotValue(_ cents: Int64) -> Double {
        Double(cents) / 100
    }

    private func spoken(_ cents: Int64) -> String {
        Money(cents: cents, currencyCode: currencyCode).formatted(locale: locale)
    }
}

#if DEBUG

#Preview("MonthlyBarChart") {
    let calendar = Calendar.current
    let start = ChartData.startOfMonth(.now)
    let cents: [Int64] = [0, 118_000, 142_500, 131_000, 176_000, 98_500, 61_000]
    let totals = cents.enumerated().map { index, value in
        ChartData.MonthlyTotal(
            month: calendar.date(byAdding: .month, value: index - (cents.count - 1), to: start) ?? start,
            cents: value,
            isCurrent: index == cents.count - 1
        )
    }
    return BlockCard {
        MonthlyBarChart(
            totals: totals,
            averageCents: ChartData.averageOfCompletedMonths(totals),
            currencyCode: "EUR"
        )
    }
    .previewCanvas()
}

#endif
