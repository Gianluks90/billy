//
//  MonthlyFlowChart.swift
//  billy
//

import Charts
import SwiftUI

/// Income and spending of each month side by side, with what is left at the end of the month in the summary.
/// Touch or hover a month to read it; without a selection the summary talks about the current month.
///
/// Meant to live inside a `BlockCard` (it reads the card's secondary text color).
struct MonthlyFlowChart: View {
    let flows: [ChartData.MonthlyFlow]
    let currencyCode: String

    @State private var selectedMonth: Date?

    @Environment(\.locale) private var locale
    @Environment(\.blockSecondary) private var secondary

    private enum Series: String, Plottable {
        case income = "Entrate"
        case expense = "Spese"
    }

    private var spendingBar: Color { Palette.muted.opacity(0.75) }

    /// The month the summary above the chart talks about.
    private var highlighted: ChartData.MonthlyFlow? {
        if let selectedMonth,
           let match = flows.first(where: { Calendar.current.isDate($0.month, equalTo: selectedMonth, toGranularity: .month) }) {
            return match
        }
        return flows.last
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            summary
            chart
                .frame(height: 220)
            legend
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
                    AmountText(Money(cents: highlighted.netCents, currencyCode: currencyCode), style: .signed)
                        .font(.system(.title, design: .rounded, weight: .heavy))
                        .lineLimit(1)
                        .minimumScaleFactor(0.6)
                    Text("Entrate meno spese")
                        .font(.subheadline)
                        .foregroundStyle(secondary)
                }
            }
            Spacer(minLength: 8)
            if let highlighted {
                VStack(alignment: .trailing, spacing: 2) {
                    figure("Entrate", highlighted.incomeCents)
                    figure("Spese", highlighted.expenseCents)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func figure(_ title: LocalizedStringKey, _ cents: Int64) -> some View {
        HStack(spacing: 6) {
            Text(title)
                .font(.subheadline)
                .foregroundStyle(secondary)
            AmountText(Money(cents: cents, currencyCode: currencyCode))
                .font(.system(.body, design: .rounded, weight: .bold))
        }
    }

    // MARK: Chart

    private var chart: some View {
        Chart {
            ForEach(flows) { flow in
                BarMark(
                    x: .value("Mese", flow.month, unit: .month),
                    y: .value("Importo", plotValue(flow.incomeCents))
                )
                .position(by: .value("Tipo", Series.income))
                .foregroundStyle(by: .value("Tipo", Series.income))
                .cornerRadius(5)
                .accessibilityLabel(Text(flow.month, format: .dateTime.month(.wide).year()))
                .accessibilityValue(Text(verbatim: spoken("Entrate", flow.incomeCents)))

                BarMark(
                    x: .value("Mese", flow.month, unit: .month),
                    y: .value("Importo", plotValue(flow.expenseCents))
                )
                .position(by: .value("Tipo", Series.expense))
                .foregroundStyle(by: .value("Tipo", Series.expense))
                .cornerRadius(5)
                .accessibilityLabel(Text(flow.month, format: .dateTime.month(.wide).year()))
                .accessibilityValue(Text(verbatim: spoken("Spese", flow.expenseCents)))
            }
        }
        .chartForegroundStyleScale([Series.income: Palette.positive, Series.expense: spendingBar])
        .chartLegend(.hidden)
        .chartXSelection(value: $selectedMonth)
        .chartXAxis {
            AxisMarks(values: .stride(by: .month)) { _ in
                AxisValueLabel(format: flows.count > 6 ? .dateTime.month(.narrow) : .dateTime.month(.abbreviated))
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

    /// Own legend: the colors are never the only cue, each swatch has its name.
    private var legend: some View {
        HStack(spacing: 16) {
            LegendSwatch(color: Palette.positive, title: "Entrate")
            LegendSwatch(color: spendingBar, title: "Spese")
        }
        .accessibilityHidden(true)
    }

    // MARK: Helpers

    /// The chart needs a number to plot; it is only used for drawing (the amounts shown as text are `Money`).
    private func plotValue(_ cents: Int64) -> Double {
        Double(cents) / 100
    }

    private func spoken(_ title: String, _ cents: Int64) -> String {
        "\(title): \(Money(cents: cents, currencyCode: currencyCode).formatted(locale: locale))"
    }
}

private struct LegendSwatch: View {
    let color: Color
    let title: LocalizedStringKey

    @Environment(\.blockSecondary) private var secondary

    var body: some View {
        HStack(spacing: 6) {
            RoundedRectangle(cornerRadius: 3, style: .continuous)
                .fill(color)
                .frame(width: 14, height: 14)
            Text(title)
                .font(.footnote)
                .foregroundStyle(secondary)
        }
    }
}

#if DEBUG

#Preview("MonthlyFlowChart") {
    let calendar = Calendar.current
    let start = ChartData.startOfMonth(.now)
    let income: [Int64] = [190_000, 190_000, 215_000, 190_000, 190_000, 190_000]
    let expenses: [Int64] = [150_000, 171_000, 133_000, 168_000, 142_000, 96_000]
    let flows = income.indices.map { index in
        ChartData.MonthlyFlow(
            month: calendar.date(byAdding: .month, value: index - (income.count - 1), to: start) ?? start,
            incomeCents: income[index],
            expenseCents: expenses[index],
            isCurrent: index == income.count - 1
        )
    }
    return BlockCard {
        MonthlyFlowChart(flows: flows, currencyCode: "EUR")
    }
    .previewCanvas()
}

#endif
