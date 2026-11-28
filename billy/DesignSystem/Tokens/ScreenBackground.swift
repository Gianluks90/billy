//
//  ScreenBackground.swift
//  billy
//

import SwiftUI

extension View {
    /// Gives a whole screen (or column) the app background.
    ///
    /// The view first takes ALL the available space and only then gets the background: a plain
    /// `.background(Palette.bg)` on something that hugs its content (like `ContentUnavailableView`) paints just a
    /// strip behind it and leaves the system color around it, which looks like two overlapping backgrounds on Mac.
    func screenBackground() -> some View {
        frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(Palette.bg.ignoresSafeArea())
    }
}
