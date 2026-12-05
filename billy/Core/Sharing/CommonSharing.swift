//
//  CommonSharing.swift
//  billy
//

import CloudKit
import CoreData
import Observation
#if os(macOS)
import AppKit
#endif

/// Creating the invitation to the common account (CloudKit Sharing).
///
/// Not verifiable with tests or previews: it needs two devices with two iCloud accounts.
enum CommonSharing {
    /// A share ready to be shown to the system sharing screen.
    struct Invitation: Identifiable {
        let id = UUID()
        let share: CKShare
        let container: CKContainer
    }

    enum SharingError: LocalizedError {
        case noStack

        var errorDescription: String? {
            "Non riesco a raggiungere iCloud adesso. Riprova tra poco."
        }
    }

    /// The invitation to show: the existing share if the household was already shared (to manage who is in), or
    /// a new one (which CloudKit creates and saves here).
    static func invitation(for household: Household) async throws -> Invitation {
        guard let persistence = PersistenceController.running else { throw SharingError.noStack }
        let container = persistence.container
        let ckContainer = CKContainer(identifier: PersistenceController.cloudKitContainerIdentifier)

        if let existing = try container.fetchShares(matching: [household.objectID])[household.objectID] {
            return Invitation(share: existing, container: ckContainer)
        }

        let (_, share, shareContainer) = try await container.share([household], to: nil)
        share[CKShare.SystemFieldKey.title] = (household.name ?? CommonAccount.defaultName) as CKRecordValue
        return Invitation(share: share, container: shareContainer)
    }

    #if os(macOS)
    /// On the Mac the system sharing service shows its own panel.
    static func present(_ invitation: Invitation) {
        let provider = NSItemProvider()
        provider.registerCloudKitShare(invitation.share, container: invitation.container)
        NSSharingService(named: .cloudSharing)?.perform(withItems: [provider])
    }
    #endif
}

/// What happened to an invitation that arrived from outside (a tap on the link, in Messages or Mail).
/// Lives for the whole app, because the system hands the invitation over before any screen exists.
@MainActor
@Observable
final class InvitationInbox {
    static let shared = InvitationInbox()

    enum Notice: Identifiable {
        /// Sync is off (free plan, or the user chose "only on this device"): the shared store does not exist.
        case needsICloud
        case joined
        case failed(String)

        var id: String {
            switch self {
            case .needsICloud: "needsICloud"
            case .joined: "joined"
            case .failed(let message): "failed-\(message)"
            }
        }
    }

    var notice: Notice?

    /// Accepts the invitation: the shared household shows up in the shared store after a moment.
    func accept(_ metadata: CKShare.Metadata) {
        guard let persistence = PersistenceController.running, let sharedStore = persistence.sharedStore else {
            notice = .needsICloud
            return
        }
        persistence.container.acceptShareInvitations(from: [metadata], into: sharedStore) { [weak self] _, error in
            Task { @MainActor in
                if let error {
                    self?.notice = .failed(error.localizedDescription)
                } else {
                    await CurrentUser.refresh()
                    self?.notice = .joined
                }
            }
        }
    }
}
