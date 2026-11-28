//
//  ChartData.swift
//  billy
//

import Foundation

/// What the charts need to know about a movement: plain values, no Core Data.
nonisolated struct ChartMovement: Equatable, Sendable {
    let date: Date
    let kind: MovementKind
    /// Always positive, like in the database.
    let cents: Int64
    /// Currency of the account the movement belongs to.
    let currencyCode: String
}

/// The numbers behind the charts. Pure functions of the movements and the clock, so they are easy to test.
/// Amounts stay in cents; only the drawing code turns them into numbers to plot.
nonisolated enum ChartData {
    struct MonthlyTotal: Equatable, Identifiable, Sendable {
        /// First day of the month.
        let month: Date
        let cents: Int64
        /// The month in progress: its total is still growing.
        let isCurrent: Bool

        var id: Date { month }
    }

    struct BalancePoint: Equatable, Identifiable, Sendable {
        let date: Date
        let cents: Int64

        var id: Date { date }
    }

    // MARK: Monthly totals

    /// Total of `kind` for each of the last `months` months (oldest first, the current month last).
    /// Transfers are never spending: ask for `.expense` or `.income`.
    static func monthlyTotals(
        _ movements: [ChartMovement],
        kind: MovementKind,
        currencyCode: String,
        months: Int,
        now: Date,
        calendar: Calendar = .current
    ) -> [MonthlyTotal] {
        let currentStart = startOfMonth(now, calendar: calendar)
        let relevant = movements.filter { $0.kind == kind && $0.currencyCode == currencyCode }

        return stride(from: max(1, months) - 1, through: 0, by: -1).map { offset in
            let start = calendar.date(byAdding: .month, value: -offset, to: currentStart) ?? currentStart
            let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start
            let total = relevant
                .filter { $0.date >= start && $0.date < end }
                .reduce(Int64(0)) { $0 + $1.cents }
            return MonthlyTotal(month: start, cents: total, isCurrent: offset == 0)
        }
    }

    /// The average month, from the COMPLETED months only: the month in progress is partial and would pull it down.
    /// Months before the first one with anything in them don't count (someone who started using the app
    /// recently has no "zero" months behind them). Nil when there is nothing to average.
    static func averageOfCompletedMonths(_ totals: [MonthlyTotal]) -> Int64? {
        let completed = totals.filter { !$0.isCurrent }.drop { $0.cents == 0 }
        guard !completed.isEmpty else { return nil }
        let sum = completed.reduce(Int64(0)) { $0 + $1.cents }
        let count = Int64(completed.count)
        return (sum + count / 2) / count
    }

    // MARK: Balance over time

    /// The total balance at the end of each of the last `months` months, and today for the current one.
    /// Starts at the month of the first movement: before that there is no history to draw.
    /// Spending lowers the balance, income raises it, transfers between your own accounts change nothing.
    static func balanceHistory(
        _ movements: [ChartMovement],
        initialCents: Int64,
        currencyCode: String,
        months: Int,
        now: Date,
        calendar: Calendar = .current
    ) -> [BalancePoint] {
        let relevant = movements.filter { $0.currencyCode == currencyCode && $0.kind != .transfer }
        guard let firstDate = relevant.map(\.date).min() else { return [] }

        let currentStart = startOfMonth(now, calendar: calendar)
        let firstStart = startOfMonth(firstDate, calendar: calendar)

        return stride(from: max(1, months) - 1, through: 0, by: -1).compactMap { offset in
            let start = calendar.date(byAdding: .month, value: -offset, to: currentStart) ?? currentStart
            guard start >= firstStart else { return nil }

            let nextStart = calendar.date(byAdding: .month, value: 1, to: start) ?? start
            let isCurrent = offset == 0
            let cutoff = isCurrent ? now : nextStart.addingTimeInterval(-1)
            let balance = relevant
                .filter { $0.date <= cutoff }
                .reduce(initialCents) { $0 + $1.kind.sign * $1.cents }
            // The last day of the month at the start of the day, or today.
            let pointDate = isCurrent ? now : (calendar.date(byAdding: .day, value: -1, to: nextStart) ?? start)
            return BalancePoint(date: pointDate, cents: balance)
        }
    }

    // MARK: Trend

    /// How much the balance changes in an average month, from the completed months (up to the last six changes).
    /// Needs at least two completed months; nil otherwise.
    static func averageMonthlyChange(_ history: [BalancePoint]) -> Int64? {
        // The last point is "today", in the current (partial) month: leave it out.
        let completed = Array(history.dropLast().suffix(7))
        guard completed.count >= 2 else { return nil }
        let changes = zip(completed, completed.dropFirst()).map { $1.cents - $0.cents }
        let sum = changes.reduce(Int64(0), +)
        let count = Int64(changes.count)
        return (sum + (sum >= 0 ? count / 2 : -count / 2)) / count
    }

    /// A simple continuation of the history: today's balance plus the average monthly change, month after month.
    /// It is a TREND, not a forecast: it knows nothing about the recurring payments (that is the Forecast, step 7).
    /// The first point is today, so the dashed line starts where the real one ends. Empty if there is no trend yet.
    static func trend(
        from history: [BalancePoint],
        monthsAhead: Int = 3,
        calendar: Calendar = .current
    ) -> [BalancePoint] {
        guard let today = history.last, let change = averageMonthlyChange(history) else { return [] }
        let currentStart = startOfMonth(today.date, calendar: calendar)

        let ahead = (1...max(1, monthsAhead)).compactMap { step -> BalancePoint? in
            guard
                let nextStart = calendar.date(byAdding: .month, value: step + 1, to: currentStart),
                let endOfMonth = calendar.date(byAdding: .day, value: -1, to: nextStart)
            else { return nil }
            return BalancePoint(date: endOfMonth, cents: today.cents + change * Int64(step))
        }
        return [today] + ahead
    }

    // MARK: Helpers

    static func startOfMonth(_ date: Date, calendar: Calendar = .current) -> Date {
        calendar.date(from: calendar.dateComponents([.year, .month], from: date)) ?? date
    }
}
