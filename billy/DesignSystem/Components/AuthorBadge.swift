//
//  AuthorBadge.swift
//  billy
//

import SwiftUI

/// Circle with a person's initial, to show who did what. The color is the person's own
/// (saved as hex); the initial is white or ink depending on contrast.
struct AuthorBadge: View {
    let initial: String
    let colorHex: String

    /// Diameter; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 36

    @Environment(ThemeStore.self) private var theme

    var body: some View {
        let rgb = RGB(hexString: colorHex) ?? theme.accent.rgb
        Text(verbatim: String(initial.prefix(1)))
            .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
            .foregroundStyle(Color(rgb.readableForeground))
            .frame(width: size, height: size)
            .background(Color(rgb), in: .circle)
    }
}

#Preview("AuthorBadge") {
    HStack(spacing: 12) {
        AuthorBadge(initial: "G", colorHex: "4B2FF0")
        AuthorBadge(initial: "M", colorHex: "FF6A2B")
        AuthorBadge(initial: "L", colorHex: "B6F03C")
        AuthorBadge(initial: "S", colorHex: "16151A")
    }
    .previewCanvas()
}
