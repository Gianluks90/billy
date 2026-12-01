//
//  ReminderSettingsSection.swift
//  billy
//

import SwiftUI
import UserNotifications

/// The reminder preferences, as a section of the settings. They are personal (each person decides if and when to be
/// warned on their own device), so they live in `UserDefaults`, not in the shared data.
///
/// They used to sit inside the Ricorrenze sheet. They belong here: a global preference that also covers pay day,
/// found where people look for "notifications". The Ricorrenze sheet only says where they are.
struct ReminderSettingsSection: View {
    @AppStorage(ReminderSettings.enabledKey) private var isEnabled = ReminderSettings.defaultEnabled
    @AppStorage(ReminderSettings.leadDaysKey) private var leadDays = ReminderSettings.defaultLeadDays
    /// Minutes after midnight (the system's time picker works with dates: see `timeBinding`).
    @AppStorage(ReminderSettings.timeKey) private var minuteOfDay = ReminderSettings.defaultMinuteOfDay

    @Environment(\.scenePhase) private var scenePhase

    @State private var permission: UNAuthorizationStatus = .notDetermined

    var body: some View {
        Section {
            Toggle("Avvisami delle scadenze e del giorno di paga", isOn: $isEnabled)
                .onChange(of: isEnabled) { _, enabled in
                    Task {
                        if enabled { permission = await ReminderAuthorization.requestIfNeeded() }
                        NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
                    }
                }
            if isEnabled {
                Picker("Uscite: quando", selection: $leadDays) {
                    ForEach(ReminderSettings.leadDayOptions, id: \.self) { days in
                        Text(label(forDays: days)).tag(days)
                    }
                }
                .onChange(of: leadDays) {
                    NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
                }
                // Not everyone's day starts at nine: the time is theirs to choose, for expenses and for pay day.
                DatePicker("A che ora", selection: timeBinding, displayedComponents: .hourAndMinute)
                    .onChange(of: minuteOfDay) {
                        NotificationCenter.default.post(name: .remindersNeedUpdate, object: nil)
                    }
            }
            if isEnabled, permission == .denied {
                Label("Le notifiche di Billy sono spente nelle impostazioni di sistema: attivale per ricevere i promemoria.", systemImage: "bell.slash")
                    .font(.footnote)
                    .foregroundStyle(Palette.muted)
            }
        } header: {
            Text("Promemoria")
        } footer: {
            Text("Le uscite ti avvisano qualche giorno prima. Il giorno di paga ti chiedo io quanto è arrivato. Tutto all'ora che scegli.")
        }
        .listRowBackground(Palette.card)
        .task { permission = await SystemNotificationCenter().authorizationStatus() }
        // Coming back from the system settings, after turning the notifications on there.
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task { permission = await SystemNotificationCenter().authorizationStatus() }
        }
    }

    /// The time picker wants a `Date`; what is saved is the time of day in minutes (a wrong saved value shows as the default).
    private var timeBinding: Binding<Date> {
        Binding(
            get: {
                let minutes = ReminderSettings.isValid(minuteOfDay: minuteOfDay) ? minuteOfDay : ReminderSettings.defaultMinuteOfDay
                return Calendar.current.date(bySettingHour: minutes / 60, minute: minutes % 60, second: 0, of: .now) ?? .now
            },
            set: { date in
                let parts = Calendar.current.dateComponents([.hour, .minute], from: date)
                minuteOfDay = (parts.hour ?? 0) * 60 + (parts.minute ?? 0)
            }
        )
    }

    // Typed as LocalizedStringKey so the literals are translatable. The time is its own row.
    private func label(forDays days: Int) -> LocalizedStringKey {
        switch days {
        case 0: "Il giorno stesso"
        case 1: "1 giorno prima"
        default: "\(days) giorni prima"
        }
    }
}

#if DEBUG

#Preview("Promemoria") {
    Form { ReminderSettingsSection() }
        .formStyle(.grouped)
        .scrollContentBackground(.hidden)
        .screenBackground()
        .previewScreen()
}

#endif
