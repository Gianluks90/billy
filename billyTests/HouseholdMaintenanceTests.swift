//
//  HouseholdMaintenanceTests.swift
//  billyTests
//

import CoreData
import Foundation
import Testing
@testable import billy

/// What sync can leave behind when two devices write before seeing each other, and how it is cleaned up.
@MainActor
struct HouseholdMaintenanceTests {
    /// An empty in-memory store of its own (the sample data would get in the way). It reuses the app's model
    /// instance: loading the model a second time makes Core Data abort ("multiple entities claim a class").
    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    /// A household as the first launch makes it: a person and an account with one movement.
    @discardableResult
    private func makeHousehold(
        _ context: NSManagedObjectContext, person: String = "Gian", movements: Int = 1
    ) -> Household {
        let household = Household(context: context)
        household.name = "Casa di \(person)"
        let who = Person(context: context)
        who.name = person
        who.household = household
        let account = Account(context: context)
        account.name = "Conto"
        account.household = household
        for index in 0..<movements {
            let movement = Movement(context: context)
            movement.date = Date(timeIntervalSince1970: 1_700_000_000 + Double(index) * 86_400)
            movement.amountCents = 1_000
            movement.account = account
            movement.author = who
            movement.household = household
        }
        return household
    }

    @Test func twoPersonalHouseholdsBecomeOneAndTheMoneyIsNotCountedTwice() throws {
        let context = try makeContext()
        makeHousehold(context, movements: 3)
        makeHousehold(context, movements: 1)
        try context.save()

        #expect(try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil))

        let households = try context.fetch(Household.fetchRequest())
        let household = try #require(households.first)
        #expect(households.count == 1)
        // Only what the surviving household had: nothing of the other one is added on top.
        #expect(household.movements?.count == 3)
        #expect(household.accounts?.count == 1)
        #expect(try context.fetch(Account.fetchRequest()).count == 1)
    }

    @Test func theMostRecentlyUsedHouseholdSurvives() throws {
        let context = try makeContext()
        let old = makeHousehold(context, movements: 5)
        let recent = makeHousehold(context, person: "Gian", movements: 1)
        // The small one was edited just now (a balance corrected): that makes it the up-to-date one.
        recent.modifiedAt = Date(timeIntervalSince1970: 1_800_000_000)
        try context.save()
        let recentID = recent.objectID

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        let survivor = try #require(try context.fetch(Household.fetchRequest()).first)
        #expect(survivor.objectID == recentID)
        #expect(old.isDeleted || old.managedObjectContext == nil)
    }

    @Test func withoutAMarkTheLatestMovementDecides() throws {
        let context = try makeContext()
        let small = makeHousehold(context, movements: 1)
        let big = makeHousehold(context, movements: 5) // its last movement is the newest
        try context.save()
        let bigID = big.objectID

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        let survivor = try #require(try context.fetch(Household.fetchRequest()).first)
        #expect(survivor.objectID == bigID)
        #expect(small.isDeleted || small.managedObjectContext == nil)
    }

    @Test func aFutureMovementDoesNotMakeAHouseholdMoreRecent() throws {
        let context = try makeContext()
        let used = makeHousehold(context, movements: 1)
        used.modifiedAt = Date(timeIntervalSince1970: 1_750_000_000)
        let planned = makeHousehold(context, movements: 1)
        // A movement planned far in the future, in an older household.
        let movement = try #require((planned.movements as? Set<Movement>)?.first)
        movement.date = Date(timeIntervalSince1970: 4_000_000_000)
        try context.save()
        let usedID = used.objectID

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil, now: Date(timeIntervalSince1970: 1_760_000_000))

