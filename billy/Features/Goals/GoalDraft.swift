//
//  GoalDraft.swift
//  billy
//

import CoreData
import Foundation

/// A goal being written or edited. Like the other drafts it is a plain value: it validates, and only `commit`
/// touches Core Data, so cancelling leaves nothing behind.
struct GoalDraft: Equatable {
    var name: String
    var targetText: String
    var hasDeadline: Bool
    var deadline: Date

    enum Problem: LocalizedError, Equatable {
        case missingName
        case invalidTarget

        var errorDescription: String? {
            switch self {
            case .missingName: String(localized: "Dai un nome all'obiettivo.")
            case .invalidTarget: String(localized: "Scrivi quanto vuoi mettere da parte, per esempio 3.000.")
            }
        }
    }

    /// A new goal: no name, no deadline (offered three months ahead if the person turns it on).
    init(now: Date = .now, calendar: Calendar = .current) {
        name = ""
        targetText = ""
        hasDeadline = false
        deadline = Self.suggestedDeadline(now: now, calendar: calendar)
    }

    init(goal: Goal, locale: Locale, now: Date = .now, calendar: Calendar = .current) {
        name = goal.name ?? ""
        targetText = Money(cents: goal.targetCents).inputText(locale: locale)
        hasDeadline = goal.deadline != nil
        deadline = goal.deadline ?? Self.suggestedDeadline(now: now, calendar: calendar)
    }

    private static func suggestedDeadline(now: Date, calendar: Calendar) -> Date {
        calendar.date(byAdding: .month, value: 3, to: calendar.startOfDay(for: now)) ?? now
    }

    var trimmedName: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }

    /// The first thing that is wrong, if any.
    func problem(locale: Locale) -> Problem? {
        if trimmedName.isEmpty { return .missingName }
        guard let target = Money(input: targetText, locale: locale), target.cents > 0 else { return .invalidTarget }
        return nil
    }

    /// Writes the draft on a new goal, or on `goal` if it is being edited. Does not save the context.
    @discardableResult
    func commit(
        editing goal: Goal? = nil, in household: Household, context: NSManagedObjectContext, locale: Locale,
        calendar: Calendar = .current
    ) throws -> Goal {
        if let problem = problem(locale: locale) { throw problem }
        guard let target = Money(input: targetText, locale: locale) else { throw Problem.invalidTarget }

        let goal = goal ?? Goal(context: context)
        goal.name = trimmedName
        goal.targetCents = target.cents
        goal.deadline = hasDeadline ? calendar.startOfDay(for: deadline) : nil
        goal.household = household
        return goal
    }
}

/// Money put aside for a goal (or taken back), as typed in the detail screen.
struct DepositDraft: Equatable {
    var amountText = ""
    var isWithdrawal = false
    var date: Date

    enum Problem: LocalizedError, Equatable {
        case invalidAmount
        case moreThanSaved

        var errorDescription: String? {
            switch self {
            case .invalidAmount: String(localized: "Scrivi un importo, per esempio 50.")
            case .moreThanSaved: String(localized: "Non puoi togliere più di quanto hai messo da parte.")
            }
        }
    }

    init(now: Date = .now, calendar: Calendar = .current) {
        date = calendar.startOfDay(for: now)
    }

    /// Adds a deposit to `goal`. Does not save the context. A withdrawal can't take out more than is set aside.
    @discardableResult
    func commit(
        to goal: Goal, context: NSManagedObjectContext, locale: Locale, calendar: Calendar = .current
    ) throws -> GoalDeposit {
        guard let amount = Money(input: amountText, locale: locale), amount.cents > 0 else { throw Problem.invalidAmount }
        if isWithdrawal, amount.cents > goal.totalSavedCents { throw Problem.moreThanSaved }

        let deposit = GoalDeposit(context: context)
        deposit.amountCents = isWithdrawal ? -amount.cents : amount.cents
        deposit.date = calendar.startOfDay(for: date)
        deposit.goal = goal
        return deposit
    }
}
