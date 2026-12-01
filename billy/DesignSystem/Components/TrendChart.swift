//
//  TrendChart.swift
//  billy
//

import Charts
import SwiftUI

/// The balance over time as a solid line, continued by a dashed trend line.
/// The trend is a simple continuation of the average monthly change, NOT a forecast.
///
/// Meant to live inside a `BlockCard` (it reads the card's secondary text color).
struct TrendChart: View {
    let history: [ChartData.BalancePoint]
    /// Starts at today's point, so it begins where the solid line ends. Empty when there is no trend yet.
    let trend: [ChartData.BalancePoint]
    /// How much the balance changes in an average month, if known.
    let monthlyChangeCents: Int64?
    let currencyCode: String

    @Environment(ThemeStore.self) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.blockSecondary) private var secondary

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            chart
                .frame(height: 220)
            legend
        }
    }

    // MARK: Summary

    private var summary: some View {
        HStack(alignment: .lastTextBaseline) {
            if let today = history.last {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Saldo oggi")
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                    AmountText(Money(cents: today.cents, currencyCode: currencyCode))
                        .font(.system(.title, design: .rounded, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                }
            }
            Spacer(minLength: 8)
            if let monthlyChangeCents {
                VStack(alignment: .trailing, spacing: 2) {
                    Text("Variazione media al mese")
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                    AmountText(Money(cents: monthlyChangeCents, currencyCode: currencyCode), style: .signed)
                        .font(.system(.title3, design: .rounded, weight: .bold))
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    // MARK: Chart

    private var chart: some View {
        Chart {
            ForEach(history) { point in
                LineMark(
                    x: .value("Data", point.date),
                    y: .value("Saldo", plotValue(point.cents)),
                    series: .value("Serie", "Saldo")
                )
                .foregroundStyle(Palette.ink)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                .accessibilityHidden(true) // the points below carry the label and the value

                PointMark(
                    x: .value("Data", point.date),
                    y: .value("Saldo", plotValue(point.cents))
                )
                .foregroundStyle(Palette.ink)
                .symbolSize(36)
                .accessibilityLabel(Text(point.date, format: .dateTime.day().month(.wide).year()))
                .accessibilityValue(Text(verbatim: spoken(point.cents)))
            }

            ForEach(trend) { point in
                LineMark(
                    x: .value("Data", point.date),
                    y: .value("Saldo", plotValue(point.cents)),
                    series: .value("Serie", "Tendenza")
                )
                .foregroundStyle(theme.accentColor)
                .lineStyle(StrokeStyle(lineWidth: 2.5, lineCap: .round, dash: [6, 5]))
                .accessibilityLabel(Text(point.date, format: .dateTime.day().month(.wide).year()))
                .accessibilityValue(Text(verbatim: spoken(point.cents)))
            }
        }
        // A balance does not have to start from zero: let the line use the whole height.
        .chartYScale(domain: .automatic(includesZero: false))
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 5)) { _ in
                AxisValueLabel(format: .dateTime.month(.abbreviated))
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

    // MARK: Legend

    /// Solid line = what happened, dashed line = the trend. Not only a color difference.
    @ViewBuilder
    private var legend: some View {
        if trend.isEmpty {
            Text("Servono almeno due mesi completi per mostrare la tendenza.")
                .font(.footnote)
                .foregroundStyle(secondary)
        } else {
            HStack(spacing: 16) {
                LegendItem(title: "Saldo", color: Palette.ink, isDashed: false)
                LegendItem(title: "Tendenza", color: theme.accentColor, isDashed: true)
            }
            .font(.footnote)
            .foregroundStyle(secondary)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(Text("La linea tratteggiata è la tendenza: il saldo di oggi più la variazione media al mese. Non è una previsione."))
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

private struct LegendItem: View {
    let title: LocalizedStringKey
    let color: Color
    let isDashed: Bool

    var body: some View {
        HStack(spacing: 6) {
            Capsule()
                .stroke(color, style: StrokeStyle(lineWidth: 2.5, dash: isDashed ? [4, 3] : []))
                .frame(width: 24, height: 2.5)
            Text(title)
        }
    }
}

#if DEBUG

#Preview("TrendChart") {
    let calendar = Calendar.current
    let start = ChartData.startOfMonth(.now)
    let cents: [Int64] = [1_020_000, 1_090_000, 1_040_000, 1_150_000, 1_210_000, 1_248_000]
    let history = cents.enumerated().map { index, value in
        ChartData.BalancePoint(
            date: calendar.date(byAdding: .month, value: index - (cents.count - 1), to: start) ?? start,
            cents: value
        )
    }
    return BlockCard {
        TrendChart(
            history: history,
            trend: ChartData.trend(from: history),
            monthlyChangeCents: ChartData.averageMonthlyChange(history),
            currencyCode: "EUR"
        )
    }
    .previewCanvas()
}

#endif
