//
//  ChartsView.swift
//  billy
//

import CoreData
import SwiftUI

/// The Dati tab: how spending (or income) changes month after month, and how the balance moves over time.
/// Like the other tabs it has a native title in a `NavigationStack`: large at the top, and it stays in the bar,
/// small, when the page scrolls.
struct ChartsView: View {
    // Live queries: the charts redraw when accounts or movements change.
    @FetchRequest(sortDescriptors: [], predicate: .personalHouseholds)
    private var households: FetchedResults<Household>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var accounts: FetchedResults<Account>

    @FetchRequest(sortDescriptors: [], predicate: .inPersonalHousehold)
    private var movements: FetchedResults<Movement>

    var body: some View {
        // Reading the results makes the dependency explicit: any insert, delete or edit re-evaluates the charts.
        let _ = (accounts.count, movements.count)

        NavigationStack {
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
            .navigationTitle("Dati")
        }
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

    /// What the monthly chart shows.
    private enum Mode: Hashable {
        case expense
        case income
        /// Income and spending side by side.
        case both
    }

    @State private var mode: Mode = .expense
    /// How many months the charts look back.
    @State private var months = 6
    /// The month the category ring talks about (any day of it).
    @State private var ringMonth = Date.now

    var body: some View {
        let now = Date.now
        let history = ChartData.balanceHistory(
            snapshot.movements, initialCents: snapshot.initialCents, currencyCode: snapshot.currencyCode, months: months, now: now
        )

        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                Picker("Cosa mostrare", selection: $mode) {
                    Text("Spese").tag(Mode.expense)
                    Text("Entrate").tag(Mode.income)
                    Text("Insieme").tag(Mode.both)
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(maxWidth: .infinity)

                BlockCard {
                    VStack(alignment: .leading, spacing: 12) {
                        HStack {
                            Text(monthlyTitle)
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Spacer(minLength: 8)
                            rangePicker
                        }
                        monthlyChart(now: now)
                    }
                }

                if mode != .income {
                    BlockCard {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack {
                                Text("Dove vanno i soldi")
                                    .font(.headline)
                                    .accessibilityAddTraits(.isHeader)
                                Spacer(minLength: 8)
                                monthPicker(now: now)
                            }
                            categoryRing
                        }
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
        // A shorter range may no longer contain the chosen month: start again from the current one.
        .onChange(of: months) { ringMonth = .now }
    }

    // Typed as LocalizedStringKey so the literals are translatable (a ternary of literals would become a plain String).
    private var monthlyTitle: LocalizedStringKey {
        switch mode {
        case .expense: "Spese per mese"
        case .income: "Entrate per mese"
        case .both: "Entrate e spese per mese"
        }
    }

    @ViewBuilder
    private func monthlyChart(now: Date) -> some View {
        switch mode {
        case .expense, .income:
            let totals = ChartData.monthlyTotals(
                snapshot.movements, kind: mode == .income ? .income : .expense,
                currencyCode: snapshot.currencyCode, months: months, now: now
            )
            MonthlyBarChart(
                totals: totals,
                averageCents: ChartData.averageOfCompletedMonths(totals),
                currencyCode: snapshot.currencyCode
            )
        case .both:
            MonthlyFlowChart(
                flows: ChartData.monthlyFlows(snapshot.movements, currencyCode: snapshot.currencyCode, months: months, now: now),
                currencyCode: snapshot.currencyCode
            )
        }
    }

    // MARK: Category ring

    @ViewBuilder
    private var categoryRing: some View {
        let slices = ChartData.categoryBreakdown(snapshot.movements, month: ringMonth, now: .now, currencyCode: snapshot.currencyCode)
        if slices.isEmpty {
            Text("Nessuna spesa in questo mese.")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 120)
        } else {
            CategoryRingChart(slices: slices, currencyCode: snapshot.currencyCode)
        }
    }

    /// The months of the chosen range, newest first.
    private func monthPicker(now: Date) -> some View {
        let options = ChartData.monthlyTotals(
            snapshot.movements, kind: .expense, currencyCode: snapshot.currencyCode, months: months, now: now
        ).reversed().map(\.month)
        return Picker("Mese", selection: monthSelection) {
            ForEach(options, id: \.self) { month in
                Text(month, format: .dateTime.month(.abbreviated).year()).tag(month)
            }
        }
        .pickerStyle(.menu)
        .labelsHidden()
    }

    /// The picker works on first-of-the-month dates; the state may hold any day of the month.
    private var monthSelection: Binding<Date> {
        Binding(
            get: { ChartData.startOfMonth(ringMonth) },
            set: { ringMonth = $0 }
        )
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

#if DEBUG

#Preview("Dati · chiaro · viola") {
    ChartsView().previewScreen(accent: .violet, appearance: .light)
}

#Preview("Dati · scuro · arancio") {
    ChartsView().previewScreen(accent: .orange, appearance: .dark)
}

#Preview("Dati · vuoto") {
    ChartsEmptyState().previewScreen()
}

#endif
