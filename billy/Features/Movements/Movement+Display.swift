//
//  Movement+Display.swift
//  billy
//

import CoreData
import Foundation

extension Movement {
    /// What to call the movement in a list: its note, otherwise its subcategory, otherwise its category.
    var displayTitle: String {
        if let note, !note.isEmpty { return note }
        if let name = subcategory?.name, !name.isEmpty { return name }
        if kind == .transfer { return String(localized: MovementKind.transfer.title) }
        return String(localized: category.title)
    }

    /// "Account · author", or "From → To" for a transfer.
    var displaySubtitle: String {
        let accountName = account?.name ?? ""
        if kind == .transfer, let destination = destinationAccount?.name {
            return "\(accountName) → \(destination)"
        }
        let authorName = author?.name ?? ""
        return [accountName, authorName].filter { !$0.isEmpty }.joined(separator: " · ")
    }
}
