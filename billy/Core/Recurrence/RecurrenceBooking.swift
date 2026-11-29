//
//  RecurrenceBooking.swift
//  billy
//

import CoreData
import Foundation

extension RecurringRule {
    /// The schedule this rule follows.
    var schedule: RecurrenceSchedule {
        RecurrenceSchedule(frequency: frequency, interval: Int(interval), dayOfMonth: Int(dayOfMonth))
    }

    /// A rule with no next due date has run to its end date.
    var isFinished: Bool { nextDueDate == nil }

    /// Due today or already late: waiting for the user to write it down or skip it.
    func isDue(on day: Date = .now, calendar: Calendar = .current) -> Bool {
        guard let due = nextDueDate else { return false }
        return calendar.startOfDay(for: due) <= calendar.startOfDay(for: day)
    }

    /// The amount in the currency of the rule's account.
    var amount: Money {
        Money(cents: amountCents, currencyCode: account?.currencyCode ?? Money.defaultCurrencyCode)
    }
}

/// What the user can do when a recurring payment falls due.
/// Billy never books by itself: balances are typed by hand, so a payment that did not really happen
/// would throw everything off. The user confirms ("Registra") or skips ("Salta").
enum RecurrenceBooking {
    enum BookingError: Error, Equatable {
        /// The rule has no next due date left.
        case finished
        case missingAccount
        case missingHousehold
    }

    /// Writes the due payment down as a real movement (dated on the due date, linked to the rule, with the rule's
    /// subcategory) and moves the rule to its next due date. Does not save the context.
    /// - Parameters:
    ///   - author: who paid; by default the current person of the household.
    ///   - amountCents: what really moved, when it is not the rule's amount (a pay that changes every month).
    ///     The rule keeps its own amount: it stays the "usually" figure.
    @discardableResult
    static func book(
        _ rule: RecurringRule,
        in context: NSManagedObjectContext,
        author: Person? = nil,
        amountCents: Int64? = nil,
        calendar: Calendar = .current
    ) throws -> Movement {
        guard let due = rule.nextDueDate else { throw BookingError.finished }
        guard let account = rule.account else { throw BookingError.missingAccount }
        guard let household = rule.household else { throw BookingError.missingHousehold }

        let movement = Movement(context: context)
        movement.kind = rule.kind
        movement.amountCents = amountCents ?? rule.amountCents
        movement.category = rule.category
        movement.date = due
        movement.note = rule.name ?? ""
        movement.account = account
        movement.subcategory = rule.subcategory
        movement.author = author ?? household.currentPerson
        movement.recurringRule = rule
        movement.household = household

        advance(rule, calendar: calendar)
        return movement
    }

    /// Moves the rule to its next due date without writing anything down. Does not save the context.
    static func skip(_ rule: RecurringRule, calendar: Calendar = .current) throws {
        guard rule.nextDueDate != nil else { throw BookingError.finished }
        advance(rule, calendar: calendar)
    }

    /// Writes down, by itself, every payment of the AUTOMATIC rules that has fallen due, including the ones missed
    /// while the app was closed (each one dated on its own due date, so the history is right). Manual rules are
    /// never touched. Does not save the context. Returns the movements it created.
    ///
    /// It is safe to run as often as you like, and on two devices: a payment that already has a movement on its
    /// due date is not written twice, the rule just moves on.
    @discardableResult
    static func bookDueAutomatically(
        in context: NSManagedObjectContext,
        now: Date = .now,
        calendar: Calendar = .current,
        limitPerRule: Int = 120
    ) throws -> [Movement] {
        let request = RecurringRule.fetchRequest()
        request.predicate = NSPredicate(format: "autoBook == YES AND nextDueDate != nil")
        var created: [Movement] = []

        for rule in try context.fetch(request) {
            var steps = 0
            while rule.isDue(on: now, calendar: calendar), steps < limitPerRule, let due = rule.nextDueDate {
                steps += 1
                do {
                    if hasMovement(for: rule, on: due, calendar: calendar) {
                        try skip(rule, calendar: calendar)
                    } else {
                        created.append(try book(rule, in: context, calendar: calendar))
                    }
                } catch {
                    break // This rule can't be booked (for example it lost its account): leave it for the user.
                }
            }
        }
        return created
    }

    /// True if the rule already has a movement on this due date.
    static func hasMovement(for rule: RecurringRule, on due: Date, calendar: Calendar = .current) -> Bool {
        let day = calendar.startOfDay(for: due)
        return ((rule.movements as? Set<Movement>) ?? []).contains { movement in
            movement.date.map { calendar.startOfDay(for: $0) == day } ?? false
        }
    }

    /// Next due date, or none if it would fall after the end date.
    private static func advance(_ rule: RecurringRule, calendar: Calendar) {
        guard let due = rule.nextDueDate else { return }
        let next = rule.schedule.next(after: due, calendar: calendar)
        if let end = rule.endDate, next > end {
            rule.nextDueDate = nil
        } else {
            rule.nextDueDate = next
        }
    }
}
