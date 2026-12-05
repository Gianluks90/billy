//
//  PersistenceController.swift
//  billy
//

import CoreData
import CloudKit

/// Owns the Core Data stack: one `NSPersistentCloudKitContainer` with two stores,
/// a private one (the user's own data) and a shared one (data other people shared with them).
/// Think of it as a singleton "database client" you inject once at the app root.
final class PersistenceController {
    static let shared = PersistenceController()

    static let cloudKitContainerIdentifier = "iCloud.com.gianlucamarino.billy"

    static let privateStoreFileName = "Billy-private.sqlite"
    static let sharedStoreFileName = "Billy-shared.sqlite"

    /// The stack of the running app, so the system callbacks that arrive outside SwiftUI (accepting a CloudKit
    /// invitation) can reach it. Set once, by `billyApp`.
    nonisolated(unsafe) static var running: PersistenceController?

    let container: NSPersistentCloudKitContainer

    /// Store with the user's own data (CloudKit private database).
    private(set) var privateStore: NSPersistentStore?

    /// Store with data shared by others (CloudKit shared database).
    private(set) var sharedStore: NSPersistentStore?

    var viewContext: NSManagedObjectContext { container.viewContext }

    /// How the data is stored in this run (see `StorageMode`).
    let storageMode: StorageMode

    /// `inMemory: true` builds a throwaway stack with a single in-memory store and NO CloudKit
    /// options, so it can never read from or write to the user's real iCloud data.
    /// In `.local` mode (the default) the real stack has only the private store and no CloudKit options either:
    /// the same file, no sync. The mode is already resolved (see `StorageMode.resolve`).
    init(inMemory: Bool = false, storageMode: StorageMode = .local) {
        self.storageMode = inMemory ? .local : storageMode
        let syncs = self.storageMode == .iCloud
        container = NSPersistentCloudKitContainer(name: "Billy")

        let privateDescription = Self.makeDescription(fileName: Self.privateStoreFileName, inMemory: inMemory)
        let sharedDescription = Self.makeDescription(fileName: Self.sharedStoreFileName, inMemory: inMemory)

        if syncs {
            let privateOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.cloudKitContainerIdentifier)
            privateOptions.databaseScope = .private
            privateDescription.cloudKitContainerOptions = privateOptions

            let sharedOptions = NSPersistentCloudKitContainerOptions(containerIdentifier: Self.cloudKitContainerIdentifier)
            sharedOptions.databaseScope = .shared
            sharedDescription.cloudKitContainerOptions = sharedOptions
        }

        // In memory there is a single store: two in-memory stores would both be "/dev/null".
        // The shared store only exists with sync: it holds what other people shared with you through CloudKit.
        container.persistentStoreDescriptions = syncs ? [privateDescription, sharedDescription] : [privateDescription]

        container.loadPersistentStores { description, error in
            if let error {
                // Nothing sensible to do without a store: fail loudly during development.
                fatalError("Unable to load persistent store \(description.url?.lastPathComponent ?? "?"): \(error)")
            }
        }

        let coordinator = container.persistentStoreCoordinator
        privateStore = privateDescription.url.flatMap { coordinator.persistentStore(for: $0) }
        sharedStore = syncs ? sharedDescription.url.flatMap { coordinator.persistentStore(for: $0) } : nil

        // Pull remote (CloudKit) changes into the UI context automatically.
        container.viewContext.automaticallyMergesChangesFromParent = true
        container.viewContext.mergePolicy = NSMergeByPropertyObjectTrumpMergePolicy

        // Every save of this device marks its household as "used now": it is what tells two households apart
        // when iCloud brings an older copy next to the current one (see `HouseholdMaintenance`).
        activityObserver = NotificationCenter.default.addObserver(
            forName: .NSManagedObjectContextWillSave, object: container.viewContext, queue: nil
        ) { notification in
            guard let context = notification.object as? NSManagedObjectContext else { return }
            // The notification is posted on the context's own queue (the main one for the view context).
            MainActor.assumeIsolated { HouseholdActivity.stamp(context) }
        }
    }

    deinit {
        if let activityObserver { NotificationCenter.default.removeObserver(activityObserver) }
    }

    private var activityObserver: NSObjectProtocol?

    private static func makeDescription(fileName: String, inMemory: Bool) -> NSPersistentStoreDescription {
        let url = inMemory
            ? URL(fileURLWithPath: "/dev/null")
            : NSPersistentContainer.defaultDirectoryURL().appendingPathComponent(fileName)
        let description = NSPersistentStoreDescription(url: url)
        // Both are required by CloudKit sync: history tracking and remote change notifications.
        description.setOption(true as NSNumber, forKey: NSPersistentHistoryTrackingKey)
        description.setOption(true as NSNumber, forKey: NSPersistentStoreRemoteChangeNotificationPostOptionKey)
        return description
    }
}
