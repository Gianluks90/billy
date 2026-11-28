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
        store.setPlan(.plus)
        #expect(PlusFeature.allCases.allSatisfy { store.isUnlocked($0) })
    }

    @Test func thePlanIsSavedAndLoadedBack() {
        let defaults = scratchDefaults()
        EntitlementStore(defaults: defaults).setPlan(.plus)
        #expect(EntitlementStore(defaults: defaults).plan == .plus)
    }

    @Test func aStoreWithoutDefaultsDoesNotPersist() {
        let defaults = scratchDefaults()
        EntitlementStore().setPlan(.plus)
        #expect(EntitlementStore(defaults: defaults).plan == .free)
    }
}
