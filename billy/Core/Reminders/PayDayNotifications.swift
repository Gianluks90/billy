//
//  PayDayNotifications.swift
//  billy
//
//  "È giorno di paga": the notification of an income that is due, and what happens when the user answers it
//  from the notification itself (without opening the app).
//

import CoreData
import Foundation
import UserNotifications

/// What the user can answer from a pay-day notification. These are the actions that appear when the notification
/// is pressed and held (or swiped on the Mac).
nonisolated enum PayDayAction: String, Sendable {
    /// Writes the pay down with the amount of the rule ("di solito").
    case asExpected = "billy.payday.asExpected"
    /// A text field right in the notification: writes the pay down with the amount typed.
    case enterAmount = "billy.payday.enterAmount"
    /// Not now. The notification of the day after is already planned, so there is nothing else to do.
    case later = "billy.payday.later"

    /// The set of actions of a pay-day notification.
    static let categoryIdentifier = "billy.payday"
    /// Key in the notification's `userInfo` with the id of the rule it is about.
    static let ruleIDKey = "ruleID"

    /// The category to teach the system at launch.
    static func category() -> UNNotificationCategory {
        let asExpected = UNNotificationAction(
            identifier: PayDayAction.asExpected.rawValue,
            title: String(localized: "Come previsto"),
            options: []
        )
        let enterAmount = UNTextInputNotificationAction(
            identifier: PayDayAction.enterAmount.rawValue,
            title: String(localized: "Inserisci importo"),
            options: [],
            textInputButtonTitle: String(localized: "Registra"),
            textInputPlaceholder: String(localized: "Quanto è arrivato?")
        )
        let later = UNNotificationAction(
            identifier: PayDayAction.later.rawValue,
            title: String(localized: "Più tardi"),
            options: []
        )
        return UNNotificationCategory(
            identifier: categoryIdentifier,
            actions: [asExpected, enterAmount, later],
            intentIdentifiers: [],
            options: []
        )
    }
}

/// Decides what an answer to a pay-day notification does. No notifications in here (the responder below takes
/// care of those), so it can be tested on its own.
@MainActor
enum PayDayResponse {
    enum Outcome: Equatable {
        /// The pay was written down; this is the amount.
        case booked(cents: Int64)
        /// Nothing to do: "later", a rule that is gone or already finished.
        case nothingToDo
    }

    enum ResponseError: Error, Equatable {
        /// The text typed in the notification is not an amount.
        case invalidAmount
    }

    /// - Parameters:
    ///   - ruleID: the rule's Core Data id as text (from the notification).
    ///   - text: what the user typed, for `.enterAmount`.
    /// The pay is dated on the pay day (the rule's due date), even if the answer comes a day later.
    /// The rule keeps its own amount: it stays the "usually" figure (the forecast will use what was really booked).
    static func handle(
        _ action: PayDayAction,
        ruleID: String,
        text: String?,
        in context: NSManagedObjectContext,
        locale: Locale,
        calendar: Calendar = .current
    ) throws -> Outcome {
        guard action != .later, let rule = rule(withID: ruleID, in: context), !rule.isFinished else {
            return .nothingToDo
        }

        let movement: Movement
        switch action {
        case .later:
            return .nothingToDo
        case .asExpected:
            movement = try RecurrenceBooking.book(rule, in: context, calendar: calendar)
        case .enterAmount:
            let currency = rule.account?.currencyCode ?? Money.defaultCurrencyCode
            guard let money = Money(input: text ?? "", currencyCode: currency, locale: locale), money.cents > 0 else {
                throw ResponseError.invalidAmount
            }
            movement = try RecurrenceBooking.book(rule, in: context, amountCents: money.cents, calendar: calendar)
        }
        try context.saveOrRollback()
        return .booked(cents: movement.amountCents)
    }

    /// The rule behind a notification, if it still exists.
    ///
    /// The text is checked BEFORE it goes to Core Data: for anything that is not shaped like
    /// `x-coredata://<store>/RecurringRule/p<number>` Core Data raises an Objective-C exception, and Swift can't
    /// catch those: the whole app would abort on a notification with a damaged reference.
    static func rule(withID text: String, in context: NSManagedObjectContext) -> RecurringRule? {
        guard
            let url = URL(string: text),
            isRuleID(url),
            let id = context.persistentStoreCoordinator?.managedObjectID(forURIRepresentation: url)
        else { return nil }
        return try? context.existingObject(with: id) as? RecurringRule
    }

    /// `x-coredata://<store>/RecurringRule/p12` (a saved object; `t` instead of `p` is a not-yet-saved one).
    static func isRuleID(_ url: URL) -> Bool {
        let path = url.pathComponents // ["/", "RecurringRule", "p12"]
        return url.scheme == "x-coredata"
            && path.count == 3
            && path[1] == "RecurringRule"
            && (path[2].hasPrefix("p") || path[2].hasPrefix("t"))
            && path[2].count > 1
    }
}

/// The system's contact point for notifications: it is told about the pay-day actions at launch, shows
/// notifications even while the app is open, and passes the user's answers to `PayDayResponse`.
@MainActor
final class NotificationResponder: NSObject, UNUserNotificationCenterDelegate {
    private let context: NSManagedObjectContext
    private let locale: Locale

    /// `locale` defaults to Italian (resolved here, because default arguments are evaluated outside the main actor).
    init(context: NSManagedObjectContext, locale: Locale? = nil) {
        self.context = context
        self.locale = locale ?? AppLocale.italian
        super.init()
    }

    /// Call at launch (in the app's initializer, before the first screen): a notification answered while the app
    /// is closed wakes it up and needs the delegate to be there already.
    func start() {
        let center = UNUserNotificationCenter.current()
        center.delegate = self
        center.setNotificationCategories([PayDayAction.category()])
    }

    // MARK: UNUserNotificationCenterDelegate

    /// While the app is open the notification is shown anyway, like when it is closed.
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        [.banner, .list, .sound]
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse
    ) async {
        // Only a pay-day action needs an answer: a plain tap just opens the app (the Home shows what is waiting).
        guard
            let action = PayDayAction(rawValue: response.actionIdentifier),
            let ruleID = response.notification.request.content.userInfo[PayDayAction.ruleIDKey] as? String
        else { return }
        let text = (response as? UNTextInputNotificationResponse)?.userText
        await answer(action, ruleID: ruleID, text: text)
    }

    private func answer(_ action: PayDayAction, ruleID: String, text: String?) {
        do {
            let outcome = try PayDayResponse.handle(action, ruleID: ruleID, text: text, in: context, locale: locale)
            if case .booked = outcome {
                // The rule moved on: plan the reminders again (the one of the day after is no longer needed).
                NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
            }
        } catch PayDayResponse.ResponseError.invalidAmount {
            // Nobody is looking at the screen: say it with a notification, once.
            say(String(localized: "Non ho capito l'importo. Apri Billy e registralo da lì."))
        } catch {
            say(error.localizedDescription)
        }
    }

    /// A short notification right away. Its identifier does NOT start with the reminders' prefix, so the next
    /// planning doesn't remove it.
    private func say(_ text: String) {
        let content = UNMutableNotificationContent()
        content.title = "Billy"
        content.body = text
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "billy.say.\(UUID().uuidString)",
            content: content,
            trigger: UNTimeIntervalNotificationTrigger(timeInterval: 1, repeats: false)
        )
        Task { try? await UNUserNotificationCenter.current().add(request) }
    }
}
