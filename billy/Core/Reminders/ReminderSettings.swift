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
    static let timeKey = "reminders.minuteOfDay"

    static let defaultEnabled = true
    static let defaultLeadDays = 3
    /// How many days before the due date the reminder can fire (0 = the day itself).
    static let leadDayOptions = [0, 1, 2, 3, 7]
    /// Time of day of the reminders, as minutes after midnight (9:00 until the user chooses another).
    static let defaultMinuteOfDay = 9 * 60

    static func isEnabled(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: enabledKey) as? Bool ?? defaultEnabled
    }

    static func leadDays(_ defaults: UserDefaults = .standard) -> Int {
        let stored = defaults.object(forKey: leadDaysKey) as? Int ?? defaultLeadDays
        return leadDayOptions.contains(stored) ? stored : defaultLeadDays
    }

    /// The time of day the user chose, as minutes after midnight (0...1439). Anything else falls back to the default.
    static func minuteOfDay(_ defaults: UserDefaults = .standard) -> Int {
        let stored = defaults.object(forKey: timeKey) as? Int ?? defaultMinuteOfDay
        return isValid(minuteOfDay: stored) ? stored : defaultMinuteOfDay
    }

    static func isValid(minuteOfDay: Int) -> Bool {
        (0..<24 * 60).contains(minuteOfDay)
    }

    /// "9:00" / "18:30", written the way the locale writes a time.
    static func timeText(minuteOfDay: Int, locale: Locale, calendar: Calendar = .current) -> String {
        let minutes = isValid(minuteOfDay: minuteOfDay) ? minuteOfDay : defaultMinuteOfDay
        let date = calendar.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: Date(timeIntervalSince1970: 0))
            ?? Date(timeIntervalSince1970: 0)
        return date.formatted(Date.FormatStyle(date: .omitted, time: .shortened, locale: locale, calendar: calendar, timeZone: calendar.timeZone))
    }
}

extension Notification.Name {
    /// Posted when the user changes the reminder preferences or the rules, so the reminders get planned again.
    static let remindersNeedUpdate = Notification.Name("billy.remindersNeedUpdate")
}
