//
//  MonthBudget.swift
//  billy
//
//  The two figures of the Home sentence: what can be spent today and what is left at the end of the month.
//  Pure logic on top of the forecast.
//
//  Same idea as the formula in the project brief (liquid balance + expected income - payments due - cushion, over
//  the days left), with one refinement: the daily budget starts from the LOWEST point of the month, not from the
//  balance at the end. If the rent leaves on the 20th and the salary arrives on the 27th, the money of the 27th
//  cannot be spent on the 16th.
//

import Foundation

nonisolated struct MonthBudget: Equatable, Sendable {
    /// What can be spent today, never below zero.
    let spendTodayCents: Int64
    /// The balance at the end of the month once the known payments are in, minus the cushion. It CAN be negative:
    /// then the month does not add up and the Home says so instead of "tutto a posto".
    let leftThisMonthCents: Int64

    var isShort: Bool { leftThisMonthCents < 0 }

    /// - Parameters:
    ///   - input: the forecast input. Its variable spending is left out on purpose: that is exactly what the budget
    ///     is for ("what can I spend"), counting it would spend it twice.
    ///   - cushionCents: money to keep aside (set by the user, zero by default).
    static func make(
        from input: ForecastInput, now: Date, cushionCents: Int64 = 0, calendar: Calendar = .current
    ) -> MonthBudget {
        var known = input
        known.variableMonthlyCents = 0

        let today = calendar.startOfDay(for: now)
        // The last day of this month, from "the first of next month minus a day".
        let monthStart = calendar.dateInterval(of: .month, for: today)?.start ?? today
        let nextMonth = calendar.date(byAdding: .month, value: 1, to: monthStart) ?? today
        let endOfMonth = calendar.date(byAdding: .day, value: -1, to: nextMonth) ?? today

        // One month from today always reaches the end of this month.
        let forecast = Forecast.run(known, from: today, months: 1, calendar: calendar)
        let cushion = max(0, cushionCents)
        let end = forecast.balance(on: endOfMonth, calendar: calendar) ?? input.startBalanceCents
        let lowest = forecast.lowest(through: endOfMonth, calendar: calendar)?.balanceCents ?? end

        // Today included: on the last day there is one day left, not zero.
        let daysLeft = max(1, (calendar.dateComponents([.day], from: today, to: endOfMonth).day ?? 0) + 1)
        let perDay = max(0, lowest - cushion) / Int64(daysLeft)
        return MonthBudget(spendTodayCents: perDay, leftThisMonthCents: end - cushion)
    }
}
