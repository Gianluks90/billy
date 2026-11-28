//
//  AppLocale.swift
//  billy
//

import Foundation

enum AppLocale {
    /// Italian comes first: until the String Catalog and the English translation exist, the whole UI
    /// (dates, numbers) is forced to Italian so it never mixes with the Italian copy.
    /// Remove the override from `billyApp` when English is added.
    static let italian = Locale(identifier: "it_IT")
}
