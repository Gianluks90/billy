//
//  ModelPresentation.swift
//  billy
//
//  How the model's enums look on screen: Italian names, SF Symbols and tints.
//

import Foundation

extension AccountKind {
    nonisolated var title: LocalizedStringResource {
        switch self {
        case .card: "Carta"
        case .bank: "Conto"
        case .savings: "Risparmi"
        case .cash: "Contanti"
        }
    }

    nonisolated var symbolName: String {
        switch self {
        case .card: "creditcard.fill"
        case .bank: "building.columns.fill"
        case .savings: "leaf.fill"
        case .cash: "banknote.fill"
        }
    }

    /// Tint of the account's dot/icon.
    nonisolated var tintRGB: RGB {
        switch self {
        case .card: RGB(hex: 0x3B6FE0)
        case .bank: RGB(hex: 0x1FB5A8)
        case .savings: RGB(hex: 0x3DBE6B)
        case .cash: RGB(hex: 0xF5C518)
        }
    }
}

extension RecurrenceFrequency {
    /// Name for the picker.
    nonisolated var title: LocalizedStringResource {
        switch self {
        case .weekly: "Settimanale"
        case .monthly: "Mensile"
        case .yearly: "Annuale"
        }
    }
}

extension RecurrenceSchedule {
    /// "Ogni mese", "Ogni 3 mesi", "Ogni 2 settimane"...
    nonisolated var summary: LocalizedStringResource {
        switch (frequency, interval) {
        case (.weekly, 1): "Ogni settimana"
        case (.weekly, let count): "Ogni \(count) settimane"
        case (.monthly, 1): "Ogni mese"
        case (.monthly, let count): "Ogni \(count) mesi"
        case (.yearly, 1): "Ogni anno"
        case (.yearly, let count): "Ogni \(count) anni"
        }
    }
}

extension MovementKind {
    nonisolated var title: LocalizedStringResource {
        switch self {
        case .expense: "Spesa"
        case .income: "Entrata"
        case .transfer: "Trasferimento"
        }
    }

    nonisolated var symbolName: String {
        switch self {
        case .expense: "arrow.up.right"
        case .income: "arrow.down.left"
        case .transfer: "arrow.left.arrow.right"
        }
    }

    /// Neutral tint of transfers, which have no category.
    nonisolated static let transferTintRGB = RGB(hex: 0x8E8E99)
}
