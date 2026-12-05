//
//  ReminderCoordinator.swift
//  billy
//

import CoreData
import Foundation

/// Keeps recurring payments up to date, in two steps each time:
/// 1. writes down the payments of the automatic rules that have fallen due (so the balance is right as soon as the
///    app opens);
/// 2. plans the local reminders again.
/// It runs at launch, whenever the data or the preferences change (waiting a second first, so a burst of saves
/// counts as one; this also covers changes arriving from iCloud), and when the app comes back to the foreground.
@MainActor
final class ReminderCoordinator {
    private let context: NSManagedObjectContext
    private let scheduler: ReminderScheduler
    private let defaults: UserDefaults
    private let calendar: Calendar
    private let locale: Locale

    private var debounce: Task<Void, Never>?
    private var observers: [Task<Void, Never>] = []

    /// `center` and `locale` default to the real notification center and Italian (resolved here, inside the
    /// initializer, because default argument values are evaluated outside the main actor).
    init(
        context: NSManagedObjectContext,
        center: (any NotificationScheduling)? = nil,
        defaults: UserDefaults = .standard,
        calendar: Calendar = .current,
        locale: Locale? = nil
    ) {
        self.context = context
        self.scheduler = ReminderScheduler(center: center ?? SystemNotificationCenter())
        self.defaults = defaults
        self.calendar = calendar
        self.locale = locale ?? AppLocale.italian
    }

    /// Starts listening for changes and plans the reminders once. Safe to call more than once.
    func start() {
        guard observers.isEmpty else { return }
        observers = [
            // Any change to the data (typed by the user or arrived from iCloud).
            Task { [weak self, context] in
                for await _ in NotificationCenter.default.notifications(named: .NSManagedObjectContextObjectsDidChange, object: context) {
                    self?.scheduleSoon()
                }
            },
            // Preferences or rules edited from the interface.
            Task { [weak self] in
                for await _ in NotificationCenter.default.notifications(named: .remindersNeedUpdate) {
                    self?.scheduleSoon()
                }
            }
        ]
        // The first time, right away: the Home should show the right balance as soon as it appears.
        scheduleSoon(after: .zero)
    }

    /// Plans the reminders again in a moment; calling it again before that restarts the wait.
    func scheduleSoon(after delay: Duration = .seconds(1)) {
        debounce?.cancel()
        debounce = Task { [weak self] in
            try? await Task.sleep(for: delay)
            guard !Task.isCancelled else { return }
            await self?.replanNow()
        }
    }

    func replanNow() async {
        bookDuePayments()

        let plan: [PlannedReminder]
        if ReminderSettings.isEnabled(defaults) {
            let rules = (try? context.fetch(RecurringRule.fetchRequest())) ?? []
            plan = ReminderPlanner.plan(
                rules.map(Self.input(for:)),
                leadDays: ReminderSettings.leadDays(defaults),
                now: .now,
                calendar: calendar,
                minuteOfDay: ReminderSettings.minuteOfDay(defaults)
            )
        } else {
            plan = [] // Reminders are off: this removes the ones already scheduled.
        }
        await scheduler.sync(plan, locale: locale, tone: BillyTone.stored(in: defaults), calendar: calendar)
    }

    /// Step 1: the automatic rules write their due payments down. Saves only if something changed, so the save
    /// that this causes does not start another round.
    func bookDuePayments() {
        // First the doubles that sync may have brought (two households, a payment written twice), so the
        // booking below works on one clean household.
        _ = try? HouseholdMaintenance.cleanUp(in: context)
        _ = try? RecurrenceBooking.bookDueAutomatically(in: context, calendar: calendar)
        if context.hasChanges {
            try? context.saveOrRollback()
        }
    }

    private static func input(for rule: RecurringRule) -> ReminderInput {
        ReminderInput(
            key: rule.objectID.uriRepresentation().absoluteString.filter { $0.isLetter || $0.isNumber },
            name: rule.name ?? "",
            amount: rule.amount,
            nextDue: rule.nextDueDate,
            endDate: rule.endDate,
            schedule: rule.schedule,
            isExpense: rule.kind == .expense,
            isIncome: rule.kind == .income,
            autoBook: rule.autoBook,
            ruleID: rule.objectID.uriRepresentation().absoluteString
        )
    }
}
