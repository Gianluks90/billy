//
//  ReminderScheduler.swift
//  billy
//

import Foundation
import UserNotifications

/// The few things Billy needs from the system's notification center. It is a protocol so the tests can use
/// a fake one and never touch the real notifications.
protocol NotificationScheduling {
    func pendingIdentifiers() async -> [String]
    func removePending(identifiers: [String])
    func schedule(identifier: String, title: String, body: String, at fireDate: Date, calendar: Calendar) async throws
    func authorizationStatus() async -> UNAuthorizationStatus
    func requestAuthorization() async throws -> Bool
}

/// The real thing: `UNUserNotificationCenter` (local notifications, nothing leaves the device).
struct SystemNotificationCenter: NotificationScheduling {
    private var center: UNUserNotificationCenter { .current() }

    func pendingIdentifiers() async -> [String] {
        await center.pendingNotificationRequests().map(\.identifier)
    }

    func removePending(identifiers: [String]) {
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func schedule(identifier: String, title: String, body: String, at fireDate: Date, calendar: Calendar) async throws {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        content.sound = .default

        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try await center.add(UNNotificationRequest(identifier: identifier, content: content, trigger: trigger))
    }

    func authorizationStatus() async -> UNAuthorizationStatus {
        await center.notificationSettings().authorizationStatus
    }

    func requestAuthorization() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound, .badge])
    }
}

/// The words of a reminder. TODO(step 8): they come from `BillyVoice`, with the three tones.
/// The name is whatever the user typed ("Affitto"), so the text can't add an article in front of it.
nonisolated enum ReminderCopy {
    static func body(name: String, amount: Money, daysBefore: Int, locale: Locale) -> String {
        let figure = amount.formattedCompact(locale: locale)
        switch daysBefore {
        case 0:
            return String(localized: "Psst, \(name) (\(figure)) scade oggi.", comment: "Reminder: first is the name of the payment, second its amount.")
        case 1:
            return String(localized: "Psst, \(name) (\(figure)) scade domani.", comment: "Reminder: first is the name of the payment, second its amount.")
        default:
            return String(localized: "Psst, \(name) (\(figure)) arriva tra \(daysBefore) giorni.", comment: "Reminder: first is the name of the payment, second its amount, third the number of days left.")
        }
    }
}

/// Applies a plan to the notification center: it replaces ALL of Billy's pending reminders with the plan,
/// leaving any other notification alone. Planning from scratch every time keeps it simple and always right.
struct ReminderScheduler {
    let center: any NotificationScheduling

    func sync(_ plan: [PlannedReminder], locale: Locale, calendar: Calendar = .current) async {
        let ours = await center.pendingIdentifiers().filter { $0.hasPrefix(ReminderPlanner.identifierPrefix) }
        center.removePending(identifiers: ours)

        guard !plan.isEmpty else { return }
        let status = await center.authorizationStatus()
        guard status == .authorized || status == .provisional else { return }

        for reminder in plan {
            let body = ReminderCopy.body(name: reminder.name, amount: reminder.amount, daysBefore: reminder.daysBefore, locale: locale)
            try? await center.schedule(identifier: reminder.identifier, title: "Billy", body: body, at: reminder.fireDate, calendar: calendar)
        }
    }
}

enum ReminderAuthorization {
    /// Asks the system for permission the first time (while it is still undecided), at a moment that makes sense
    /// for the user. Returns the resulting status, so the interface can explain what to do if it was denied.
    @discardableResult
    static func requestIfNeeded(using customCenter: (any NotificationScheduling)? = nil) async -> UNAuthorizationStatus {
        let center = customCenter ?? SystemNotificationCenter()
        let status = await center.authorizationStatus()
        guard status == .notDetermined else { return status }
        _ = try? await center.requestAuthorization()
        return await center.authorizationStatus()
    }
}
