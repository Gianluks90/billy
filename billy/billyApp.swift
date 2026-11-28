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
    private let persistence = PersistenceController.shared

    // `@State` keeps the theme alive for the life of the app; it loads and saves the user's choices.
    @State private var theme = ThemeStore(defaults: .standard)

    var body: some Scene {
        WindowGroup {
            RootView()
                // Makes the Core Data context available to every child view via @Environment.
                .environment(\.managedObjectContext, persistence.viewContext)
                // Italian first: remove when the English translation exists (see AppLocale).
                .environment(\.locale, AppLocale.italian)
                // Theme in the environment + accent as the tint of all native controls + light/dark choice.
                .themed(by: theme)
        }
    }
}
