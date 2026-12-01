//
//  PayCycle.swift
//  billy
//
//  The pay cycle: from one pay day to the next. "How much of THIS pay is left?" Not "how much is in the account":
//  money from older months does not enter the picture. Pure logic, no Core Data.
//
//    left = pay of the cycle - spent since the pay day - what is still due before the next pay day
//           - set aside for goals during the cycle - cushion
//    today = left / days up to the next pay day (today included)
//
//  Only the main income anchors the cycle. Other incomes don't add to the budget (a personalization for later).
//

import Foundation

/// A pay that was written down.
nonisolated struct PayRecord: Equatable, Sendable {
    let date: Date
    /// Positive, in cents.
    let cents: Int64
}

nonisolated struct PayCycleInput: Equatable, Sendable {
    /// The "usual" amount of the main income: counts until a real pay is written down in this cycle.
    var usualPayCents: Int64
    /// The next pay day, as the rule says (nil if the rule is finished).
    var nextPayDate: Date?
    var schedule: RecurrenceSchedule
    /// The pays written down for this income, in any order.
    var registeredPays: [PayRecord]
    /// Expenses that already happened (not planned ones), whatever their date: the cycle picks its own.
    var spending: [SpendingSample]
    /// What the forecast knows about what is still to come. Only its expenses count here.
    var upcoming: ForecastInput
    /// Money set aside for goals, whatever its date: the cycle only takes out what was set aside since the pay day
    /// (the earlier deposits were already counted in the cycles that went by).
    var setAside: [DepositSample] = []
}

nonisolated struct PayCycle: Equatable, Sendable {
    /// The pay day that opened the cycle.
    let start: Date
    /// The next pay day: the cycle is over when it arrives.
    let end: Date
    let payCents: Int64
    let spentCents: Int64
    /// Recurring payments and planned expenses between today and the next pay day (late ones included).
    let stillDueCents: Int64
    /// Put aside for goals since the pay day, net of what was taken back.
    let setAsideCents: Int64
    /// Days up to the next pay day, today included (at least 1).
    let daysLeft: Int
    /// What is left of the pay. It CAN be negative: then the cycle does not add up.
    let leftCents: Int64
    /// What can be spent today, never below zero.
    let spendTodayCents: Int64

    var isShort: Bool { leftCents < 0 }

    /// Nil when there is no cycle to speak of: the pay is not coming (finished rule) or it is due or late and nobody
    /// has written it down yet (the Home asks for it instead).
    /// - Parameter cushionCents: money to keep aside from the pay (zero by default).
    static func make(
        _ input: PayCycleInput, now: Date, cushionCents: Int64 = 0, calendar: Calendar = .current
    ) -> PayCycle? {
        let today = calendar.startOfDay(for: now)
        guard let nextPay = input.nextPayDate.map({ calendar.startOfDay(for: $0) }), nextPay > today else { return nil }

        // The pay that opened the cycle: the last one written down within the last period (with a week of slack for
        // a pay that came early). Without one, the pay day before this one is assumed, with the usual amount.
        let previous = previousPayDay(before: nextPay, schedule: input.schedule, calendar: calendar)
        let earliest = calendar.date(byAdding: .day, value: -7, to: previous) ?? previous
        let lastPay = input.registeredPays
            .filter { pay in
                let day = calendar.startOfDay(for: pay.date)
                return pay.cents > 0 && day >= earliest && day <= today && day < nextPay
            }
            .max { $0.date < $1.date }
        let start = lastPay.map { calendar.startOfDay(for: $0.date) } ?? previous
        let pay = lastPay?.cents ?? input.usualPayCents

        let spent = input.spending
            .filter { sample in
                let day = calendar.startOfDay(for: sample.date)
                return day >= start && day <= today
            }
            .reduce(Int64(0)) { $0 + $1.cents }

        // What is still due: the same forecast engine, with only the money going out and no balance of its own.
        var upcoming = input.upcoming
        upcoming.startBalanceCents = 0
        upcoming.variableMonthlyCents = 0
        upcoming.recurring = upcoming.recurring.filter { !$0.isIncome }
        upcoming.planned = upcoming.planned.filter { $0.cents < 0 }
        let forecast = Forecast.run(upcoming, from: today, months: 12, calendar: calendar)
        let lastDay = calendar.date(byAdding: .day, value: -1, to: nextPay) ?? nextPay
        let stillDue = max(0, -(forecast.balance(on: lastDay, calendar: calendar) ?? 0))

        let setAside = input.setAside
            .filter { sample in
                let day = calendar.startOfDay(for: sample.date)
                return day >= start && day <= today
            }
            .reduce(Int64(0)) { $0 + $1.cents }

        let left = pay - spent - stillDue - setAside - max(0, cushionCents)
        let daysLeft = max(1, calendar.dateComponents([.day], from: today, to: nextPay).day ?? 1)
        return PayCycle(
            start: start, end: nextPay, payCents: pay, spentCents: spent, stillDueCents: stillDue, setAsideCents: setAside,
            daysLeft: daysLeft, leftCents: left, spendTodayCents: max(0, left) / Int64(daysLeft)
        )
    }

    /// The pay day before `date` (itself a pay day), going back one period of the schedule.
    private static func previousPayDay(before date: Date, schedule: RecurrenceSchedule, calendar: Calendar) -> Date {
        let back: Date? = switch schedule.frequency {
        case .weekly: calendar.date(byAdding: .day, value: -7 * schedule.interval, to: date)
        case .monthly: calendar.date(byAdding: .month, value: -schedule.interval, to: date)
        case .yearly: calendar.date(byAdding: .month, value: -12 * schedule.interval, to: date)
        }
        return back ?? date
    }
}
