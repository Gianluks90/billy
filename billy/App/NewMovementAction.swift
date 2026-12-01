//
//  NewMovementAction.swift
//  billy
//
//  "Nuovo movimento" as one action that the whole app can reach: the Mac toolbar button, and the ⌘N menu item.
//  `RootView` owns the form; everyone else only asks it to open.
//

import SwiftUI

/// "Open the new movement form", as a value that can sit in the environment.
///
/// A bare closure can't: it isn't comparable, so SwiftUI would treat it as changed on every update and redraw
/// everything that reads it. This wrapper says "always equal" on purpose: the closure only flips a `@State` of
/// `RootView`, which never changes, so there is nothing for readers to be told about.
struct NewMovementAction: Equatable {
    private let action: () -> Void

    init(_ action: @escaping () -> Void) {
        self.action = action
    }

    func perform() { action() }

    static func == (lhs: NewMovementAction, rhs: NewMovementAction) -> Bool { true }
}

extension EnvironmentValues {
    /// Opens the new movement form. Set by `RootView`; views like the Mac toolbar button call it.
    @Entry var newMovement = NewMovementAction {}
}

extension FocusedValues {
    /// The same action, for the menu bar. Nil while it can't run (no account yet, welcome in progress):
    /// the menu item is then disabled.
    @Entry var newMovement: NewMovementAction?
}

/// The File > "Nuovo movimento" menu item (⌘N). It replaces the system "New" item: Billy has no documents.
/// On iPad with a keyboard it shows up in the shortcut list (hold ⌘).
struct NewMovementCommands: Commands {
    @FocusedValue(\.newMovement) private var newMovement

    var body: some Commands {
        CommandGroup(replacing: .newItem) {
            Button("Nuovo movimento") { newMovement?.perform() }
                .keyboardShortcut("n", modifiers: .command)
                .disabled(newMovement == nil)
        }
    }
}
