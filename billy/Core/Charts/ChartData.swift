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
    /// Only the category breakdown reads it; the other charts don't care.
    var category: CategoryCode = .altro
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

    /// Income and spending of one month, side by side.
    struct MonthlyFlow: Equatable, Identifiable, Sendable {
        let month: Date
        let incomeCents: Int64
        let expenseCents: Int64
        let isCurrent: Bool

        /// What is left (or missing) at the end of the month: income minus spending.
        var netCents: Int64 { incomeCents - expenseCents }
        var id: Date { month }
    }

    /// One slice of the spending breakdown.
    struct CategorySlice: Equatable, Identifiable, Sendable {
        let category: CategoryCode
        let cents: Int64

        var id: CategoryCode { category }
    }

    // MARK: What counts

    /// A movement dated after today has not happened yet: it is planned, and it counts for nothing (not the balance,
    /// not the month's totals, not the ring) until its day comes. All of today counts, whatever the time of day.
    /// The ONE rule behind the Home total, the account balances and the charts, so they always agree.
    static func isFuture(_ date: Date, now: Date, calendar: Calendar = .current) -> Bool {
        calendar.startOfDay(for: date) > calendar.startOfDay(for: now)
    }

    // MARK: Monthly totals

    /// Total of `kind` for each of the last `months` months (oldest first, the current month last).
    /// Transfers are never spending: ask for `.expense` or `.income`. Planned (future) movements are not counted yet.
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
                .filter { $0.date >= start && $0.date < end && !isFuture($0.date, now: now, calendar: calendar) }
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

    // MARK: Income and spending together

    /// Income and spending for each of the last `months` months (oldest first, the current month last).
    static func monthlyFlows(
        _ movements: [ChartMovement],
        currencyCode: String,
        months: Int,
        now: Date,
        calendar: Calendar = .current
    ) -> [MonthlyFlow] {
        let income = monthlyTotals(movements, kind: .income, currencyCode: currencyCode, months: months, now: now, calendar: calendar)
        let expenses = monthlyTotals(movements, kind: .expense, currencyCode: currencyCode, months: months, now: now, calendar: calendar)
        return zip(income, expenses).map {
            MonthlyFlow(month: $0.month, incomeCents: $0.cents, expenseCents: $1.cents, isCurrent: $0.isCurrent)
        }
    }

    // MARK: Where the money goes

    /// Spending of the month of `month`, by category, biggest first. At most `maxSlices` slices: the smallest ones
    /// are folded into "Altro" so the ring stays readable. Categories with nothing spent are left out.
    /// Planned (future) spending is not counted yet, so it needs to know what day it is: `now`.
    static func categoryBreakdown(
        _ movements: [ChartMovement],
        month: Date,
        now: Date,
        currencyCode: String,
        maxSlices: Int = 6,
        calendar: Calendar = .current
    ) -> [CategorySlice] {
        let start = startOfMonth(month, calendar: calendar)
        let end = calendar.date(byAdding: .month, value: 1, to: start) ?? start

        var perCategory: [CategoryCode: Int64] = [:]
        for movement in movements where movement.kind == .expense && movement.currencyCode == currencyCode
            && movement.date >= start && movement.date < end && !isFuture(movement.date, now: now, calendar: calendar) {
            perCategory[movement.category, default: 0] += movement.cents
        }

        // Ties are broken by the category order, so the result never depends on dictionary ordering.
        let order = CategoryCode.allCases
        func rank(_ category: CategoryCode) -> Int { order.firstIndex(of: category) ?? order.count }
        let sorted = perCategory
            .filter { $0.value > 0 }
            .sorted { $0.value != $1.value ? $0.value > $1.value : rank($0.key) < rank($1.key) }
            .map { CategorySlice(category: $0.key, cents: $0.value) }

        let limit = max(2, maxSlices)
        guard sorted.count > limit else { return sorted }

        let kept = Array(sorted.prefix(limit - 1))
        let folded = sorted.dropFirst(limit - 1).reduce(Int64(0)) { $0 + $1.cents }
        // "Altro" may already be among the biggest: then the small ones join it instead of making a second one.
        let others = kept.first { $0.category == .altro }
        let merged = kept.filter { $0.category != .altro } + [CategorySlice(category: .altro, cents: (others?.cents ?? 0) + folded)]
        return merged.sorted { $0.cents > $1.cents }
    }

    /// Whole percent of `total` that `part` is (a ratio, not an amount of money).
    static func percent(_ part: Int64, of total: Int64) -> Int {
        guard total > 0 else { return 0 }
        return Int((part * 100 + total / 2) / total)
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
            // Up to the end of the month, but never what is still planned: so the current month ends at today,
            // all of it, and the last point is the same number as the Home total.
            let cutoff = nextStart.addingTimeInterval(-1)
            let balance = relevant
                .filter { $0.date <= cutoff && !isFuture($0.date, now: now, calendar: calendar) }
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
