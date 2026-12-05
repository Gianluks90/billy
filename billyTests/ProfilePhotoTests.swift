//
//  ProfilePhotoTests.swift
//  billyTests
//

import CoreData
import CoreGraphics
import Foundation
import ImageIO
import Testing
import UniformTypeIdentifiers
@testable import billy

/// A picture of one flat color, encoded as `type` (PNG by default), like the ones a photo picker hands over.
private func picture(width: Int, height: Int, type: UTType = .png, alpha: Bool = false) -> Data {
    let info = alpha ? CGImageAlphaInfo.premultipliedLast.rawValue : CGImageAlphaInfo.noneSkipLast.rawValue
    guard let context = CGContext(
        data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
        space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: info
    ) else { return Data() }
    if !alpha {
        context.setFillColor(CGColor(red: 0.2, green: 0.4, blue: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
    }
    guard let image = context.makeImage() else { return Data() }
    let output = NSMutableData()
    guard let destination = CGImageDestinationCreateWithData(output, type.identifier as CFString, 1, nil) else { return Data() }
    CGImageDestinationAddImage(destination, image, nil)
    CGImageDestinationFinalize(destination)
    return output as Data
}

private func size(of data: Data) -> (width: Int, height: Int)? {
    guard let image = ProfilePhoto.image(from: data) else { return nil }
    return (image.width, image.height)
}

struct ProfilePhotoTests {

    @Test func aBigPhotoBecomesASmallSquare() throws {
        let result = try #require(ProfilePhoto.prepare(picture(width: 3000, height: 2000)))
        let dimensions = try #require(size(of: result))
        #expect(dimensions.width == ProfilePhoto.side)
        #expect(dimensions.height == ProfilePhoto.side)
        #expect(result.count < 100_000) // light enough to travel through iCloud
    }

    @Test func aPortraitPhotoIsCutFromTheCentreToo() throws {
        let result = try #require(ProfilePhoto.prepare(picture(width: 1200, height: 2400)))
        let dimensions = try #require(size(of: result))
        #expect(dimensions.width == dimensions.height)
        #expect(dimensions.width == ProfilePhoto.side)
    }

    @Test func aSmallPhotoIsNeverEnlarged() throws {
        let result = try #require(ProfilePhoto.prepare(picture(width: 100, height: 60)))
        let dimensions = try #require(size(of: result))
        #expect(dimensions.width == 60) // the short side, cut square
        #expect(dimensions.height == 60)
    }

    @Test func theResultIsAJPEG() throws {
        let result = try #require(ProfilePhoto.prepare(picture(width: 800, height: 800, type: .heic)))
        #expect(Array(result.prefix(3)) == [0xFF, 0xD8, 0xFF]) // the start of every JPEG file
    }

    @Test func aTransparentPictureGoesOnWhiteNotBlack() throws {
        let result = try #require(ProfilePhoto.prepare(picture(width: 400, height: 400, alpha: true)))
        let image = try #require(ProfilePhoto.image(from: result))
        guard let context = CGContext(
            data: nil, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
            space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ), let pixels = context.data?.assumingMemoryBound(to: UInt8.self) else {
            Issue.record("no pixel context")
            return
        }
        context.draw(image, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        #expect(pixels[0] > 240 && pixels[1] > 240 && pixels[2] > 240)
    }

    @Test func somethingThatIsNotAnImageHasNoPhoto() {
        #expect(ProfilePhoto.prepare(Data("non sono una foto".utf8)) == nil)
        #expect(ProfilePhoto.prepare(Data()) == nil)
        #expect(ProfilePhoto.image(from: Data("nope".utf8)) == nil)
    }
}

@MainActor
struct ProfilePhotoDataTests {
    private let italian = Locale(identifier: "it_IT")
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private var photo: Data { ProfilePhoto.prepare(picture(width: 800, height: 600)) ?? Data() }

    @Test func theFirstLaunchCanSaveThePhotoWithThePerson() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", photoData: photo, in: context)
        let person = try #require(household.currentPerson)
        #expect(person.photoData == photo)
        #expect(!photo.isEmpty)
    }

    @Test func withoutAPhotoThereIsNoPhoto() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        #expect(household.currentPerson?.photoData == nil)
    }

    @Test func theHomeBadgeCarriesThePhoto() throws {
        let context = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", photoData: photo, in: context)
        let badge = try #require(HomeSnapshot(household: household, now: now).people.first)
        #expect(badge.photoData == photo)
    }

    @Test func thePhotoSurvivesExportAndImport() throws {
        let source = try makeContext()
        let household = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", photoData: photo, in: source)
        let account = Account(context: source)
        account.name = "Conto"
        account.household = household
        try source.save()

        let json = try DataBackup.exportJSON(from: source, now: now)
        let target = try makeContext()
        try DataBackup.importJSON(json, into: target)

        let imported = try #require(try target.fetch(Person.fetchRequest()).first)
        #expect(imported.photoData == photo)
        #expect(try DataBackup.exportJSON(from: target, now: now) == json)
    }

    @Test func aBackupFromBeforeThePhotoStillReads() throws {
        let old = Data(#"""
        {"formatVersion": 3, "exportedAt": "2026-11-15T10:00:00Z", "householdName": "Casa", "accounts": [], "subcategories": [],
         "recurringRules": [], "movements": [], "goals": [], "wishlistItems": [], "exaggerationRules": [],
         "people": [{"id": "0", "name": "Gian", "initial": "G", "colorHex": "4B2FF0"}]}
        """#.utf8)
        let target = try makeContext()
        try DataBackup.importJSON(old, into: target)
        let person = try #require(try target.fetch(Person.fetchRequest()).first)
        #expect(person.name == "Gian")
        #expect(person.photoData == nil)
    }

    @Test func whenTwoFirstLaunchesAreMergedThePhotoIsNotLost() throws {
        let context = try makeContext()
        // Two devices did the first launch before syncing: two households, each with its own "Gian".
        _ = try HouseholdSetup.createIfNeeded(userName: "Gian", colorHex: "4B2FF0", in: context)
        let other = Household(context: context)
        other.name = "Casa di Gian"
        let twin = Person(context: context)
        twin.name = "Gian"
        twin.initial = "G"
        twin.colorHex = "4B2FF0"
        twin.photoData = photo // only this one had a photo
        twin.household = other
        try context.save()

        _ = try HouseholdMaintenance.cleanUp(in: context, archiveDirectory: nil)

        #expect(try context.fetch(Household.fetchRequest()).count == 1)
        let people = try context.fetch(Person.fetchRequest())
        #expect(people.count == 1)
        #expect(people.first?.photoData == photo)
    }
}
