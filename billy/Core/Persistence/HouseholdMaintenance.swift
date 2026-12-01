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
    static func cleanUp(in context: NSManagedObjectContext) throws -> Bool {
        mergeDuplicateHouseholds(in: context)
        removeDuplicateBookings(in: context)
        guard context.hasChanges else { return false }
        try context.saveOrRollback()
        return true
    }

    // MARK: Households

    /// The household with more content wins (ties: the same order on every device, so two devices that clean
    /// up at the same time agree on the winner). Everything of the others moves into it; people with the same
    /// name become one person.
    static func mergeDuplicateHouseholds(in context: NSManagedObjectContext) {
        guard let households = try? context.fetch(Household.fetchRequest()), households.count > 1 else { return }

        let perStore = Dictionary(grouping: households) { household in
            household.objectID.persistentStore.map(ObjectIdentifier.init)
        }
        for group in perStore.values where group.count > 1 {
            let ranked = group.sorted { lhs, rhs in
                if lhs.contentSize != rhs.contentSize { return lhs.contentSize > rhs.contentSize }
                return lhs.objectID.uriRepresentation().absoluteString < rhs.objectID.uriRepresentation().absoluteString
            }
            guard let winner = ranked.first else { continue }
            for loser in ranked.dropFirst() {
                absorb(loser, into: winner, in: context)
            }
            mergeSamePeople(in: winner, context: context)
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

    /// Two people with the same name in one household are the same person who did the first launch twice.
    private static func mergeSamePeople(in household: Household, context: NSManagedObjectContext) {
        let people = ((household.people as? Set<Person>) ?? []).sorted {
            $0.objectID.uriRepresentation().absoluteString < $1.objectID.uriRepresentation().absoluteString
        }
        let byName = Dictionary(grouping: people) { ($0.name ?? "").lowercased() }
        for group in byName.values where group.count > 1 {
            guard let keeper = group.first else { continue }
            for duplicate in group.dropFirst() {
                ((duplicate.movements as? Set<Movement>) ?? []).forEach { $0.author = keeper }
                // The photo was chosen on one of the two launches: don't lose it with the duplicate.
                if keeper.photoData == nil { keeper.photoData = duplicate.photoData }
                context.delete(duplicate)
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

private extension Household {
    /// How much is in it: decides which of two households survives a merge.
    var contentSize: Int {
        (accounts?.count ?? 0) + (movements?.count ?? 0) + (people?.count ?? 0) + (recurringRules?.count ?? 0)
    }
}
