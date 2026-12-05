//
//  Wordmark.swift
//  billy
//

import SwiftUI

/// The "billy" logotype with its dot in the accent color, and "plus" next to it while Billy Plus is active.
struct Wordmark: View {
    @Environment(ThemeStore.self) private var theme
    // Optional: previews and screens without the store simply show the plain logotype.
    @Environment(EntitlementStore.self) private var entitlements: EntitlementStore?

    var body: some View {
        HStack(spacing: 8) {
            Circle()
                .fill(theme.accentColor)
                .frame(width: 12, height: 12)
            Text(verbatim: "billy")
                .font(.system(.title, design: .rounded, weight: .heavy))
            if entitlements?.plan == .plus {
                Text(verbatim: "plus")
                    .font(.system(.title3, design: .rounded, weight: .heavy))
                    .foregroundStyle(theme.accentColor)
            }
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
