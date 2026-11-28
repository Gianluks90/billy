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

    @Test func twoHouseholdsBecomeOne() throws {
        let context = try makeContext()
        makeHousehold(context, movements: 3)
        makeHousehold(context, movements: 1)
        try context.save()

        #expect(try HouseholdMaintenance.cleanUp(in: context))

        let households = try context.fetch(Household.fetchRequest())
        let household = try #require(households.first)
        #expect(households.count == 1)
        #expect(household.movements?.count == 4)
        #expect(household.accounts?.count == 2)
    }

    @Test func theBiggerHouseholdSurvives() throws {
        let context = try makeContext()
        let small = makeHousehold(context, movements: 1)
        let big = makeHousehold(context, movements: 5)
        try context.save()
        let bigID = big.objectID

        try HouseholdMaintenance.cleanUp(in: context)

        let survivor = try #require(try context.fetch(Household.fetchRequest()).first)
        #expect(survivor.objectID == bigID)
        #expect(small.isDeleted || small.managedObjectContext == nil)
    }

    @Test func thePersonWhoLaunchedTwiceIsOnePerson() throws {
        let context = try makeContext()
        makeHousehold(context, person: "Gian")
        makeHousehold(context, person: "gian")
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context)

        let household = try #require(try context.fetch(Household.fetchRequest()).first)
        #expect(household.people?.count == 1)
        let person = try #require(household.sortedPeople.first)
        // Every movement still has its author, the one who stayed.
        let authors = ((household.movements as? Set<Movement>) ?? []).compactMap(\.author)
        #expect(authors.count == 2)
        #expect(authors.allSatisfy { $0 == person })
    }

    @Test func differentPeopleStayDifferent() throws {
        let context = try makeContext()
        let household = makeHousehold(context, person: "Gian")
        let marta = Person(context: context)
        marta.name = "Marta"
        marta.household = household
        makeHousehold(context, person: "Marta")
        try context.save()

        try HouseholdMaintenance.cleanUp(in: context)

        let merged = try #require(try context.fetch(Household.fetchRequest()).first)
        #expect(Set(merged.sortedPeople.map { $0.name ?? "" }) == ["Gian", "Marta"])
    }

    @Test func aSingleHouseholdIsLeftAlone() throws {
        let context = try makeContext()
        makeHousehold(context)
        try context.save()

        #expect(try HouseholdMaintenance.cleanUp(in: context) == false)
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

        try HouseholdMaintenance.cleanUp(in: context)

        #expect(household.movements?.count == 4)
        #expect(rule.movements?.count == 2)
    }
}
