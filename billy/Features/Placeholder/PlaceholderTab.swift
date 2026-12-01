//
//  PlaceholderTab.swift
//  billy
//

import SwiftUI

/// Stand-in for a tab whose feature doesn't exist yet. Replaced by the real screens in the next roadmap steps.
struct PlaceholderTab: View {
    let title: LocalizedStringKey
    let systemImage: String

    var body: some View {
        ContentUnavailableView(
            title,
            systemImage: systemImage,
            description: Text("In arrivo nei prossimi passi.")
        )
        .screenBackground()
    }
}

#if DEBUG

#Preview("PlaceholderTab") {
    PlaceholderTab(title: "Movimenti", systemImage: "list.bullet")
        .previewScreen()
}

#endif
