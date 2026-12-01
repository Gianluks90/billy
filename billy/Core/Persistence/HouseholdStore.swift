//
//  HouseholdStore.swift
//  billy
//

import CoreData

extension Household {
    /// People of the household, in a stable order (by name).
    var sortedPeople: [Person] {
        ((people as? Set<Person>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
    }

    /// Accounts of the household, in a stable order (by name).
    var sortedAccounts: [Account] {
        ((accounts as? Set<Account>) ?? []).sorted { ($0.name ?? "") < ($1.name ?? "") }
    }

    /// Who is using the app. TODO(step 6): this will come from the CloudKit user record (`userRecordID`);
    /// until then it is the first person by name.
    var currentPerson: Person? { sortedPeople.first }

    /// Currency new accounts start with: the one of the first account, or euro.
    var baseCurrencyCode: String {
        sortedAccounts.first?.currencyCode ?? Money.defaultCurrencyCode
    }
}

extension NSManagedObjectContext {
    /// The household of the app. There is one per user (a second one only appears if two devices create
    /// it before syncing); `HouseholdMaintenance` merges them when the sync brings the second one in.
    func currentHousehold() throws -> Household? {
        let request = Household.fetchRequest()
        request.fetchLimit = 1
        return try fetch(request).first
    }

    /// Saves pending changes; if the save fails, throws away the changes so the context never keeps
    /// half-valid data around, and rethrows.
    func saveOrRollback() throws {
        guard hasChanges else { return }
        do {
            try save()
        } catch {
            rollback()
            throw error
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
