//
//  HouseholdMaintenance.swift
//  billy
//

import CoreData

/// Cleans up the doubles that CloudKit sync can create when two devices write the same thing before they have
/// seen each other: two households (both did the first launch) and two copies of an automatic payment.
///
/// Nothing is merged ACROSS stores: a household that somebody shared with you lives in the shared store and
/// is a different graph, never to be mixed into your own.
enum HouseholdMaintenance {
    /// Merges households of the same store into one, then removes doubled automatic payments.
    /// Returns true if something changed (and was saved).
    @discardableResult
    static func cleanUp(
        in context: NSManagedObjectContext, archiveDirectory: URL? = defaultArchiveDirectory, now: Date = .now
    ) throws -> Bool {
        mergeDuplicateHouseholds(in: context, archiveDirectory: archiveDirectory, now: now)
        mergeDuplicatePeopleInEveryHousehold(in: context)
        removeDuplicateBookings(in: context)
        guard context.hasChanges else { return false }
        try context.saveOrRollback()
        return true
    }

    // MARK: Households

    /// Where a copy of a discarded household is kept (Application Support/Billy/Recovered).
    static var defaultArchiveDirectory: URL? {
        try? FileManager.default
            .url(for: .applicationSupportDirectory, in: .userDomainMask, appropriateFor: nil, create: true)
            .appendingPathComponent("Billy", isDirectory: true)
            .appendingPathComponent("Recovered", isDirectory: true)
    }

    /// Two households of the same store and kind are one too many.
    ///
    /// - PERSONAL ones (the usual cause: iCloud was switched on and brought in older data next to the data of this
    ///   device): ONE is the source of truth, the one that was used last (`lastActivity`; on a tie the one with more
    ///   content, then a fixed order the same on every device). The others are NOT merged into it, or the money would
    ///   be counted twice: they are discarded, after a copy of each is saved as a backup file in `archiveDirectory`.
    /// - The COMMON account is shared by two people: nothing of it may be thrown away, so there the content of the
    ///   others moves into the winner (as before).
    static func mergeDuplicateHouseholds(
        in context: NSManagedObjectContext, archiveDirectory: URL? = defaultArchiveDirectory, now: Date = .now
    ) {
        guard let households = try? context.fetch(Household.fetchRequest()), households.count > 1 else { return }

        // Same store AND same kind: the personal and the common household sit side by side in the private store
        // and must never be merged into each other.
        struct Group: Hashable {
            let store: ObjectIdentifier?
            let kind: HouseholdKind
        }
        let perStore = Dictionary(grouping: households) { household in
            Group(store: household.objectID.persistentStore.map(ObjectIdentifier.init), kind: household.kind)
        }
        for (group, members) in perStore where members.count > 1 {
            let ranked = members.sorted { lhs, rhs in
                let (left, right) = (lhs.lastActivity(now: now), rhs.lastActivity(now: now))
                if left != right { return left > right }
                if lhs.contentSize != rhs.contentSize { return lhs.contentSize > rhs.contentSize }
                return lhs.objectID.uriRepresentation().absoluteString < rhs.objectID.uriRepresentation().absoluteString
            }
            guard let winner = ranked.first else { continue }
            for loser in ranked.dropFirst() {
                if group.kind == .personal {
                    archive(loser, in: archiveDirectory, now: now)
                    keepPhotos(of: loser, in: winner)
                    context.delete(loser)
                } else {
                    absorb(loser, into: winner, in: context)
                }
            }
            mergeSamePeople(in: winner, context: context)
        }
    }

    /// Keeps a copy of what is about to be discarded, so nothing is lost for good: it can be restored from the
    /// Settings (Copia di sicurezza > import). Failing to write it does not stop the cleanup: the winner is the
    /// most recent data, and a loop of "cannot clean up" is worse.
    private static func archive(_ household: Household, in directory: URL?, now: Date) {
        guard let directory,
              let data = try? DataBackup.exportJSON(of: household, now: now) else { return }
        try? FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let stamp = Int(now.timeIntervalSince1970)
        let name = "household-\(stamp)-\(UUID().uuidString.prefix(6)).json"
        try? data.write(to: directory.appendingPathComponent(name), options: .atomic)
    }

    /// The one thing worth carrying over from a discarded household: a profile photo the surviving person lacks.
    private static func keepPhotos(of loser: Household, in winner: Household) {
        for person in loser.sortedPeople {
            guard let photo = person.photoData,
                  let match = winner.sortedPeople.first(where: { ($0.name ?? "").lowercased() == (person.name ?? "").lowercased() }),
                  match.photoData == nil else { continue }
            match.photoData = photo
        }
    }

    private static func absorb(_ loser: Household, into winner: Household, in context: NSManagedObjectContext) {
        ((loser.accounts as? Set<Account>) ?? []).forEach { $0.household = winner }
        ((loser.movements as? Set<Movement>) ?? []).forEach { $0.household = winner }
        ((loser.people as? Set<Person>) ?? []).forEach { $0.household = winner }
        ((loser.subcategories as? Set<Subcategory>) ?? []).forEach { $0.household = winner }
        ((loser.recurringRules as? Set<RecurringRule>) ?? []).forEach { $0.household = winner }
        ((loser.goals as? Set<Goal>) ?? []).forEach { $0.household = winner }
        ((loser.plannedPurchases as? Set<PlannedPurchase>) ?? []).forEach { $0.household = winner }
        ((loser.wishlistItems as? Set<WishlistItem>) ?? []).forEach { $0.household = winner }
        ((loser.exaggerationRules as? Set<ExaggerationRule>) ?? []).forEach { $0.household = winner }
        context.delete(loser)
    }

