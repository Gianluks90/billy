//
//  CommonAccount.swift
//  billy
//

import CoreData

/// The common account: a SECOND household (kind `common`), the only one that is shared through CloudKit.
/// Everybody keeps their own personal household (salary, Home sentence, goals...) untouched.
///
/// The person who creates it owns the share (it lives in their private store); the person who accepts the
/// invitation sees it in their shared store. Both read and write the same graph: accounts, movements, people.
enum CommonAccount {
    static let defaultName = "Conto in comune"

    /// Creates the common household (and the creator's person in it) if there is none yet.
    /// It is placed in the private store: that is the store the share is made from.
    @discardableResult
    static func createIfNeeded(in context: NSManagedObjectContext, privateStore: NSPersistentStore?) throws -> Household {
        if let existing = try context.commonHousehold() { return existing }

        let household = Household(context: context)
        household.kind = .common
        household.name = defaultName
        if let privateStore { context.assign(household, to: privateStore) }

        let person = Person(context: context)
        copyIdentity(of: try context.currentHousehold()?.currentPerson, into: person, avoiding: [])
        person.userRecordID = CurrentUser.recordName
        person.household = household
        if let privateStore { context.assign(person, to: privateStore) }

        try context.saveOrRollback()
        return household
    }

    /// Makes sure the signed-in person exists inside the household. Whoever accepts an invitation finds a
    /// household with only the other person in it: this adds them (name, color and photo copied from their own
    /// personal household, so they only choose them once). Needs the CloudKit user record name: without it
    /// (offline, no iCloud) nothing is added, to avoid a second copy of the same person later.
    @discardableResult
    static func ensureMyPerson(in household: Household, context: NSManagedObjectContext) async throws -> Person? {
        guard let myID = await CurrentUser.refresh() else { return household.currentPerson }
        if let existing = household.sortedPeople.first(where: { $0.userRecordID == myID }) { return existing }

        // The creator was written down before the account was known (no record name yet): that person is me,
        // not somebody to add a second time. Only in a household I own, never in one somebody shared with me.
        let myName = try context.currentHousehold()?.currentPerson?.name ?? ""
        if !household.isInSharedStore,
           let mine = household.sortedPeople.first(where: { $0.userRecordID == nil && ($0.name ?? "") == myName }) {
            mine.userRecordID = myID
            try context.saveOrRollback()
            return mine
        }

        let person = Person(context: context)
        copyIdentity(
            of: try context.currentHousehold()?.currentPerson,
            into: person,
            avoiding: Set(household.sortedPeople.compactMap(\.colorHex))
        )
        person.userRecordID = myID
        person.household = household
        try context.saveOrRollback()
        return person
    }

    /// The other people of the account, for the subtitle of its entry ("con Anna").
    static func otherNames(in household: Household) -> [String] {
        let me = CurrentUser.recordName
        return household.sortedPeople
            .filter { $0.userRecordID == nil || $0.userRecordID != me }
            .compactMap(\.name)
            .filter { !$0.isEmpty }
    }

    /// Name, initial, color and photo of the personal person. The color changes if the other person already
    /// has it, so the two badges can be told apart.
    private static func copyIdentity(of source: Person?, into person: Person, avoiding taken: Set<String>) {
        person.name = source?.name ?? ""
        person.initial = source?.initial ?? ""
        person.photoData = source?.photoData
        var color = source?.colorHex ?? AccentPreset.violet.hexString
        if taken.contains(color), let free = AccentPreset.allCases.map(\.hexString).first(where: { !taken.contains($0) }) {
            color = free
        }
        person.colorHex = color
    }
}
