//
//  CurrentUser.swift
//  billy
//

import CloudKit
import Foundation

/// Who "I" am in the shared account: the CloudKit user record name of this iCloud account.
///
/// It is personal to this device, so it lives in `UserDefaults` (never in the shared data). It is only read from
/// CloudKit when the user starts using the common account (create or accept), never at launch: the first launch
/// must not touch iCloud.
nonisolated enum CurrentUser {
    private static let key = "currentUser.recordName"

    /// The last known record name, or nil if the common account was never used on this device.
    static var recordName: String? {
        get { UserDefaults.standard.string(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    /// Asks CloudKit for the record name of the signed-in account and remembers it.
    /// Returns nil when iCloud is not available (no account, restricted, offline).
    @discardableResult
    static func refresh(containerIdentifier: String = PersistenceController.cloudKitContainerIdentifier) async -> String? {
        do {
            let id = try await CKContainer(identifier: containerIdentifier).userRecordID()
            recordName = id.recordName
            return id.recordName
        } catch {
            return recordName
        }
    }
}
