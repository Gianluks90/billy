//
//  PersistenceModelTests.swift
//  billyTests
//

import CoreData
import Testing
@testable import billy

/// Guards the CloudKit rules from CLAUDE.md so a future model edit can't silently break sync.
@MainActor
struct PersistenceModelTests {
    private let expectedEntities: Set<String> = [
        "Household", "Person", "Account", "Transaction", "Subcategory",
        "RecurringRule", "Goal", "WishlistItem", "ExaggerationRule"
    ]

    private var model: NSManagedObjectModel {
        PersistenceController.preview.container.managedObjectModel
    }

    @Test func modelContainsAllEntities() {
        #expect(Set(model.entitiesByName.keys) == expectedEntities)
    }

    @Test func attributesAreOptionalOrHaveDefaults() {
        for entity in model.entities {
            for attribute in entity.properties.compactMap({ $0 as? NSAttributeDescription }) {
                #expect(attribute.isOptional || attribute.defaultValue != nil,
                        "\(entity.name ?? "?").\(attribute.name) needs to be optional or have a default")
            }
        }
    }

    @Test func relationshipsAreOptionalWithInverseAndNoDeny() {
        for entity in model.entities {
            for relationship in entity.properties.compactMap({ $0 as? NSRelationshipDescription }) {
                let name = "\(entity.name ?? "?").\(relationship.name)"
                #expect(relationship.isOptional, "\(name) must be optional")
                #expect(relationship.inverseRelationship != nil, "\(name) needs an inverse")
                #expect(relationship.deleteRule != .denyDeleteRule, "\(name) must not use Deny")
            }
        }
    }

    @Test func entitiesHaveNoUniquenessConstraints() {
        for entity in model.entities {
            #expect(entity.uniquenessConstraints.isEmpty, "\(entity.name ?? "?") has uniqueness constraints")
        }
    }

    @Test func previewStoreNeverTouchesCloudKit() {
        let descriptions = PersistenceController.preview.container.persistentStoreDescriptions
        #expect(!descriptions.isEmpty)
        #expect(descriptions.allSatisfy { $0.cloudKitContainerOptions == nil })
        #expect(descriptions.allSatisfy { $0.url?.path == "/dev/null" })
    }

    @Test func previewDataIsPopulated() throws {
        let context = PersistenceController.preview.viewContext
        let households = try context.fetch(Household.fetchRequest())
        #expect(households.count == 1)

        let household = try #require(households.first)
        #expect(household.accounts?.count == 4)
        #expect(household.people?.count == 2)
        #expect((household.transactions?.count ?? 0) > 0)
        #expect(household.goals?.count == 1)
        #expect(household.wishlistItems?.count == 2)
        #expect(household.exaggerationRules?.count == 1)
        #expect(household.recurringRules?.count == 3)
        #expect(household.subcategories?.count == 3)
    }

    @Test func typedAccessorsRoundTrip() throws {
        let context = PersistenceController.preview.viewContext
        let account = Account(context: context)
        account.kind = .savings
        account.initialBalance = Money(cents: 4_200, currencyCode: "USD")
        #expect(account.kindRaw == "savings")
        #expect(account.kind == .savings)
        #expect(account.initialBalance == Money(cents: 4_200, currencyCode: "USD"))
        context.delete(account)
    }
}
