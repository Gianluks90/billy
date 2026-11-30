//
//  NewMovementAction.swift
//  billy
//
//  "Nuovo movimento" as one action that the whole app can reach: the Mac toolbar button, and the ⌘N menu item.
//  `RootView` owns the form; everyone else only asks it to open.
//

import SwiftUI

extension EnvironmentValues {
    /// Opens the new movement form. Set by `RootView`; views like the Mac toolbar button call it.
    @Entry var newMovement: () -> Void = {}
}

extension FocusedValues {
    /// The same action, for the menu bar. Nil while it can't run (no account yet, welcome in progress):
    /// the menu item is then disabled.
    @Entry var newMovement: (() -> Void)?
}

/// The File > "Nuovo movimento" menu item (⌘N). It replaces the system "New" item: Billy has no documents.
/// On iPad with a keyboard it shows up in the shortcut list (hold ⌘).
struct NewMovementCommands: Commands {
    @FocusedValue(\.newMovement) private var newMovement

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nuovo movimento") { newMovement?() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(newMovement == nil)
        }
    }
}
