//
//  ForecastEstimates.swift
//  billy
//
//  The two guesses behind the forecast, kept apart from it so each can be tested alone: how much an income can be
//  counted on, and how much is spent in a month on things that are not recurring payments.
//

import Foundation

/// An expense that already happened, as the estimate sees it.
nonisolated struct SpendingSample: Equatable, Sendable {
    let date: Date
    /// Positive, in cents.
    let cents: Int64
    /// It came from a recurring payment: those are in the forecast one by one, so they don't count in the average.
    let isRecurringPayment: Bool
}

nonisolated enum ForecastEstimates {
    /// How many of the last registered amounts are looked at.
    static let incomeMemory = 3

    /// The amount to count on for an income: the LOWEST of the last three amounts really written down (the pay that
    /// changes every month is counted prudently: close to the average unless a career changes), or the usual amount
    /// until there is something written down.
    /// - Parameter registeredCents: the amounts written down, the most recent first.
    static func expectedIncome(usualCents: Int64, registeredCents: [Int64]) -> Int64 {
        registeredCents.filter { $0 > 0 }.prefix(incomeMemory).min() ?? usualCents
    }

    /// What is spent in an average month on everything that is not a recurring payment: the average of the last
    /// three COMPLETED months (the current one is partial and would drag it down). Months before the first movement
    /// of any kind don't count (someone who started recently has no "zero" months behind them). Nil when there is no
    /// completed month to look at: too early to say.
    /// - Parameters:
    ///   - samples: expenses that already happened (not planned ones).
    ///   - historyStart: the date of the first movement of any kind.
    static func variableMonthlyCents(
        _ samples: [SpendingSample], historyStart: Date?, now: Date, calendar: Calendar = .current
    ) -> Int64? {
        guard let historyStart else { return nil }
        let currentStart = ChartData.startOfMonth(now, calendar: calendar)
        let firstStart = ChartData.startOfMonth(historyStart, calendar: calendar)

        let months = (1...3)
            .compactMap { calendar.date(byAdding: .month, value: -$0, to: currentStart) }
            .filter { $0 >= firstStart }
        guard !months.isEmpty else { return nil }

        let counted = samples.filter { !$0.isRecurringPayment }
        var total: Int64 = 0
        for start in months {
            guard let next = calendar.date(byAdding: .month, value: 1, to: start) else { continue }
            total += counted.filter { $0.date >= start && $0.date < next }.reduce(Int64(0)) { $0 + $1.cents }
        }
        let count = Int64(months.count)
        return (total + count / 2) / count // rounded to the nearest cent
    }
}
