//
//  CommonAccountTests.swift
//  billyTests
//

import CoreData
import Foundation
import Testing
@testable import billy

/// The personal household and the common one live side by side: neither must leak into the other.
/// (The sharing itself, with CloudKit, can only be tried on two devices with two iCloud accounts.)
@MainActor
struct CommonAccountTests {
    /// An empty in-memory store of its own; reuses the app's model (loading it twice aborts Core Data).
    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    @discardableResult
    private func addAccount(_ name: String, to household: Household, in context: NSManagedObjectContext) -> Account {
        let account = Account(context: context)
        account.name = name
        account.household = household
        return account
    }

    private func makePair(_ context: NSManagedObjectContext) throws -> (personal: Household, common: Household) {
        let personal = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        addAccount("Conto mio", to: personal, in: context)
        let common = try CommonAccount.createIfNeeded(in: context, privateStore: nil)
        addAccount("Conto di casa", to: common, in: context)
        try context.save()
        return (personal, common)
    }

    @Test func currentHouseholdIsAlwaysThePersonalOne() throws {
        let context = try makeContext()
        let (personal, common) = try makePair(context)

        #expect(try context.currentHousehold() == personal)
        #expect(try context.commonHousehold() == common)
        #expect(common.isCommon)
        #expect(!personal.isCommon)
    }

    @Test func personalFetchesLeaveTheCommonAccountOut() throws {
        let context = try makeContext()
        _ = try makePair(context)

        let request = Account.fetchRequest()
        request.predicate = .inPersonalHousehold
        let names = try context.fetch(request).compactMap(\.name)
        #expect(names == ["Conto mio"])

        let households = Household.fetchRequest()
        households.predicate = .personalHouseholds
        #expect(try context.fetch(households).count == 1)
    }

    @Test func theCreatorIsInTheCommonAccountWithTheirIdentity() throws {
        let context = try makeContext()
        let (_, common) = try makePair(context)

        let person = try #require(common.sortedPeople.first)
        #expect(common.sortedPeople.count == 1)
        #expect(person.name == "Gian")
        #expect(person.colorHex == "4B2FF0")
    }

    @Test func creatingTwiceGivesTheSameAccount() throws {
        let context = try makeContext()
        let (_, common) = try makePair(context)

        let again = try CommonAccount.createIfNeeded(in: context, privateStore: nil)
        #expect(again == common)
        #expect(try context.fetch(Household.fetchRequest()).count == 2)
    }

    @Test func maintenanceDoesNotMergePersonalAndCommon() throws {
        let context = try makeContext()
        _ = try makePair(context)

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        #expect(try context.fetch(Household.fetchRequest()).count == 2)
        #expect(try context.currentHousehold() != nil)
        #expect(try context.commonHousehold() != nil)
    }

    @Test func backupAndImportLeaveTheCommonAccountAlone() throws {
        let context = try makeContext()
        let (_, common) = try makePair(context)

        // The export is only the personal data.
        let data = try DataBackup.exportJSON(from: context)
        let text = String(decoding: data, as: UTF8.self)
        #expect(text.contains("Conto mio"))
        #expect(!text.contains("Conto di casa"))

        // Importing replaces the personal data, not the account shared with somebody else.
        try DataBackup.importJSON(data, into: context)
        #expect(try context.commonHousehold() == common)
        #expect(common.sortedAccounts.map(\.name) == ["Conto di casa"])
        let personal = try #require(try context.currentHousehold())
        #expect(personal.sortedAccounts.map(\.name) == ["Conto mio"])
    }

    @Test func personInTheCommonAccountIsMeByRecordName() throws {
        let context = try makeContext()
        let (_, common) = try makePair(context)
        let other = Person(context: context)
        other.name = "Anna"
        other.userRecordID = "anna-record"
        other.household = common
        let me = try #require(common.sortedPeople.first { $0.name == "Gian" })
        me.userRecordID = "gian-record"
        try context.save()

        let saved = CurrentUser.recordName
        defer { CurrentUser.recordName = saved }

        CurrentUser.recordName = "anna-record"
        #expect(common.currentPerson == other)
        CurrentUser.recordName = "gian-record"
        #expect(common.currentPerson == me)
    }

    @Test func otherNamesSkipsMe() throws {
        let context = try makeContext()
        let (_, common) = try makePair(context)
        let me = try #require(common.sortedPeople.first)
        me.userRecordID = "gian-record"
        let other = Person(context: context)
        other.name = "Anna"
        other.userRecordID = "anna-record"
        other.household = common
        try context.save()

        let saved = CurrentUser.recordName
        defer { CurrentUser.recordName = saved }
        CurrentUser.recordName = "gian-record"

        #expect(CommonAccount.otherNames(in: common) == ["Anna"])
    }

    // MARK: The same person written twice

    private func addPerson(_ name: String, id: String?, to household: Household, in context: NSManagedObjectContext) -> Person {
        let person = Person(context: context)
        person.name = name
        person.initial = String(name.prefix(1))
        person.userRecordID = id
        person.household = household
        return person
    }

    @Test func aDuplicateOfMeWithoutAnAccountJoinsTheOneWithIt() throws {
        // The creator is written before the account is known: no record name yet.
        let saved = CurrentUser.recordName
        defer { CurrentUser.recordName = saved }
        CurrentUser.recordName = nil

        let context = try makeContext()
        let (_, common) = try makePair(context)
        // The creator (no account when written) and a second copy added later, with the account.
        let first = try #require(common.sortedPeople.first)
        let second = addPerson("Gian", id: "gian-record", to: common, in: context)
        let account = try #require(common.sortedAccounts.first)
        let movement = Movement(context: context)
        movement.account = account
        movement.household = common
        movement.author = first
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        #expect(common.sortedPeople.count == 1)
        let kept = try #require(common.sortedPeople.first)
        #expect(kept.userRecordID == "gian-record")
        #expect(kept == second)
        #expect(movement.author == kept)
    }

    @Test func twoRealPeopleWithTheSameNameAreNeverMerged() throws {
        let context = try makeContext()
        let (_, common) = try makePair(context)
        common.sortedPeople.forEach { $0.userRecordID = "gian-record" }
        _ = addPerson("Gian", id: "other-gian-record", to: common, in: context)
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        #expect(common.sortedPeople.count == 2)
    }

    @Test func thePersonalHouseholdKeepsOnePersonAndItsTotalsAreNotDoubled() throws {
        let context = try makeContext()
        let (personal, _) = try makePair(context)
        let account = try #require(personal.sortedAccounts.first)
        account.initialBalanceCents = 100_000
        // A second "Gian" in the same household (what a double first launch leaves behind).
        _ = addPerson("Gian", id: nil, to: personal, in: context)
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        #expect(personal.sortedPeople.count == 1)
        #expect(HomeSnapshot(household: personal).total == Money(cents: 100_000))
        #expect(HomeSnapshot(household: personal).people.count == 1)
    }
}
