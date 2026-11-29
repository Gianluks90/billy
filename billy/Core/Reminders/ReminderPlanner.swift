//
//  ReminderPlanner.swift
//  billy
//

import Foundation

/// What the planner needs to know about a recurring rule (plain values, no Core Data).
nonisolated struct ReminderInput: Equatable, Sendable {
    /// Stable identifier of the rule, used to build the notification identifiers.
    let key: String
    let name: String
    let amount: Money
    let nextDue: Date?
    let endDate: Date?
    let schedule: RecurrenceSchedule
    /// Expenses get a reminder some days BEFORE they fall due.
    let isExpense: Bool
    /// An income gets a pay-day notification (on the day, and the day after), unless it is booked by itself.
    let isIncome: Bool
    /// The rule writes its payments down by itself: nothing to ask the user.
    let autoBook: Bool
    /// The rule's full Core Data id as text: what a notification action uses to find the rule again.
    let ruleID: String

    init(
        key: String, name: String, amount: Money, nextDue: Date?, endDate: Date?, schedule: RecurrenceSchedule,
        isExpense: Bool, isIncome: Bool = false, autoBook: Bool = false, ruleID: String = ""
    ) {
        self.key = key
        self.name = name
        self.amount = amount
        self.nextDue = nextDue
        self.endDate = endDate
        self.schedule = schedule
        self.isExpense = isExpense
        self.isIncome = isIncome
        self.autoBook = autoBook
        self.ruleID = ruleID
    }
}

/// A notification to schedule.
nonisolated struct PlannedReminder: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        /// "Psst, Affitto arriva tra 3 giorni": some days before an expense.
        case expense
        /// "È giorno di paga": the day an income is due. It has actions to answer right there.
        case payDay
        /// The day after, if it is still not written down. The last one: after it, only the Home reminds.
        case payDayFollowUp
    }

    let identifier: String
    let fireDate: Date
    let dueDate: Date
    let name: String
    let amount: Money
    /// How many days before the due date this reminder fires (0 for the pay-day ones).
    let daysBefore: Int
    let kind: Kind
    /// The rule it is about (see `ReminderInput.ruleID`).
    let ruleID: String

    init(
        identifier: String, fireDate: Date, dueDate: Date, name: String, amount: Money, daysBefore: Int,
        kind: Kind = .expense, ruleID: String = ""
    ) {
        self.identifier = identifier
        self.fireDate = fireDate
        self.dueDate = dueDate
        self.name = name
        self.amount = amount
        self.daysBefore = daysBefore
        self.kind = kind
        self.ruleID = ruleID
    }
}

/// Decides which local notifications should exist. Pure: given the rules and the clock it returns the list,
/// and the caller schedules it. Everything is planned again from scratch whenever something changes.
nonisolated enum ReminderPlanner {
    /// Every notification of Billy's reminders starts with this, so they can be told apart from others.
    static let identifierPrefix = "billy.reminder."

    /// - Parameters:
    ///   - leadDays: days before the due date (0 = the day itself).
    ///   - minuteOfDay: the time of the notifications, in minutes after midnight (the user's choice).
    ///   - perRuleLimit: how many upcoming due dates of each rule are planned.
    ///   - horizonDays: due dates further away than this are left for later (they get planned when the app opens).
    ///   - globalLimit: the system keeps at most 64 pending notifications; stay safely under it.
    static func plan(
        _ inputs: [ReminderInput],
        leadDays: Int,
        now: Date,
        calendar: Calendar = .current,
        minuteOfDay: Int = ReminderSettings.defaultMinuteOfDay,
        perRuleLimit: Int = 3,
        horizonDays: Int = 120,
        globalLimit: Int = 50
    ) -> [PlannedReminder] {
        let horizon = calendar.date(byAdding: .day, value: horizonDays, to: now) ?? now
        var planned: [PlannedReminder] = []

        for input in inputs {
            // Expenses are warned about; incomes only when Billy will NOT write them down by itself.
            guard input.isExpense || (input.isIncome && !input.autoBook) else { continue }
            guard let firstDue = input.nextDue else { continue }
            var due = calendar.startOfDay(for: firstDue)
            var plannedForRule = 0
            var steps = 0

            // The cap on steps protects against a rule left overdue for years: we walk it forward to today.
            while plannedForRule < perRuleLimit, steps < 1_000 {
                steps += 1
                if let end = input.endDate, due > end { break }
                if due > horizon { break }

                let found = input.isExpense
                    ? expenseReminders(input, due: due, leadDays: leadDays, minuteOfDay: minuteOfDay, now: now, calendar: calendar)
                    : payDayReminders(input, due: due, minuteOfDay: minuteOfDay, now: now, calendar: calendar)
                if !found.isEmpty {
                    planned += found
                    plannedForRule += 1
                }
                due = input.schedule.next(after: due, calendar: calendar)
            }
        }

        return Array(planned.sorted { $0.fireDate < $1.fireDate }.prefix(globalLimit))
    }

    /// The reminder some days before an expense falls due (none if that moment has already passed).
    private static func expenseReminders(
        _ input: ReminderInput, due: Date, leadDays: Int, minuteOfDay: Int, now: Date, calendar: Calendar
    ) -> [PlannedReminder] {
        guard let fire = fireDate(for: due, leadDays: leadDays, minuteOfDay: minuteOfDay, calendar: calendar), fire > now else { return [] }
        return [PlannedReminder(
            identifier: identifier(key: input.key, due: due, calendar: calendar),
            fireDate: fire, dueDate: due, name: input.name, amount: input.amount, daysBefore: leadDays,
            kind: .expense, ruleID: input.ruleID
        )]
    }

    /// Pay day: a notification on the day itself, and one the day after (at most two for each pay, so Billy
    /// never nags). The lead-days preference is for expenses and doesn't apply. When the user answers, the rule
    /// moves on and the planning starts again, so the day-after one disappears by itself.
    private static func payDayReminders(
        _ input: ReminderInput, due: Date, minuteOfDay: Int, now: Date, calendar: Calendar
    ) -> [PlannedReminder] {
        let base = identifier(key: input.key, due: due, calendar: calendar)
        var reminders: [PlannedReminder] = []
        for (kind, lead, suffix) in [(PlannedReminder.Kind.payDay, 0, "payday"), (.payDayFollowUp, -1, "followup")] {
            guard let fire = fireDate(for: due, leadDays: lead, minuteOfDay: minuteOfDay, calendar: calendar), fire > now else { continue }
            reminders.append(PlannedReminder(
                identifier: "\(base).\(suffix)",
                fireDate: fire, dueDate: due, name: input.name, amount: input.amount, daysBefore: 0,
                kind: kind, ruleID: input.ruleID
            ))
        }
        return reminders
    }

    private static func fireDate(for due: Date, leadDays: Int, minuteOfDay: Int, calendar: Calendar) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: -leadDays, to: due) else { return nil }
        return calendar.date(bySettingHour: minuteOfDay / 60, minute: minuteOfDay % 60, second: 0, of: day)
    }

    private static func identifier(key: String, due: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: due)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return "\(identifierPrefix)\(key).\(day)"
    }
}
