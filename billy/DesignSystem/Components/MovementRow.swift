//
//  MovementRow.swift
//  billy
//

import SwiftUI

/// One row of the movements list: icon, title, "account · author" and the amount.
/// The amount is the positive stored value; the row shows the sign from the kind
/// ("−" for expenses, "+" for income, none for transfers, which are neutral).
struct MovementRow: View {
    let kind: MovementKind
    let category: CategoryCode
    let title: String
    let subtitle: String
    let amount: Money

    var body: some View {
        HStack(spacing: 12) {
            if kind == .transfer {
                CategoryIcon(symbolName: kind.symbolName, tint: MovementKind.transferTintRGB, label: kind.title)
            } else {
                CategoryIcon(category)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: title)
                    .font(.body)
                    .lineLimit(1)
                Text(verbatim: subtitle)
                    .font(.subheadline)
                    .foregroundStyle(Palette.muted)
                    .lineLimit(1)
            }

            Spacer(minLength: 8)

            // The amount never gets cut: when the row is tight, the title and subtitle give way instead.
            AmountText(displayedAmount, style: kind == .transfer ? .plain : .signed)
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }

    private var displayedAmount: Money {
        Money(cents: kind == .transfer ? amount.cents : amount.cents * kind.sign, currencyCode: amount.currencyCode)
    }
}

#if DEBUG

#Preview("MovementRow") {
    VStack(spacing: 16) {
        MovementRow(kind: .expense, category: .cibo, title: "Pizzeria", subtitle: "Carta · Gian", amount: Money(cents: 4_850))
        MovementRow(kind: .income, category: .entrate, title: "Stipendio", subtitle: "Conto principale · Gian", amount: Money(cents: 190_000))
        MovementRow(kind: .transfer, category: .altro, title: "Risparmio del mese", subtitle: "Conto principale → Risparmi", amount: Money(cents: 20_000))
    }
    .previewCanvas()
}

#endif
