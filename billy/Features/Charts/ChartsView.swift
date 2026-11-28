//
//  ChartsView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Charts tab: how spending (or income) changes month after month, and how the balance moves over time.
struct ChartsView: View {
    // Live queries: the charts redraw when accounts or movements change.
    @FetchRequest(sortDescriptors: [])
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [])
    private var accounts: FetchedResults<Account>

    @FetchRequest(sortDescriptors: [])
    private var movements: FetchedResults<Movement>

    var body: some View {
        // Reading the results makes the dependency explicit: any insert, delete or edit re-evaluates the charts.
        let _ = (accounts.count, movements.count)

        Group {
            if let household = households.first, !accounts.isEmpty {
                let snapshot = ChartsSnapshot(household: household)
                if snapshot.hasHistory {
                    ChartsContent(snapshot: snapshot)
                } else {
                    ChartsEmptyState()
                }
            } else {
                ChartsEmptyState()
            }
        }
        .screenBackground()
    }
}

private struct ChartsEmptyState: View {
    var body: some View {
        ContentUnavailableView(
            "Ancora niente da mostrare",
            systemImage: "chart.bar.xaxis",
            description: Text("Appena scrivi qualche movimento, qui vedrai come cambiano le tue spese mese dopo mese.")
        )
    }
}

private struct ChartsContent: View {
    let snapshot: ChartsSnapshot

    /// What the bar chart counts: spending or income.
    @State private var kind: MovementKind = .expense
    /// How many months the charts look back.
    @State private var months = 6

    var body: some View {
        let now = Date.now
        let totals = ChartData.monthlyTotals(
            snapshot.movements, kind: kind, currencyCode: snapshot.currencyCode, months: months, now: now
        )
        let history = ChartData.balanceHistory(
            snapshot.movements, initialCents: snapshot.initialCents, currencyCode: snapshot.currencyCode, months: months, now: now
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Text("Grafici")
                    .font(.system(.largeTitle, design: .rounded, weight: .heavy))
                    .accessibilityAddTraits(.isHeader)

                Picker("Cosa mostrare", selection: $kind) {
                    Text("Spese").tag(MovementKind.expense)
                    Text("Entrate").tag(MovementKind.income)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)

                BlockCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(barChartTitle)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 8)
                            rangePicker
                        }
                        MonthlyBarChart(
                            totals: totals,
                            averageCents: ChartData.averageOfCompletedMonths(totals),
                            currencyCode: snapshot.currencyCode
                        )
                    }
                }

                BlockCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Saldo nel tempo")
                            .font(.headline)
                            .accessibilityAddTraits(.isHeader)
                        TrendChart(
                            history: history,
                            trend: ChartData.trend(from: history),
                            monthlyChangeCents: ChartData.averageMonthlyChange(history),
                            currencyCode: snapshot.currencyCode
                        )
                    }
                }
            }
            .padding(Metrics.screenPadding)
            .frame(maxWidth: Metrics.maxContentWidth)
            .frame(maxWidth: .infinity)
        }
    }

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var barChartTitle: LocalizedStringKey {
        kind == .expense ? "Spese per mese" : "Entrate per mese"
    }

    private var rangePicker: some View {
        Picker("Periodo", selection: $months) {
            Text("6 mesi").tag(6)
            Text("12 mesi").tag(12)
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }
}

#Preview("Grafici · chiaro · viola") {
    ChartsView().previewScreen(accent: .violet, appearance: .light)
}

#Preview("Grafici · scuro · arancio") {
    ChartsView().previewScreen(accent: .orange, appearance: .dark)
}

#Preview("Grafici · vuoto") {
    ChartsEmptyState().previewScreen()
}
