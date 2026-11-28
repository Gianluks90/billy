//
//  RecurrenceSchedule.swift
//  billy
//

import Foundation

/// When a recurring payment falls due: every `interval` weeks, months or years.
/// Pure date math, no Core Data, so it can be tested on its own.
nonisolated struct RecurrenceSchedule: Equatable, Sendable {
    var frequency: RecurrenceFrequency
    var interval: Int
    /// The day of the month the payment always falls on (1...31), for monthly and yearly schedules.
    /// Kept apart from the current due date so short months don't drag it down: a payment on the 31st
    /// falls on Feb 28, then goes back to Mar 31 (and not to Mar 28).
    var dayOfMonth: Int

    init(frequency: RecurrenceFrequency, interval: Int, dayOfMonth: Int) {
        self.frequency = frequency
        self.interval = max(1, interval)
        self.dayOfMonth = min(max(1, dayOfMonth), 31)
    }

    /// The due date after `date` (which is itself a due date). Always at the start of the day.
    func next(after date: Date, calendar: Calendar = .current) -> Date {
        let day = calendar.startOfDay(for: date)
        switch frequency {
        case .weekly:
            return calendar.date(byAdding: .day, value: 7 * interval, to: day) ?? day
        case .monthly:
            return shifted(day, byMonths: interval, calendar: calendar)
        case .yearly:
            return shifted(day, byMonths: 12 * interval, calendar: calendar)
        }
    }

    /// The due dates from `start` (included) up to `end` (included), at most `limit` of them.
    func occurrences(from start: Date, through end: Date, limit: Int, calendar: Calendar = .current) -> [Date] {
        var dates: [Date] = []
        var current = calendar.startOfDay(for: start)
        while current <= end, dates.count < limit {
            dates.append(current)
            current = next(after: current, calendar: calendar)
        }
        return dates
    }

    /// The most payments one rule ever counts: far more than anyone needs (50 years of monthly payments),
    /// and a limit so a typo can never make the app loop for long.
    static let maxPayments = 600

    /// How many payments fall from `start` to `end`, both included. Zero if `end` comes before `start`.
    func paymentCount(from start: Date, through end: Date, calendar: Calendar = .current) -> Int {
        occurrences(from: start, through: calendar.startOfDay(for: end), limit: Self.maxPayments, calendar: calendar).count
    }

    /// The date of the `number`th payment, `start` being the first one (so 1 is `start` itself).
    func dateOfPayment(_ number: Int, from start: Date, calendar: Calendar = .current) -> Date {
        var current = calendar.startOfDay(for: start)
        for _ in 1..<max(1, min(number, Self.maxPayments)) {
            current = next(after: current, calendar: calendar)
        }
        return current
    }

    /// Moves to the same schedule day `months` later, clamped to the length of that month.
    private func shifted(_ day: Date, byMonths months: Int, calendar: Calendar) -> Date {
        guard
            let firstOfMonth = calendar.date(from: calendar.dateComponents([.year, .month], from: day)),
            let target = calendar.date(byAdding: .month, value: months, to: firstOfMonth),
            let daysInMonth = calendar.range(of: .day, in: .month, for: target)?.count
        else {
            return calendar.date(byAdding: .month, value: months, to: day) ?? day
        }
        var components = calendar.dateComponents([.year, .month], from: target)
        components.day = min(dayOfMonth, daysInMonth)
        return calendar.date(from: components) ?? target
    }
}
