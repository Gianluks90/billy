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
    /// Only expenses get reminders: they are the ones that "fall due".
    let isExpense: Bool
}

/// A notification to schedule.
nonisolated struct PlannedReminder: Equatable, Sendable {
    let identifier: String
    let fireDate: Date
    let dueDate: Date
    let name: String
    let amount: Money
    /// How many days before the due date this reminder fires.
    let daysBefore: Int
}

/// Decides which local notifications should exist. Pure: given the rules and the clock it returns the list,
/// and the caller schedules it. Everything is planned again from scratch whenever something changes.
nonisolated enum ReminderPlanner {
    /// Every notification of Billy's reminders starts with this, so they can be told apart from others.
    static let identifierPrefix = "billy.reminder."

    /// - Parameters:
    ///   - leadDays: days before the due date (0 = the day itself).
    ///   - perRuleLimit: how many upcoming due dates of each rule are planned.
    ///   - horizonDays: due dates further away than this are left for later (they get planned when the app opens).
    ///   - globalLimit: the system keeps at most 64 pending notifications; stay safely under it.
    static func plan(
        _ inputs: [ReminderInput],
        leadDays: Int,
        now: Date,
        calendar: Calendar = .current,
        hour: Int = ReminderSettings.hour,
        perRuleLimit: Int = 3,
        horizonDays: Int = 120,
        globalLimit: Int = 50
    ) -> [PlannedReminder] {
        let horizon = calendar.date(byAdding: .day, value: horizonDays, to: now) ?? now
        var planned: [PlannedReminder] = []

        for input in inputs where input.isExpense {
            guard let firstDue = input.nextDue else { continue }
            var due = calendar.startOfDay(for: firstDue)
            var plannedForRule = 0
            var steps = 0

            // The cap on steps protects against a rule left overdue for years: we walk it forward to today.
            while plannedForRule < perRuleLimit, steps < 1_000 {
                steps += 1
                if let end = input.endDate, due > end { break }
                if due > horizon { break }

                if let fire = fireDate(for: due, leadDays: leadDays, hour: hour, calendar: calendar), fire > now {
                    planned.append(PlannedReminder(
                        identifier: identifier(key: input.key, due: due, calendar: calendar),
                        fireDate: fire,
                        dueDate: due,
                        name: input.name,
                        amount: input.amount,
                        daysBefore: leadDays
                    ))
                    plannedForRule += 1
                }
                due = input.schedule.next(after: due, calendar: calendar)
            }
        }

        return Array(planned.sorted { $0.fireDate < $1.fireDate }.prefix(globalLimit))
    }

    private static func fireDate(for due: Date, leadDays: Int, hour: Int, calendar: Calendar) -> Date? {
        guard let day = calendar.date(byAdding: .day, value: -leadDays, to: due) else { return nil }
        return calendar.date(bySettingHour: hour, minute: 0, second: 0, of: day)
    }

    private static func identifier(key: String, due: Date, calendar: Calendar) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: due)
        let day = String(format: "%04d%02d%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
        return "\(identifierPrefix)\(key).\(day)"
    }
}