    /// The same person written twice (the first launch done twice, or the common account created before the
    /// iCloud account was known) becomes one, in every household.
    static func mergeDuplicatePeopleInEveryHousehold(in context: NSManagedObjectContext) {
        guard let households = try? context.fetch(Household.fetchRequest()) else { return }
        for household in households { mergeSamePeople(in: household, context: context) }
    }

    /// Two people with the same name in one household are the same person, unless they are linked to two
    /// DIFFERENT iCloud accounts (two real people who happen to share a name, in the common account): those are
    /// never merged. A person without an account joins the one that has it; the movements and the photo move over.
    private static func mergeSamePeople(in household: Household, context: NSManagedObjectContext) {
        let people = ((household.people as? Set<Person>) ?? []).sorted { lhs, rhs in
            // The ones that know their account first, then a fixed order (the same on every device).
            if (lhs.userRecordID != nil) != (rhs.userRecordID != nil) { return lhs.userRecordID != nil }
            return lhs.objectID.uriRepresentation().absoluteString < rhs.objectID.uriRepresentation().absoluteString
        }
        let byName = Dictionary(grouping: people) { ($0.name ?? "").lowercased() }
        for group in byName.values where group.count > 1 {
            var keepers: [Person] = []
            for person in group {
                guard let keeper = keepers.first(where: { $0.userRecordID == nil || person.userRecordID == nil || $0.userRecordID == person.userRecordID }) else {
                    keepers.append(person)
                    continue
                }
                ((person.movements as? Set<Movement>) ?? []).forEach { $0.author = keeper }
                // The photo was chosen on one of the two launches: don't lose it with the duplicate.
                if keeper.photoData == nil { keeper.photoData = person.photoData }
                if keeper.userRecordID == nil { keeper.userRecordID = person.userRecordID }
                context.delete(person)
            }
        }
    }

    // MARK: Automatic payments

    /// A payment written down twice by two devices has the same rule and the same date: keep one.
    /// Movements typed by hand are never touched (they have no rule).
    static func removeDuplicateBookings(in context: NSManagedObjectContext) {
        let request = Movement.fetchRequest()
        request.predicate = NSPredicate(format: "recurringRule != nil")
        guard let booked = try? context.fetch(request), booked.count > 1 else { return }

        struct Key: Hashable {
            let rule: NSManagedObjectID?
            let date: Date?
        }
        let groups = Dictionary(grouping: booked) { Key(rule: $0.recurringRule?.objectID, date: $0.date) }
        for group in groups.values where group.count > 1 {
            let ordered = group.sorted {
                $0.objectID.uriRepresentation().absoluteString < $1.objectID.uriRepresentation().absoluteString
            }
            ordered.dropFirst().forEach(context.delete)
        }
    }
}

extension Household {
    /// When the household was last used: the latest of its own `modifiedAt`, its latest movement (up to today, a
    /// planned one in the future says nothing about when the data was touched) and its latest goal deposit.
    /// Decides which of two households is the more up-to-date one.
    func lastActivity(now: Date = .now) -> Date {
        var latest = modifiedAt ?? .distantPast
        for movement in (movements as? Set<Movement>) ?? [] {
            if let date = movement.date, date <= now, date > latest { latest = date }
        }
        for goal in (goals as? Set<Goal>) ?? [] {
            for deposit in (goal.deposits as? Set<GoalDeposit>) ?? [] {
                if let date = deposit.date, date <= now, date > latest { latest = date }
            }
        }
        return latest
    }
}

private extension Household {
    /// How much is in it: decides which of two households survives a merge when they were used the same day.
    var contentSize: Int {
        (accounts?.count ?? 0) + (movements?.count ?? 0) + (people?.count ?? 0) + (recurringRules?.count ?? 0)
    }
}

/// Marks a household as "used just now" every time something of it is saved on this device.
/// The mark (`Household.modifiedAt`) travels with the data through iCloud, so every device can tell which
/// household was touched last.
enum HouseholdActivity {
    static func stamp(_ context: NSManagedObjectContext, now: Date = .now) {
        var touched = Set<Household>()
        for object in context.insertedObjects.union(context.updatedObjects).union(context.deletedObjects) {
            if let household = object as? Household {
                // The mark itself is a change of the household: it must not count as "something happened".
                if !household.isDeleted, !household.changedValues().keys.allSatisfy({ $0 == "modifiedAt" }) || household.isInserted {
                    touched.insert(household)
                }
            } else if object.entity.relationshipsByName["household"] != nil,
                      let household = object.value(forKey: "household") as? Household {
                touched.insert(household)
            } else if let deposit = object as? GoalDeposit, let household = deposit.goal?.household {
                touched.insert(household)
            }
        }
        for household in touched where !household.isDeleted {
            household.modifiedAt = now
        }
    }
}
