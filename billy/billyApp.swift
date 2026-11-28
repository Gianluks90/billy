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

    var body: some Scene {
        WindowGroup {
            ContentView()
                // Makes the Core Data context available to every child view via @Environment.
                .environment(\.managedObjectContext, persistence.viewContext)
        }
    }
}
