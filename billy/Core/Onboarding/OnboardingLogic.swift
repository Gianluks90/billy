//
//  OnboardingLogic.swift
//  billy
//
//  The logic behind Billy's welcome conversation: where the user is, and how the main income becomes a
//  recurring payment. No screens in here, so it can be tested on its own.
//

import CoreData
import Foundation

/// The steps of the welcome conversation, in order.
/// The current step is DERIVED from what already exists (never stored), so quitting halfway loses nothing:
/// the next launch picks up exactly where the data says.
nonisolated enum OnboardingStep: Hashable, Sendable {
    case name
    case account
    case income
    case done

    static let count = 4

    /// 1...4, for the progress dots.
    var number: Int {
        switch self {
        case .name: 1
        case .account: 2
        case .income: 3
        case .done: 4
        }
    }

    /// `incomeSkipped`: the user said they have no fixed income, so it is not asked again.
    static func current(hasHousehold: Bool, hasAccount: Bool, hasIncome: Bool, incomeSkipped: Bool) -> OnboardingStep {
        guard hasHousehold else { return .name }
        guard hasAccount else { return .account }
        guard hasIncome || incomeSkipped else { return .income }
        return .done
    }
}

/// Personal flags of the welcome (`UserDefaults`, never the shared data).
nonisolated enum OnboardingProgress {
    /// The welcome is running: the Home keeps showing it until the user taps "Cominciamo". Someone who already
    /// has accounts and never started it (the flag is off) is never shown the welcome.
    static let inProgressKey = "onboarding.inProgress"
    /// The user answered "no fixed income": the income question is not asked again.
    static let incomeSkippedKey = "onboarding.incomeSkipped"
}

/// How the main income becomes a recurring payment (an income that repeats every month).
enum IncomeSetup {
    /// A pay day most people recognise (the 27th); the user changes it right away.
    nonisolated static let defaultPayDay = 27

    /// The pay day in the current month, at the start of the day. A day the month doesn't have (the 31st in
    /// February) falls on the last day of the month.
    nonisolated static func payDate(day: Int, now: Date, calendar: Calendar = .current) -> Date {
        let today = calendar.startOfDay(for: now)
        var parts = calendar.dateComponents([.year, .month], from: today)
        let daysInMonth = calendar.range(of: .day, in: .month, for: today)?.count ?? 28
        parts.day = min(max(1, day), daysInMonth)
        return calendar.date(from: parts) ?? today
    }

    /// True when this month's pay day is today or already gone: only then does it make sense to ask whether
    /// the money has arrived.
    nonisolated static func payDayHasCome(day: Int, now: Date, calendar: Calendar = .current) -> Bool {
        payDate(day: day, now: now, calendar: calendar) <= calendar.startOfDay(for: now)
    }

    /// Creates the income as a monthly recurring payment. Does not save the context.
    ///
    /// Two choices that are about money coming IN: it is never booked by itself (Billy must not write a payment
    /// that hasn't arrived: the user confirms the amount on pay day), and creating the rule does not write
    /// anything either, so a pay day that has already gone shows up as "Da registrare".
    ///
    /// The one exception is `alreadyArrivedThisMonth` (and the pay day has come): the money is already in the
    /// balance the user typed. Then it IS written down, as this month's income, so "Questo mese", the charts
    /// and the history show it, and the account's starting balance moves back by the same amount, so the
    /// balance stays exactly what the user typed (nothing is counted twice). The rule then waits for next
    /// month's pay day. The amount written is the one typed ("almeno"): if it was different, the user edits
    /// that movement like any other.
    @discardableResult
    static func makeRule(
        name: String,
        amountText: String,
        payDay: Int,
        alreadyArrivedThisMonth: Bool,
        account: Account,
        in household: Household,
        context: NSManagedObjectContext,
        locale: Locale = .current,
        now: Date = .now,
        calendar: Calendar = .current
    ) throws -> RecurringRule {
        var draft = MovementDraft(household: household, now: now, calendar: calendar)
        draft.kind = .income
        draft.note = name
        draft.amountText = amountText
        draft.account = account
        draft.repeatFrequency = .monthly
        // The rule starts on this month's pay day, even if it has gone: if the money is already in we write that
        // payment down below, and if it is not, it waits to be booked.
        let thisMonth = payDate(day: payDay, now: now, calendar: calendar)
        let alreadyReceived = alreadyArrivedThisMonth && thisMonth <= calendar.startOfDay(for: now)
        draft.date = thisMonth
        draft.autoBook = false

        // Validate before creating anything: no half-made rule if the amount is not good.
        _ = try draft.validated(locale: locale, calendar: calendar)

        let rule = RecurringRule(context: context)
        try draft.commit(.rule(rule), in: household, context: context, locale: locale, now: now, calendar: calendar)
        // The draft derives the day of the month from the first date, which is shorter in a short month:
        // keep the pay day the user really said (the schedule clamps it again when it has to).
        rule.dayOfMonth = Int16(clamping: min(max(1, payDay), 31))

        if alreadyReceived {
            // Written down now, dated on the pay day, and the rule moves on to next month.
            let movement = try RecurrenceBooking.book(rule, in: context, author: household.currentPerson, calendar: calendar)
            // The typed balance already had this money in it: take it out of the starting balance, so the balance
            // (starting balance + movements) stays what the user typed.
            account.initialBalanceCents -= movement.amountCents
        }
        return rule
    }
}
