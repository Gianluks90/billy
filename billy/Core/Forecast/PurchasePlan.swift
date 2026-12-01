//
//  PurchasePlan.swift
//  billy
//
//  "Pianificati": how a purchase that will really happen fits in the user's months. Pure logic on top of the
//  forecast engine.
//
//  Paid at once, it is the same question as ever (`Afford`): how low does the balance go?
//  Paid in installments the better question is the MONTHLY MARGIN: how much is left each month (income minus
//  recurring payments minus the usual spending), before and after the installment, for as long as it lasts. The
//  balance mixes old money with new, so on its own it says little about a payment that comes back every month.
//  The two are put together:
//    - no:    the balance goes below the cushion while the plan lasts (a big down payment can do it by itself)
//    - go:    every month still has room after the installment (at least a fifth of it)
//    - tight: the balance holds, but some month is left with little or less than nothing: savings are being used
//  There is no interest anywhere: the installment is whatever the lender says, and this is just to get an idea.
//

import Foundation

nonisolated struct PurchasePlan: Equatable, Sendable {
    enum Payment: Equatable, Sendable {
        case once
        case installments(count: Int, amountCents: Int64)
    }

    /// The price, for a purchase paid at once (for installments the total is down payment + installments).
    var priceCents: Int64
    var payment: Payment
    /// Paid on the first day, with installments only.
    var downPaymentCents: Int64
    /// The day of the purchase, or of the first installment.
    var startDate: Date
}

nonisolated struct InstallmentsAnswer: Equatable, Sendable {
    let verdict: AffordVerdict
    let count: Int
    let installmentCents: Int64
    let downPaymentCents: Int64
    /// Down payment plus every installment.
    let totalCents: Int64
    let firstDate: Date
    let lastDate: Date
    /// What is left each month on average over the months of the plan, WITHOUT the installment...
    let marginBeforeCents: Int64
    /// ...and WITH it.
    let marginAfterCents: Int64
    /// The least that is left in any month of the plan, with the installment. Negative: that month goes in the red.
    let worstMonthAfterCents: Int64
    /// The lowest balance from today to the last installment, down payment included.
    let lowest: ForecastDay
    let cushionCents: Int64

    /// The months were already in the red before the installment: it is not the plan's fault.
    var wasAlreadyShort: Bool { marginBeforeCents < 0 }
}

nonisolated enum PlanAnswer: Equatable, Sendable {
    case once(AffordAnswer)
    case installments(InstallmentsAnswer)

    var verdict: AffordVerdict {
        switch self {
        case .once(let answer): answer.verdict
        case .installments(let answer): answer.verdict
        }
    }
}

nonisolated enum PurchasePlanner {
    static let minInstallments = 2
    static let maxInstallments = 120

    /// - Parameter base: the forecast of the household WITHOUT the plan (`ForecastSnapshot.input`).
    /// - Returns: nil if the plan is not a real one (no price, or fewer than two / more than 120 installments).
    static func evaluate(
        _ plan: PurchasePlan, base: ForecastInput, cushionCents: Int64, now: Date, calendar: Calendar = .current
    ) -> PlanAnswer? {
        switch plan.payment {
        case .once:
            return Afford.evaluate(
                base, priceCents: plan.priceCents, on: plan.startDate, cushionCents: cushionCents, now: now, calendar: calendar
            ).map(PlanAnswer.once)
        case .installments(let count, let amountCents):
            guard (minInstallments...maxInstallments).contains(count), amountCents > 0 else { return nil }
            return .installments(evaluateInstallments(
                plan, count: count, amountCents: amountCents, base: base, cushionCents: cushionCents, now: now, calendar: calendar
            ))
        }
    }

    private static func evaluateInstallments(
        _ plan: PurchasePlan, count: Int, amountCents: Int64, base: ForecastInput, cushionCents: Int64,
        now: Date, calendar: Calendar
    ) -> InstallmentsAnswer {
        let today = calendar.startOfDay(for: now)
        let first = max(calendar.startOfDay(for: plan.startDate), today)
        let down = max(0, plan.downPaymentCents)

        // The installment is a monthly payment that ends after `count` of them, like any recurring payment.
        let schedule = RecurrenceSchedule(frequency: .monthly, interval: 1, dayOfMonth: calendar.component(.day, from: first))
        let last = schedule.dateOfPayment(count, from: first, calendar: calendar)
        let installment = ForecastRecurring(
            name: "", cents: amountCents, isIncome: false, nextDue: first, endDate: last, schedule: schedule
        )

        var withRate = base
        withRate.recurring.append(installment)
        // The down payment is a one-off: it counts for the balance, not for the monthly margin.
        let withEverything = down > 0 ? withRate.adding(spendingCents: down, on: first) : withRate

        // Monthly windows counted from today (each holds one salary, one rent...), from the one with the first
        // installment on, `count` of them: one installment each. The forecast runs one window past the last.
        let firstWindow = max(0, calendar.dateComponents([.month], from: today, to: first).month ?? 0)
        let months = firstWindow + count + 1

        let before = Forecast.run(base, from: today, months: months, calendar: calendar)
        let after = Forecast.run(withRate, from: today, months: months, calendar: calendar)
        let everything = Forecast.run(withEverything, from: today, months: months, calendar: calendar)

        func monthlyMargins(_ result: ForecastResult) -> [Int64] {
            (firstWindow..<(firstWindow + count)).map { window in
                let start = calendar.date(byAdding: .month, value: window, to: today) ?? today
                let end = calendar.date(byAdding: .month, value: window + 1, to: today) ?? today
                let dayBeforeStart = calendar.date(byAdding: .day, value: -1, to: start) ?? start
                let lastDay = calendar.date(byAdding: .day, value: -1, to: end) ?? end
                let opening = window == 0 ? base.startBalanceCents : (result.balance(on: dayBeforeStart, calendar: calendar) ?? 0)
                let closing = result.balance(on: lastDay, calendar: calendar) ?? opening
                return closing - opening
            }
        }
        let marginsBefore = monthlyMargins(before)
        let marginsAfter = monthlyMargins(after)
        func average(_ values: [Int64]) -> Int64 { values.reduce(0, +) / Int64(max(1, values.count)) }

        let worstAfter = marginsAfter.min() ?? 0
        let fallback = ForecastDay(date: today, balanceCents: base.startBalanceCents)
        let lowest = everything.lowest(through: last, calendar: calendar) ?? fallback

        let cushion = max(0, cushionCents)
        let comfort = amountCents * Afford.comfortPercent / 100
        let verdict: AffordVerdict = if lowest.balanceCents < cushion {
            .no
        } else if worstAfter >= comfort {
            .go
        } else {
            .tight
        }

        return InstallmentsAnswer(
            verdict: verdict, count: count, installmentCents: amountCents, downPaymentCents: down,
            totalCents: down + Int64(count) * amountCents, firstDate: first, lastDate: last,
            marginBeforeCents: average(marginsBefore), marginAfterCents: average(marginsAfter),
            worstMonthAfterCents: worstAfter, lowest: lowest, cushionCents: cushion
        )
    }
}
