//
//  Metrics.swift
//  billy
//

import CoreGraphics

/// Shapes and spacing, on a 4 pt grid. Corners are always `.continuous` (see `BlockCard`).
enum Metrics {
    /// Corner radius of regular blocks (28-32 pt range).
    static let blockRadius: CGFloat = 28
    /// Corner radius of the big hero blocks, like Billy's nudge.
    static let heroRadius: CGFloat = 32
    /// Corner radius of the highlighted figures inside a sentence.
    static let chipRadius: CGFloat = 14
    /// Padding inside a block (16-20).
    static let blockPadding: CGFloat = 20
    /// Gap between blocks (10-14).
    static let blockSpacing: CGFloat = 12
    /// Margin between the screen edge and the content.
    static let screenPadding: CGFloat = 20
    /// Maximum content width on iPad and Mac.
    static let maxContentWidth: CGFloat = 700
}
