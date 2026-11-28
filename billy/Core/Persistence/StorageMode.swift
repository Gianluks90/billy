//
//  StorageMode.swift
//  billy
//

import Foundation

/// Where the user's data lives. Local is the default: the app works fully without iCloud.
nonisolated enum StorageMode: String, CaseIterable, Sendable {
    /// Only on this device. CloudKit is never contacted.
    case local
    /// Synchronized through the user's iCloud (a Plus feature).
    case iCloud

    /// The mode the app really starts with: iCloud needs both the user's choice and the Plus plan.
    /// Losing Plus brings the app back to local (the data stays, only the sync stops).
    static func resolve(requested: StorageMode, syncUnlocked: Bool) -> StorageMode {
        requested == .iCloud && syncUnlocked ? .iCloud : .local
    }
}

/// The user's choice of storage mode, kept in `UserDefaults` (it is personal, not part of the shared data).
/// The choice is read when the app starts: changing it takes effect at the next launch.
nonisolated struct StorageSettings {
    static let key = "storageMode"

    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    var requestedMode: StorageMode {
        get { defaults.string(forKey: Self.key).flatMap(StorageMode.init(rawValue:)) ?? .local }
        nonmutating set { defaults.set(newValue.rawValue, forKey: Self.key) }
    }
}
