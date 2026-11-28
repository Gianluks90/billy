//
//  billyApp.swift
//  billy
//
//  Created by Gianluca Marino on 28/11/2026.
//

import SwiftUI

@main
struct billyApp: App {
    // Created once for the whole app lifetime (like a root-level service in Angular).
    private let persistence: PersistenceController

    // What the user has (free or Plus): decides which features are unlocked.
    @State private var entitlements: EntitlementStore

    // `@State` keeps the theme alive for the life of the app; it loads and saves the user's choices.
    @State private var theme = ThemeStore(defaults: .standard)

    // Keeps the local reminders for recurring payments up to date.
    @State private var reminders: ReminderCoordinator

    @Environment(\.scenePhase) private var scenePhase

    init() {
        // Local unless the user chose iCloud AND has Plus. The choice is read once, here: changing it applies
        // at the next launch.
        let entitlements = EntitlementStore(defaults: .standard)
        let mode = StorageMode.resolve(
            requested: StorageSettings().requestedMode,
            syncUnlocked: entitlements.isUnlocked(.iCloudSync)
        )
        let persistence = PersistenceController(storageMode: mode)
        self.persistence = persistence
        _entitlements = State(initialValue: entitlements)
        _reminders = State(initialValue: ReminderCoordinator(context: persistence.viewContext))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                // Makes the Core Data context available to every child view via @Environment.
                .environment(\.managedObjectContext, persistence.viewContext)
                // Italian first: remove when the English translation exists (see AppLocale).
                .environment(\.locale, AppLocale.italian)
                .environment(entitlements)
                .environment(\.activeStorageMode, persistence.storageMode)
                // Theme in the environment + accent as the tint of all native controls + light/dark choice.
                .themed(by: theme)
                .task { reminders.start() }
        }
        // Days go by while the app is closed: when it comes back, plan the reminders again.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reminders.scheduleSoon() }
        }
    }
}
