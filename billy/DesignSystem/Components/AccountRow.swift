//
//  AccountRow.swift
//  billy
//

import SwiftUI

/// One row of the accounts list: icon in the account's tint, name, type and balance.
struct AccountRow: View {
    let kind: AccountKind
    let name: String
    let balance: Money
    /// Savings accounts are left out of the "liquid" money, and the row says so.
    let isSavings: Bool

    var body: some View {
        HStack(spacing: 12) {
            CategoryIcon(symbolName: kind.symbolName, tint: kind.tintRGB, label: kind.title)

            VStack(alignment: .leading, spacing: 2) {
                Text(verbatim: name)
                    .font(.body)
                    .lineLimit(1)
                HStack(spacing: 4) {
                    Text(kind.title)
                    if isSavings {
                        Text("· non nel liquido")
                    }
                }
                .font(.subheadline)
                .foregroundStyle(Palette.muted)
                .lineLimit(1)
            }

            Spacer(minLength: 8)

            // The balance never gets cut: when the row is tight, the name gives way instead.
            AmountText(balance)
                .font(.body.weight(.semibold))
                .fixedSize(horizontal: true, vertical: false)
                .layoutPriority(1)
        }
        .accessibilityElement(children: .combine)
    }
}

#if DEBUG

#Preview("AccountRow") {
    VStack(spacing: 16) {
        AccountRow(kind: .bank, name: "Conto principale", balance: Money(cents: 361_150), isSavings: false)
        AccountRow(kind: .card, name: "Carta", balance: Money(cents: 120_000), isSavings: false)
        AccountRow(kind: .savings, name: "Risparmi", balance: Money(cents: 680_000), isSavings: true)
        AccountRow(kind: .cash, name: "Contanti", balance: Money(cents: -1_500), isSavings: false)
    }
    .previewCanvas()
}

#endif
