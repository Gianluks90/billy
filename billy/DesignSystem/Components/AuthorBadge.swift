//
//  AuthorBadge.swift
//  billy
//

import SwiftUI

/// Circle with a person's photo, or, without one, their initial, to show who did what. The color is the person's own
/// (saved as hex); the initial is white or ink depending on contrast.
struct AuthorBadge: View {
    let initial: String
    let colorHex: String
    /// The saved profile photo (see `ProfilePhoto`). If it can't be read, the initial is shown.
    let photoData: Data?

    /// Diameter; scales with Dynamic Type.
    @ScaledMetric private var size: CGFloat

    @Environment(ThemeStore.self) private var theme

    init(initial: String, colorHex: String, photoData: Data? = nil, diameter: CGFloat = 36) {
        self.initial = initial
        self.colorHex = colorHex
        self.photoData = photoData
        _size = ScaledMetric(wrappedValue: diameter, relativeTo: .body)
    }

    var body: some View {
        if let photo = photoData.flatMap(ProfilePhoto.image(from:)) {
            Image(decorative: photo, scale: 1)
                .resizable()
                .scaledToFill()
                .frame(width: size, height: size)
                .clipShape(.circle)
        } else {
            let rgb = RGB(hexString: colorHex) ?? theme.accent.rgb
            Text(verbatim: String(initial.prefix(1)))
                .font(.system(size: size * 0.45, weight: .bold, design: .rounded))
                .foregroundStyle(Color(rgb.readableForeground))
                .frame(width: size, height: size)
                .background(Color(rgb), in: .circle)
        }
    }
}

#if DEBUG

#Preview("AuthorBadge") {
    HStack(spacing: 12) {
        AuthorBadge(initial: "G", colorHex: "4B2FF0")
        AuthorBadge(initial: "M", colorHex: "FF6A2B")
        AuthorBadge(initial: "L", colorHex: "B6F03C")
        AuthorBadge(initial: "S", colorHex: "16151A")
    }
    .previewCanvas()
}

#endif
