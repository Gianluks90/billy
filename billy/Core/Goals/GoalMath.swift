//
//  GoalMath.swift
//  billy
//
//  Savings goals: where one stands, and how much it takes per month to get there in time. Pure logic.
//
//  A goal is a counter with a finish line ("put aside 3.000 for the holiday", "save 5.000 this year"): it does not
//  have to be a purchase. The money is not moved anywhere: it stays where it is and is "set aside" on paper.
//  Every deposit has a DATE, because the pay cycle only takes out what was set aside during the cycle: the rest
//  was already counted in the cycles that went by.
//

import Foundation

/// Money set aside for a goal on a day. Negative when it is taken back.
nonisolated struct DepositSample: Equatable, Sendable {
    let date: Date
    let cents: Int64
}

nonisolated struct GoalStatus: Equatable, Sendable {
    let targetCents: Int64
    /// Saved so far, never below zero.
    let savedCents: Int64
    let deadline: Date?

    /// What is still missing, zero once the goal is reached.
    var remainingCents: Int64 { max(0, targetCents - savedCents) }

    var isReached: Bool { targetCents > 0 && savedCents >= targetCents }

    /// 0...1 for the progress bar. A ratio, not an amount of money.
    var fraction: Double {
        guard targetCents > 0 else { return 0 }
        return min(max(Double(savedCents) / Double(targetCents), 0), 1)
    }

    /// Whole percent of the target reached.
    var percent: Int { Int((fraction * 100).rounded()) }

    /// The deadline has passed and the goal is not reached.
    let isLate: Bool

    /// How much to put aside each month to arrive in time: what is missing over the months left (a started month
    /// counts as a whole one), rounded up. Nil without a deadline, once reached, or when the deadline has passed.
    let monthlyNeededCents: Int64?
}

nonisolated enum GoalMath {
    static func status(
        targetCents: Int64, savedCents: Int64, deadline: Date?, now: Date, calendar: Calendar = .current
    ) -> GoalStatus {
        let saved = max(0, savedCents)
        let remaining = max(0, targetCents - saved)
        let reached = targetCents > 0 && saved >= targetCents
        let today = calendar.startOfDay(for: now)

        var isLate = false
        var monthly: Int64?
        if let deadline, !reached {
            let day = calendar.startOfDay(for: deadline)
            if day < today {
                isLate = true
            } else {
                let months = Int64(monthsUntil(day, from: today, calendar: calendar))
                monthly = (remaining + months - 1) / months
            }
        }
        return GoalStatus(
            targetCents: targetCents, savedCents: saved, deadline: deadline, isLate: isLate, monthlyNeededCents: monthly
        )
    }

    /// The months from `today` to `deadline`, counting a started month as a whole one, and at least 1
    /// (the deadline is today: everything has to be put aside now).
    static func monthsUntil(_ deadline: Date, from today: Date, calendar: Calendar = .current) -> Int {
        let parts = calendar.dateComponents([.month, .day], from: today, to: deadline)
        let months = (parts.month ?? 0) + ((parts.day ?? 0) > 0 ? 1 : 0)
        return max(1, months)
    }
}
