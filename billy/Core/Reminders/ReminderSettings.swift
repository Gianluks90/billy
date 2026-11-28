//
//  ReminderSettings.swift
//  billy
//

import Foundation

/// The user's reminder preferences. They are personal (each person decides if and when to be warned on
/// their own device), so they live in `UserDefaults` and NOT in the shared Core Data graph.
nonisolated enum ReminderSettings {
    static let enabledKey = "reminders.enabled"
    static let leadDaysKey = "reminders.leadDays"

    static let defaultEnabled = true
    static let defaultLeadDays = 3
    /// How many days before the due date the reminder can fire (0 = the day itself).
    static let leadDayOptions = [0, 1, 2, 3, 7]
    /// Time of day of the reminders.
    static let hour = 9

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? defaultEnabled
    }

    static func leadDays(_ defaults: UserDefaults = .standard) -> Int {
        let stored = defaults.object(forKey: leadDaysKey) as? Int ?? defaultLeadDays
        return leadDayOptions.contains(stored) ? stored : defaultLeadDays
    }
}

extension Notification.Name {
    /// Posted when the user changes the reminder preferences or the rules, so the reminders get planned again.
    static let remindersNeedUpdate = Notification.Name("billy.remindersNeedUpdate")
}
