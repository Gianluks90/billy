//
//  FlowLayout.swift
//  billy
//

import SwiftUI

private nonisolated struct FlowLeadingSpaceKey: LayoutValueKey {
    static let defaultValue = true
}

extension View {
    /// Tells `FlowLayout` whether a space goes before this item (false for punctuation glued to the previous one).
    func flowLeadingSpace(_ hasSpace: Bool) -> some View {
        layoutValue(key: FlowLeadingSpaceKey.self, value: hasSpace)
    }
}

/// Lays items out left to right and wraps to a new line when they don't fit, like words in a paragraph.
/// Items on the same line share their first text baseline, so big highlighted figures sit on the text line.
/// (Left-to-right only for now; right-to-left languages will need the layout direction.)
struct FlowLayout: Layout {
    /// Width of the space between two items.
    var spacing: CGFloat
    var lineSpacing: CGFloat

    private struct Item {
        let index: Int
        let size: CGSize
        let baseline: CGFloat
        let x: CGFloat
    }

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        arrange(width: proposal.width ?? .infinity, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let offsets = arrange(width: bounds.width, subviews: subviews).offsets
        for (index, subview) in subviews.enumerated() {
            subview.place(
                at: CGPoint(x: bounds.minX + offsets[index].x, y: bounds.minY + offsets[index].y),
                anchor: .topLeading,
                proposal: .unspecified
            )
        }
    }

    private func arrange(width: CGFloat, subviews: Subviews) -> (offsets: [CGPoint], size: CGSize) {
        // 1. Split the items into lines.
        var rows: [[Item]] = [[]]
        var x: CGFloat = 0
        for (index, subview) in subviews.enumerated() {
            let size = subview.sizeThatFits(.unspecified)
            let baseline = subview.dimensions(in: .unspecified)[.firstTextBaseline]
            var gap = subview[FlowLeadingSpaceKey.self] ? spacing : 0

            if let last = rows.last, !last.isEmpty, x + gap + size.width > width {
                rows.append([])
                x = 0
                gap = 0
            }
            if rows[rows.count - 1].isEmpty { gap = 0 }

            x += gap
            rows[rows.count - 1].append(Item(index: index, size: size, baseline: baseline, x: x))
            x += size.width
        }

        // 2. Stack the lines, aligning the baselines inside each one.
        var offsets = Array(repeating: CGPoint.zero, count: subviews.count)
        var y: CGFloat = 0
        var widest: CGFloat = 0
        for row in rows where !row.isEmpty {
            let ascent = row.map(\.baseline).max() ?? 0
            let descent = row.map { $0.size.height - $0.baseline }.max() ?? 0
            for item in row {
                offsets[item.index] = CGPoint(x: item.x, y: y + ascent - item.baseline)
            }
            if let last = row.last { widest = max(widest, last.x + last.size.width) }
            y += ascent + descent + lineSpacing
        }
        return (offsets, CGSize(width: widest, height: max(0, y - lineSpacing)))
    }
}