        #expect(try #require(try context.fetch(Household.fetchRequest()).first).objectID == usedID)
    }

    @Test func whatIsDiscardedIsKeptAsABackupFile() throws {
        let context = try makeContext()
        makeHousehold(context, person: "Gian", movements: 5)
        let old = makeHousehold(context, person: "Gian", movements: 1)
        old.accounts?.forEach { ($0 as? Account)?.name = "Conto vecchio" }
        try context.save()

        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("billy-recovered-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: folder) }

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: folder)

        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        #expect(files.count == 1)
        let data = try Data(contentsOf: try #require(files.first))
        // It is a normal backup: it can be read back (and restored) from the settings.
        #expect(try DataBackup.inspect(data).accounts == 1)
        #expect(String(decoding: data, as: UTF8.self).contains("Conto vecchio"))
    }

    @Test func theCommonAccountIsNeverThrownAway() throws {
        let context = try makeContext()
        let first = makeHousehold(context, person: "Gian", movements: 2)
        let second = makeHousehold(context, person: "Marta", movements: 1)
        first.kind = .common
        second.kind = .common
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        let households = try context.fetch(Household.fetchRequest())
        #expect(households.count == 1)
        // Both people's movements are still there.
        #expect(households.first?.movements?.count == 3)
    }

    @Test func theSameFirstLaunchTwiceLeavesOnePerson() throws {
        let context = try makeContext()
        makeHousehold(context, person: "Gian")
        makeHousehold(context, person: "gian")
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        let household = try #require(try context.fetch(Household.fetchRequest()).first)
        #expect(try context.fetch(Household.fetchRequest()).count == 1)
        #expect(household.people?.count == 1)
        let person = try #require(household.sortedPeople.first)
        let authors = ((household.movements as? Set<Movement>) ?? []).compactMap(\.author)
        #expect(authors.allSatisfy { $0 == person })
    }

    @Test func savingMarksTheHouseholdAsUsedNow() throws {
        let context = try makeContext()
        let household = makeHousehold(context)
        try context.save()
        #expect(household.modifiedAt == nil)

        // The stamp is put by the app's stack on every save; here it is applied directly.
        let account = try #require(household.sortedAccounts.first)
        account.name = "Rinominato"
        let now = Date(timeIntervalSince1970: 1_800_000_000)
        HouseholdActivity.stamp(context, now: now)

        #expect(household.modifiedAt == now)
    }

    @Test func differentPeopleStayDifferent() throws {
        let context = try makeContext()
        let household = makeHousehold(context, person: "Gian")
        let marta = Person(context: context)
        marta.name = "Marta"
        marta.household = household
        makeHousehold(context, person: "Marta")
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        let merged = try #require(try context.fetch(Household.fetchRequest()).first)
        #expect(Set(merged.sortedPeople.map { $0.name ?? "" }) == ["Gian", "Marta"])
    }

    @Test func aSingleHouseholdIsLeftAlone() throws {
        let context = try makeContext()
        makeHousehold(context)
        try context.save()

        #expect(try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil) == false)
        #expect(try context.fetch(Household.fetchRequest()).count == 1)
    }

    @Test func aPaymentWrittenTwiceIsKeptOnce() throws {
        let context = try makeContext()
        let household = makeHousehold(context, movements: 0)
        let account = try #require(household.sortedAccounts.first)
        let rule = RecurringRule(context: context)
        rule.name = "Affitto"
        rule.household = household
        rule.account = account

        let due = Date(timeIntervalSince1970: 1_700_000_000)
        func book(at date: Date, rule: RecurringRule?) {
            let movement = Movement(context: context)
            movement.date = date
            movement.amountCents = 78_000
            movement.account = account
            movement.household = household
            movement.recurringRule = rule
        }
        book(at: due, rule: rule)
        book(at: due, rule: rule) // the double from the other device
        book(at: due.addingTimeInterval(86_400 * 30), rule: rule) // the next month: a different payment
        book(at: due, rule: nil) // typed by hand: never touched
        book(at: due, rule: nil)
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        #expect(household.movements?.count == 4)
        #expect(rule.movements?.count == 2)
    }
}
