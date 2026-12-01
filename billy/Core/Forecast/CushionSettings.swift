//
//  CushionSettings.swift
//  billy
//

import Foundation

/// The cushion: money the user wants to keep aside, that Billy never counts as spendable. It lowers what the Home
/// says you can spend, and it is the line "Posso permettermelo?" doesn't let the balance cross.
///
/// Personal like the other preferences, so it lives in `UserDefaults` and not in the shared data. Stored as whole
/// cents in an `Int` (what `@AppStorage` can hold); zero until the user sets it.
nonisolated enum CushionSettings {
    static let key = "forecast.cushionCents"

    /// The stored value as the cents to use: a negative or damaged value is the same as no cushion.
    static func cents(fromStored stored: Int) -> Int64 {
        max(0, Int64(stored))
    }

    static func cents(_ defaults: UserDefaults = .standard) -> Int64 {
        cents(fromStored: defaults.integer(forKey: key))
    }
}
