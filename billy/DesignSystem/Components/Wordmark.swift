//
//  Wordmark.swift
//  billy
//

import SwiftUI

/// The "billy" logotype with its dot in the accent color.
struct Wordmark: View {
    @Environment(ThemeStore.self) private var theme

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(theme.accentColor)
                .frame(width: 12, height: 12)
            Text(verbatim: "billy")
                .font(.system(.title, design: .rounded, weight: .heavy))
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG

#Preview("Wordmark") {
    Wordmark()
        .previewCanvas()
}

#endif
