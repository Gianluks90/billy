//
//  StorageAndPlanTests.swift
//  billyTests
//

import Foundation
import Testing
@testable import billy

/// A throwaway `UserDefaults`, so the tests never touch the real settings.
private func scratchDefaults() -> UserDefaults {
    let name = "billy.tests.\(UUID().uuidString)"
    let defaults = UserDefaults(suiteName: name) ?? .standard
    defaults.removePersistentDomain(forName: name)
    return defaults
}

struct StorageModeTests {

    @Test func theDefaultIsLocal() {
        #expect(StorageSettings(defaults: scratchDefaults()).requestedMode == .local)
    }

    @Test func theChoiceIsSavedAndLoadedBack() {
        let defaults = scratchDefaults()
        StorageSettings(defaults: defaults).requestedMode = .iCloud
        #expect(StorageSettings(defaults: defaults).requestedMode == .iCloud)
        StorageSettings(defaults: defaults).requestedMode = .local
        #expect(StorageSettings(defaults: defaults).requestedMode == .local)
    }

    @Test func anUnknownSavedValueFallsBackToLocal() {
        let defaults = scratchDefaults()
        defaults.set("something-from-the-future", forKey: StorageSettings.key)
        #expect(StorageSettings(defaults: defaults).requestedMode == .local)
    }

    @Test func iCloudNeedsBothTheChoiceAndPlus() {
        #expect(StorageMode.resolve(requested: .iCloud, syncUnlocked: true) == .iCloud)
        // Chosen but not paid (or Plus ended): back to local, the data stays.
        #expect(StorageMode.resolve(requested: .iCloud, syncUnlocked: false) == .local)
        // Paid but not chosen: local, the sync is never switched on by itself.
        #expect(StorageMode.resolve(requested: .local, syncUnlocked: true) == .local)
        #expect(StorageMode.resolve(requested: .local, syncUnlocked: false) == .local)
    }
}

struct EntitlementTests {

    @Test func theFreePlanUnlocksNothingThatNeedsPlus() {
        let store = EntitlementStore()
        #expect(store.plan == .free)
        #expect(PlusFeature.allCases.allSatisfy { !store.isUnlocked($0) })
    }

    @Test func plusUnlocksEveryPlusFeature() {
        let store = EntitlementStore()
        store.applyPurchases(.plus)
        #expect(PlusFeature.allCases.allSatisfy { store.isUnlocked($0) })
    }

    @Test func theLastKnownPlanIsSavedAndLoadedBack() {
        // So the next launch knows, offline and before StoreKit answers, whether iCloud may be switched on.
        let defaults = scratchDefaults()
        EntitlementStore(defaults: defaults).applyPurchases(.plus)
        #expect(EntitlementStore(defaults: defaults).plan == .plus)
    }

    @Test func aStoreWithoutDefaultsDoesNotPersist() {
        let defaults = scratchDefaults()
        EntitlementStore().applyPurchases(.plus)
        #expect(EntitlementStore(defaults: defaults).plan == .free)
    }

    @Test func storeKitHasTheLastWord() {
        // A refund or an expired subscription takes Plus away, even if the cache said Plus.
        let defaults = scratchDefaults()
        let store = EntitlementStore(defaults: defaults)
        store.applyPurchases(.plus)
        store.applyPurchases(.free)
        #expect(store.plan == .free)
        #expect(EntitlementStore(defaults: defaults).plan == .free)
    }

    #if DEBUG
    @Test func theDebugSwitchUnlocksPlusAndDoesNotTouchThePurchases() {
        let store = EntitlementStore()
        store.setDebugPlan(.plus)
        #expect(store.plan == .plus)
        #expect(store.purchasedPlan == .free)
        // StoreKit saying "nothing bought" must not switch the debug override off.
        store.applyPurchases(.free)
        #expect(store.plan == .plus)
    }
    #endif
}

struct PlusProductsTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)
    private let day: TimeInterval = 86_400

    private func record(
        _ productID: String, revoked: Bool = false, expiresInDays: Double? = nil
    ) -> PurchaseRecord {
        PurchaseRecord(
            productID: productID,
            revocationDate: revoked ? now.addingTimeInterval(-day) : nil,
            expirationDate: expiresInDays.map { now.addingTimeInterval($0 * day) }
        )
    }

    @Test func nothingBoughtMeansFree() {
        #expect(PlusProducts.plan(from: [], now: now) == .free)
    }

    @Test func theOneTimePurchaseGivesPlus() {
        #expect(PlusProducts.plan(from: [record(PlusProducts.lifetime)], now: now) == .plus)
    }

    @Test func aRunningSubscriptionGivesPlus() {
        #expect(PlusProducts.plan(from: [record(PlusProducts.monthly, expiresInDays: 12)], now: now) == .plus)
    }

    @Test func anExpiredSubscriptionGivesNothing() {
        #expect(PlusProducts.plan(from: [record(PlusProducts.monthly, expiresInDays: -1)], now: now) == .free)
        // Expiring exactly now counts as over.
        #expect(PlusProducts.plan(from: [record(PlusProducts.monthly, expiresInDays: 0)], now: now) == .free)
    }

    @Test func aRefundedPurchaseGivesNothing() {
        #expect(PlusProducts.plan(from: [record(PlusProducts.lifetime, revoked: true)], now: now) == .free)
        #expect(PlusProducts.plan(from: [record(PlusProducts.monthly, revoked: true, expiresInDays: 20)], now: now) == .free)
    }

    @Test func oneGoodPurchaseIsEnoughEvenNextToABadOne() {
        // Refunded the subscription but bought the lifetime one: still Plus.
        let records = [
            record(PlusProducts.monthly, revoked: true, expiresInDays: 20),
            record(PlusProducts.lifetime),
        ]
        #expect(PlusProducts.plan(from: records, now: now) == .plus)
    }

    @Test func anUnknownProductGrantsNothing() {
        #expect(PlusProducts.plan(from: [record("com.example.something.else")], now: now) == .free)
    }

    @Test func bothProductsAreListedForTheStore() {
        #expect(PlusProducts.all == [PlusProducts.monthly, PlusProducts.lifetime])
        #expect(Set(PlusProducts.all).count == 2)
    }
}
