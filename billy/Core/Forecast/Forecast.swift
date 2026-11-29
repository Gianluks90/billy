//
//  Forecast.swift
//  billy
//
//  The forecast: the balance day by day for the next months. Pure logic (plain values, no Core Data, no clock
//  of its own), so it is deterministic and testable: the same input always gives the same line.
//
//  The rules of the game (they are product choices, and the tests hold them):
//  - It starts from the LIQUID balance of today (savings are out) and follows it day by day.
//  - Recurring payments weigh on their due dates, planned (future) movements on their day.
//  - What is not a recurring payment (groceries, restaurants...) weighs as the monthly average of the last three
//    completed months, spread over the days.
//  - Prudent with what is late and not written down: an EXPENSE counts today (it will be paid), an INCOME doesn't
//    count until the user writes it down (Billy never counts money that hasn't arrived).
//

import Foundation

/// A recurring payment, as the forecast sees it.
nonisolated struct ForecastRecurring: Equatable, Sendable {
    let name: String
    /// Positive, in cents. For an income it is the amount EXPECTED (see `ForecastEstimates.expectedIncome`).
    let cents: Int64
    let isIncome: Bool
    let nextDue: Date?
    let endDate: Date?
    let schedule: RecurrenceSchedule
}

/// A one-off movement that has not happened yet.
nonisolated struct ForecastPlanned: Equatable, Sendable {
    let date: Date
    /// With sign: negative is money going out.
    let cents: Int64
}

nonisolated struct ForecastInput: Equatable, Sendable {
    /// The liquid balance of today, which ALREADY has everything that happened up to today: a movement of today
    /// must not come in again as `planned`.
    var startBalanceCents: Int64
    var recurring: [ForecastRecurring]
    /// From the start day on (a movement of that same day is counted: it is how a purchase "today" is simulated).
    var planned: [ForecastPlanned]
    /// What is spent in an average month on everything that is not a recurring payment (zero if unknown).
    var variableMonthlyCents: Int64

    init(
        startBalanceCents: Int64,
        recurring: [ForecastRecurring] = [],
        planned: [ForecastPlanned] = [],
        variableMonthlyCents: Int64 = 0
    ) {
        self.startBalanceCents = startBalanceCents
        self.recurring = recurring
        self.planned = planned
        self.variableMonthlyCents = variableMonthlyCents
    }

    /// The same forecast with one more expense: the "Posso permettermelo?" question.
    func adding(spendingCents: Int64, on date: Date) -> ForecastInput {
        var copy = self
        copy.planned.append(ForecastPlanned(date: date, cents: -abs(spendingCents)))
        return copy
    }
}

nonisolated struct ForecastDay: Equatable, Sendable {
    let date: Date
    /// At the end of the day, with everything of that day counted.
    let balanceCents: Int64
}

nonisolated struct ForecastResult: Equatable, Sendable {
    /// `days[0]` is the start day; the last one is the end of the horizon.
    let days: [ForecastDay]

    /// The balance on a day, or nil if the day is outside the forecast.
    func balance(on date: Date, calendar: Calendar = .current) -> Int64? {
        days.first { calendar.isDate($0.date, inSameDayAs: date) }?.balanceCents
    }

    /// The lowest balance, from the start up to `date` included (all of the forecast if nil). The EARLIEST day
    /// wins a tie. This is what "Posso permettermelo?" looks at: not where it ends, but how low it goes.
    func lowest(through date: Date? = nil, calendar: Calendar = .current) -> ForecastDay? {
        let candidates: [ForecastDay]
        if let date {
            let limit = calendar.startOfDay(for: date)
            candidates = days.filter { calendar.startOfDay(for: $0.date) <= limit }
        } else {
            candidates = days
        }
        return candidates.min { $0.balanceCents < $1.balanceCents }
    }
}

nonisolated enum Forecast {
    /// Late payments of one rule that count today. A rule forgotten for years must not count thousands.
    static let maxLatePaymentsPerRule = 3

    /// - Parameters:
    ///   - start: today (only the day counts).
    ///   - months: how far to look (at least 1).
    static func run(
        _ input: ForecastInput, from start: Date, months: Int, calendar: Calendar = .current
    ) -> ForecastResult {
        let startDay = calendar.startOfDay(for: start)
        let endDay = calendar.date(byAdding: .month, value: max(1, months), to: startDay) ?? startDay
        let dayCount = max(0, calendar.dateComponents([.day], from: startDay, to: endDay).day ?? 0)

        // What happens on each day, in cents with sign. Index 0 is today.
        var change = [Int64](repeating: 0, count: dayCount + 1)

        func index(of date: Date) -> Int? {
            let offset = calendar.dateComponents([.day], from: startDay, to: calendar.startOfDay(for: date)).day
            guard let offset, (0...dayCount).contains(offset) else { return nil }
            return offset
        }

        // Recurring payments.
        for rule in input.recurring where rule.cents > 0 {
            guard let firstDue = rule.nextDue else { continue }
            var due = calendar.startOfDay(for: firstDue)
            var latePayments = 0
            var steps = 0

            while steps < 2_000 {
                steps += 1
                if let end = rule.endDate, due > end { break }
                if due > endDay { break }

                if due <= startDay {
                    // Due today or late. An expense will be paid: it counts today. An income waits until the user
                    // writes it down.
                    if !rule.isIncome, latePayments < maxLatePaymentsPerRule {
                        change[0] -= rule.cents
                        latePayments += 1
                    }
                } else if let day = index(of: due) {
                    change[day] += rule.isIncome ? rule.cents : -rule.cents
                }
                due = rule.schedule.next(after: due, calendar: calendar)
            }
        }

        // Planned movements, from today on.
        for movement in input.planned {
            if let day = index(of: movement.date) { change[day] += movement.cents }
        }

        // Everything else: the monthly average spread over the days. With whole cents: the total up to day `i` is
        // computed in one go and each day takes the difference, so nothing is lost to rounding (a year adds up
        // to exactly twelve months).
        let monthly = max(0, input.variableMonthlyCents)
        if monthly > 0, dayCount > 0 {
            func spentUp(to day: Int) -> Int64 { Int64(day) * monthly * 12 / 365 }
            for day in 1...dayCount { change[day] -= spentUp(to: day) - spentUp(to: day - 1) }
        }

        var balance = input.startBalanceCents
        var days: [ForecastDay] = []
        days.reserveCapacity(dayCount + 1)
        for offset in 0...dayCount {
            balance += change[offset]
            let date = calendar.date(byAdding: .day, value: offset, to: startDay) ?? startDay
            days.append(ForecastDay(date: date, balanceCents: balance))
        }
        return ForecastResult(days: days)
    }
}
