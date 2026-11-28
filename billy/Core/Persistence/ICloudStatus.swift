//
//  ICloudStatus.swift
//  billy
//

import CloudKit

/// Whether this device can use iCloud right now. It only informs the user (the settings say what is going on):
/// the data lives on the device first and iCloud is optional, so no status ever blocks the app.
nonisolated enum ICloudStatus: Equatable, Sendable {
    /// The answer has not arrived yet.
    case checking
    case available
    /// No iCloud account is signed in on this device.
    case noAccount
    /// Parental controls or a management profile forbid iCloud.
    case restricted
    case temporarilyUnavailable
    /// CloudKit could not tell (offline, service down) or answered with something we don't know.
    case unknown

    init(_ status: CKAccountStatus) {
        switch status {
        case .available: self = .available
        case .noAccount: self = .noAccount
        case .restricted: self = .restricted
        case .temporarilyUnavailable: self = .temporarilyUnavailable
        case .couldNotDetermine: self = .unknown
        @unknown default: self = .unknown
        }
    }

    var isAvailable: Bool { self == .available }

    /// Asks CloudKit. Only call it when the user is looking at the settings, never at launch: the first launch
    /// must not touch iCloud.
    @MainActor
    static func current() async -> ICloudStatus {
        do {
            let container = CKContainer(identifier: PersistenceController.cloudKitContainerIdentifier)
            return ICloudStatus(try await container.accountStatus())
        } catch {
            return .unknown
        }
    }
}
