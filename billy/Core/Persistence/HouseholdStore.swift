//
//  HouseholdStore.swift
//  billy
//

import CoreData

extension Household {
    /// True when this household came from somebody else's share (it lives in the CloudKit shared store).
    var isInSharedStore: Bool {
        objectID.persistentStore?.url?.lastPathComponent == PersistenceController.sharedStoreFileName
    }

    /// People of the household, in a stable order (by name).
    var sortedPeople: [Person] {
        ((people as? Set<Person>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
    }

    /// Accounts of the household, in a stable order (by name).
    var sortedAccounts: [Account] {
        ((accounts as? Set<Account>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
    }

    /// Who is using the app. In the common household it is the person linked to this iCloud account
    /// (`userRecordID`, see `CurrentUser`); everywhere else (and until the account is known) it is the first
    /// person by name: a personal household has just one.
    var currentPerson: Person? {
        if let userID = CurrentUser.recordName,
           let me = sortedPeople.first(where: { $0.userRecordID == userID }) {
            return me
        }
        return sortedPeople.first
    }

    /// Currency new accounts start with: the one of the first account, or euro.
    var baseCurrencyCode: String {
        sortedAccounts.first?.currencyCode ?? Money.defaultCurrencyCode
    }
}

/// Which household a fetch is about. Every screen of the personal side (Home, charts, forecast, goals...) must
/// leave the common household out, or its accounts would end up in the totals.
extension NSPredicate {
    /// Households that are NOT the common one (the entity itself).
    static let personalHouseholds = NSPredicate(format: "NOT (kindRaw == %@)", HouseholdKind.common.rawValue)

    /// Objects (accounts, movements, rules...) that do not belong to the common household.
    /// An object with no household counts as personal.
    static let inPersonalHousehold = NSPredicate(format: "NOT (household.kindRaw == %@)", HouseholdKind.common.rawValue)

    /// Objects of one given household.
    static func inHousehold(_ household: Household) -> NSPredicate {
        NSPredicate(format: "household == %@", household)
    }
}

extension NSManagedObjectContext {
    /// The personal household of the app. There is one per user (a second one only appears if two devices create
    /// it before syncing); `HouseholdMaintenance` merges them when the sync brings the second one in.
    /// The common household is never returned here: see `commonHousehold()`.
    func currentHousehold() throws -> Household? {
        let request = Household.fetchRequest()
        request.predicate = .personalHouseholds
        request.fetchLimit = 1
        return try fetch(request).first
    }

    /// The household shared with another person, if there is one: either the one we created and shared (private
    /// store) or the one somebody shared with us (shared store).
    func commonHousehold() throws -> Household? {
        let request = Household.fetchRequest()
        request.predicate = NSPredicate(format: "kindRaw == %@", HouseholdKind.common.rawValue)
        let all = try fetch(request)
        // At most one is expected; if two ever exist (the invitation of somebody else arrived while we had
        // our own), the one that is not ours wins: it is where the other person writes.
        return all.first(where: \.isInSharedStore) ?? all.first
    }

    /// Saves pending changes; if the save fails, throws away the changes so the context never keeps
    /// half-valid data around, and rethrows.
    func saveOrRollback() throws {
        guard hasChanges else { return }
        placeNewObjectsInTheirHouseholdStore()
        do {
            try save()
        } catch {
            rollback()
            throw error
        }
    }
}

extension NSManagedObjectContext {
    /// With two stores (private and shared) a new object must end up in the store of the household it belongs to:
    /// a movement written in a household somebody shared with us has to go to the shared store, or the save fails
    /// ("relationship between objects in different stores"). With a single store this does nothing.
    func placeNewObjectsInTheirHouseholdStore() {
        guard (persistentStoreCoordinator?.persistentStores.count ?? 0) > 1 else { return }
        for object in insertedObjects where object.entity.relationshipsByName["household"] != nil {
            guard let household = object.value(forKey: "household") as? Household,
                  let store = household.objectID.persistentStore,
                  object.objectID.persistentStore !== store else { continue }
            assign(object, to: store)
        }
    }
}

/// First-run setup.
enum HouseholdSetup {
    /// Creates the household and the user's person. Does nothing and returns the existing household if there is one.
    @discardableResult
    static func createIfNeeded(
        userName: String,
        colorHex: String,
        photoData: Data? = nil,
        in context: NSManagedObjectContext
    ) throws -> Household {
        if let existing = try context.currentHousehold() { return existing }

        let name = userName.trimmingCharacters(in: .whitespacesAndNewlines)
        let household = Household(context: context)
        household.name = name.isEmpty ? "Casa" : "Casa di \(name)"

        let person = Person(context: context)
        person.name = name
        person.initial = name.first.map { String($0).uppercased() } ?? ""
        person.colorHex = colorHex
        person.photoData = photoData
        person.household = household

        try context.saveOrRollback()
        return household
    }
}
