//
//  CategoryIcon.swift
//  billy
//

import SwiftUI

/// Rounded square with an SF Symbol on a tint. For a category it is the category's own look, the same
/// everywhere in the app; the custom init serves the things that are not categories (transfers, accounts).
struct CategoryIcon: View {
    private let symbolName: String
    private let tint: RGB
    private let label: LocalizedStringResource

    /// Side of the square; scales with Dynamic Type.
    @ScaledMetric(relativeTo: .body) private var size: CGFloat = 40

    init(_ category: CategoryCode) {
        symbolName = category.symbolName
        tint = category.tintRGB
        label = category.title
    }

    init(symbolName: String, tint: RGB, label: LocalizedStringResource) {
        self.symbolName = symbolName
        self.tint = tint
        self.label = label
    }

    var body: some View {
        Image(systemName: symbolName)
            .font(.system(size: size * 0.45, weight: .semibold))
            .foregroundStyle(Color(tint.readableForeground))
            .frame(width: size, height: size)
            .background(Color(tint), in: .rect(cornerRadius: size * 0.3, style: .continuous))
            .accessibilityLabel(Text(label))
    }
}

#if DEBUG

#Preview("CategoryIcon") {
    LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 5), spacing: 16) {
        ForEach(CategoryCode.allCases, id: \.self) { category in
            VStack(spacing: 6) {
                CategoryIcon(category)
                Text(category.title)
                    .font(.caption2)
                    .foregroundStyle(Palette.muted)
            }
        }
        VStack(spacing: 6) {
            CategoryIcon(symbolName: MovementKind.transfer.symbolName, tint: MovementKind.transferTintRGB, label: MovementKind.transfer.title)
            Text(MovementKind.transfer.title)
                .font(.caption2)
                .foregroundStyle(Palette.muted)
        }
    }
    .previewCanvas()
}

#endif
