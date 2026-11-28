//
//  CategoryStyle.swift
//  billy
//

import SwiftUI

extension CategoryCode {
    /// Italian display name of the category.
    nonisolated var title: LocalizedStringResource {
        switch self {
        case .casa: "Casa"
        case .cibo: "Cibo"
        case .trasporti: "Trasporti"
        case .salute: "Salute"
        case .svago: "Svago"
        case .shopping: "Shopping"
        case .abbonamenti: "Abbonamenti"
        case .finanziamenti: "Finanziamenti"
        case .altro: "Altro"
        case .entrate: "Entrate"
        }
    }

    /// Raw tint of the category, the same everywhere in the app (icons and charts).
    nonisolated var tintRGB: RGB {
        switch self {
        case .casa: RGB(hex: 0x5BB5F0) // light blue
        case .cibo: RGB(hex: 0x3DBE6B) // green
        case .trasporti: RGB(hex: 0xF5C518) // yellow
        case .salute: RGB(hex: 0x1FB5A8) // teal
        case .svago: RGB(hex: 0xFF6F61) // coral
        case .shopping: RGB(hex: 0xA58BFF) // light purple
        case .abbonamenti: RGB(hex: 0x3B6FE0) // blue
        case .finanziamenti: RGB(hex: 0xD9822B) // amber brown, far from the yellow of transport
        case .altro: RGB(hex: 0x8E8E99) // gray
        case .entrate: RGB(hex: 0x0B7A43) // dark green
        }
    }

    nonisolated var symbolName: String {
        switch self {
        case .casa: "house.fill"
        case .cibo: "fork.knife"
        case .trasporti: "car.fill"
        case .salute: "cross.case.fill"
        case .svago: "party.popper.fill"
        case .shopping: "bag.fill"
        case .abbonamenti: "repeat"
        case .finanziamenti: "creditcard.fill"
        case .altro: "ellipsis"
        case .entrate: "arrow.down.circle.fill"
        }
    }
}

/// SF Symbol plus tint of a category, used by `CategoryIcon` and the charts.
struct CategoryStyle {
    let symbolName: String
    let tint: Color
    /// White or ink, whichever reads best on top of `tint`.
    let foreground: Color

    init(_ category: CategoryCode) {
        symbolName = category.symbolName
        tint = Color(category.tintRGB)
        foreground = Color(category.tintRGB.readableForeground)
    }
}
