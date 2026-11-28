//
//  PreviewSupport.swift
//  billy
//
//  Helpers for `#Preview` only; compiled out of Release builds.
//

#if DEBUG

import CoreData
import SwiftUI

extension View {
    /// Puts a component on the app background with a theme and the Italian locale, like the real app.
    /// The Core Data context is the in-memory sample store, so previews never touch CloudKit.
    func previewCanvas(accent: AccentPreset = .violet, appearance: Appearance = .light) -> some View {
        modifier(PreviewCanvasModifier(theme: ThemeStore(accent: accent, appearance: appearance)))
    }
}

extension View {
    /// Like the app root, for previewing a whole screen: theme, Italian locale and the in-memory sample store,
    /// without the padding and background that `previewCanvas` adds (screens bring their own).
    func previewScreen(accent: AccentPreset = .violet, appearance: Appearance = .light) -> some View {
        environment(\.locale, AppLocale.italian)
            .environment(\.managedObjectContext, PersistenceController.preview.viewContext)
            .themed(by: ThemeStore(accent: accent, appearance: appearance))
    }
}

private struct PreviewCanvasModifier: ViewModifier {
    let theme: ThemeStore

    func body(content: Content) -> some View {
        content
            .padding(Metrics.screenPadding)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
            .background(Palette.bg.ignoresSafeArea())
            .environment(\.locale, AppLocale.italian)
            .environment(\.managedObjectContext, PersistenceController.preview.viewContext)
            .themed(by: theme)
    }
}

#endif
