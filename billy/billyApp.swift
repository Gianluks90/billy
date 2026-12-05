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

    // The system's contact point for notifications: it teaches the pay-day actions and passes the answers on.
    private let notificationResponder: NotificationResponder

    // What the user has (free or Plus): decides which features are unlocked.
    @State private var entitlements: EntitlementStore

    // Listens to StoreKit (purchases, offer codes, renewals, refunds) and tells `entitlements` what the user owns.
    @State private var purchases: PurchaseObserver

    // `@State` keeps the theme alive for the life of the app; it loads and saves the user's choices.
    @State private var theme = ThemeStore(defaults: .standard)

    // Keeps the local reminders for recurring payments up to date.
    @State private var reminders: ReminderCoordinator

    @Environment(\.scenePhase) private var scenePhase

    // Receives the CloudKit invitations to the common account (see AppDelegate).
    #if os(macOS)
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #else
    @UIApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    #endif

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
        // The system hands invitations over outside SwiftUI: they need to find the stack.
        PersistenceController.running = persistence
        // Now, not in `.task`: an action answered while the app is closed needs the delegate to exist already.
        let responder = NotificationResponder(context: persistence.viewContext)
        responder.start()
        notificationResponder = responder
        _entitlements = State(initialValue: entitlements)
        _purchases = State(initialValue: PurchaseObserver(entitlements: entitlements))
        _reminders = State(initialValue: ReminderCoordinator(context: persistence.viewContext))
    }

    var body: some Scene {
        WindowGroup {
            configured(RootView())
                .invitationAlerts()
                .task {
                    reminders.start()
                    purchases.start()
                }
        }
        // The window can't be dragged smaller than the minimum size `RootView` asks for.
        .windowResizability(.contentMinSize)
        // File > Nuovo movimento (⌘N).
        .commands { NewMovementCommands() }
        // Days go by while the app is closed: when it comes back, plan the reminders again.
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { reminders.scheduleSoon() }
        }

        #if os(macOS)
        // The standard Mac settings window (Billy > Settings, or ⌘,). It is a separate window, so it needs
        // the same environment as the main one.
        Settings {
            configured(SettingsView())
                .frame(width: 520, height: 560)
        }
        #endif
    }

    /// What every window of the app needs in its environment: the Core Data context, the language,
    /// the plan, the storage, and the theme.
    private func configured(_ content: some View) -> some View {
        content
            // Makes the Core Data context available to every child view via @Environment.
            .environment(\.managedObjectContext, persistence.viewContext)
            // Italian first: remove when the English translation exists (see AppLocale).
            .environment(\.locale, AppLocale.italian)
            .environment(entitlements)
            .environment(purchases)
            .environment(\.activeStorageMode, persistence.storageMode)
            .environment(\.privateStore, persistence.privateStore)
            // Theme in the environment + accent as the tint of all native controls + light/dark choice.
            .themed(by: theme)
    }
}
