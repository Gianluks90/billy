//
//  ICloudStatusTests.swift
//  billyTests
//

import CloudKit
import Testing
@testable import billy

struct ICloudStatusTests {

    @Test func everyAccountStatusIsMapped() {
        #expect(ICloudStatus(.available) == .available)
        #expect(ICloudStatus(.noAccount) == .noAccount)
        #expect(ICloudStatus(.restricted) == .restricted)
        #expect(ICloudStatus(.temporarilyUnavailable) == .temporarilyUnavailable)
        #expect(ICloudStatus(.couldNotDetermine) == .unknown)
    }

    @Test func onlyAvailableIsAvailable() {
        #expect(ICloudStatus.available.isAvailable)
        let others: [ICloudStatus] = [.checking, .noAccount, .restricted, .temporarilyUnavailable, .unknown]
        #expect(others.allSatisfy { !$0.isAvailable })
    }
}
