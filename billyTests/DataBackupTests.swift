//
//  DataBackupTests.swift
//  billyTests
//

import CoreData
import Foundation
import Testing
@testable import billy

/// Export and import of the user's data: what goes out comes back identical, and a bad file never damages anything.
@MainActor
struct DataBackupTests {
    private let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// An empty in-memory store of its own. It reuses the app's model instance: loading the model a second time
    /// makes Core Data abort ("multiple entities claim a class").
    private func makeContext() throws -> NSManagedObjectContext {
        let model = PersistenceController.preview.container.managedObjectModel
        let coordinator = NSPersistentStoreCoordinator(managedObjectModel: model)
        try coordinator.addPersistentStore(ofType: NSInMemoryStoreType, configurationName: nil, at: nil, options: nil)
        let context = NSManagedObjectContext(concurrencyType: .mainQueueConcurrencyType)
        context.persistentStoreCoordinator = coordinator
        return context
    }

    private func makeSampleContext() throws -> NSManagedObjectContext {
        let context = try makeContext()
        PreviewData.populate(context, now: now)
        try context.save()
        return context
    }

    private func count(_ entity: String, in context: NSManagedObjectContext) throws -> Int {
        try context.count(for: NSFetchRequest<NSManagedObject>(entityName: entity))
    }

    // MARK: Round trip

    @Test func exportThenImportGivesTheSameData() throws {
        let source = try makeSampleContext()
        let json = try DataBackup.exportJSON(from: source, now: now)

        let target = try makeContext()
        let summary = try DataBackup.importJSON(json, into: target)

        // Same text when exported again: nothing lost, nothing invented, ids and order stable.
        #expect(try DataBackup.exportJSON(from: target, now: now) == json)

        for entity in ["Household", "Person", "Account", "Subcategory", "RecurringRule", "Movement"] {
            #expect(try count(entity, in: target) == count(entity, in: source), "\(entity)")
        }
        #expect(summary.movements == (try count("Movement", in: source)))
        #expect(summary.accounts == (try count("Account", in: source)))
        #expect(try count("Movement", in: source) > 0)
    }

    @Test func balancesSurviveTheTrip() throws {
        let source = try makeSampleContext()
        let json = try DataBackup.exportJSON(from: source, now: now)
        let target = try makeContext()
        try DataBackup.importJSON(json, into: target)

        func balances(_ context: NSManagedObjectContext) throws -> [String: Int64] {
            let accounts = try context.fetch(Account.fetchRequest())
            return Dictionary(uniqueKeysWithValues: accounts.map { ($0.name ?? "", $0.balance.cents) })
        }
        #expect(try balances(target) == balances(source))
    }

    @Test func importReplacesWhatWasThere() throws {
        let source = try makeSampleContext()
        let json = try DataBackup.exportJSON(from: source, now: now)

        let target = try makeSampleContext() // already full of (the same) data
        try DataBackup.importJSON(json, into: target)
        try DataBackup.importJSON(json, into: target) // twice: still not doubled

        #expect(try count("Household", in: target) == 1)
        #expect(try count("Movement", in: target) == count("Movement", in: source))
        #expect(try count("Account", in: target) == count("Account", in: source))
    }

    // MARK: Bad files

    @Test func garbageIsRejectedAndNothingChanges() throws {
        let context = try makeSampleContext()
        let before = try DataBackup.exportJSON(from: context, now: now)

        #expect(throws: BackupError.unreadable) {
            try DataBackup.importJSON(Data("non sono json".utf8), into: context)
        }
        #expect(throws: BackupError.unreadable) {
            try DataBackup.importJSON(Data(#"{"formatVersion": 1}"#.utf8), into: context)
        }
        #expect(try DataBackup.exportJSON(from: context, now: now) == before)
    }

    @Test func aNewerFormatIsRefused() throws {
        let context = try makeSampleContext()
        let before = try DataBackup.exportJSON(from: context, now: now)

        // A future file may have a shape we can't read: only the version counts.
        let future = Data(#"{"formatVersion": \#(Backup.currentVersion + 1), "somethingNew": true}"#.utf8)
        #expect(throws: BackupError.newerVersion) { try DataBackup.importJSON(future, into: context) }
        #expect(try DataBackup.exportJSON(from: context, now: now) == before)
    }

    @Test func aDanglingReferenceIsRefusedAndNothingChanges() throws {
        let context = try makeSampleContext()
        let before = try DataBackup.exportJSON(from: context, now: now)

        var file = DataBackup.makeFile(from: try #require(try context.currentHousehold()), now: now)
        file.movements[0].accountID = "999"
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        let broken = try encoder.encode(file)

        #expect(throws: BackupError.inconsistent) { try DataBackup.importJSON(broken, into: context) }
        #expect(try DataBackup.exportJSON(from: context, now: now) == before)
    }

    @Test func aNegativeAmountIsRefused() throws {
        let context = try makeSampleContext()
        var file = DataBackup.makeFile(from: try #require(try context.currentHousehold()), now: now)
        file.movements[0].amountCents = -100
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601

        #expect(throws: BackupError.inconsistent) {
            try DataBackup.importJSON(try encoder.encode(file), into: context)
        }
    }

    @Test func inspectDescribesTheFileWithoutTouchingTheData() throws {
        let source = try makeSampleContext()
        let json = try DataBackup.exportJSON(from: source, now: now)

        let target = try makeContext() // empty: inspecting must not fill it
        let summary = try DataBackup.inspect(json)

        #expect(summary.movements == (try count("Movement", in: source)))
        #expect(summary.accounts == (try count("Account", in: source)))
        #expect(try count("Household", in: target) == 0)
        #expect(throws: BackupError.unreadable) { try DataBackup.inspect(Data("no".utf8)) }
    }

    @Test func nothingToExportWithoutAHousehold() throws {
        let context = try makeContext()
        #expect(throws: BackupError.nothingToExport) { try DataBackup.exportJSON(from: context) }
        #expect(throws: BackupError.nothingToExport) { try DataBackup.exportCSV(from: context) }
    }

    // MARK: CSV

    @Test func plainAmountIsExactAndUsesADot() {
        #expect(DataBackup.plainAmount(cents: 1_250) == "12.50")
        #expect(DataBackup.plainAmount(cents: 5) == "0.05")
        #expect(DataBackup.plainAmount(cents: -5) == "-0.05")
        #expect(DataBackup.plainAmount(cents: -123_456) == "-1234.56")
        #expect(DataBackup.plainAmount(cents: 0) == "0.00")
    }

    @Test func csvHasSignedAmountsAndSafeText() throws {
        let context = try makeContext()
        let household = Household(context: context)
        household.name = "Casa"
        let account = Account(context: context)
        account.name = "Conto"
        account.household = household
        let savings = Account(context: context)
        savings.name = "Risparmi"
        savings.household = household

        func add(_ kind: MovementKind, _ cents: Int64, _ note: String, to destination: Account? = nil) {
            let movement = Movement(context: context)
            movement.kind = kind
            movement.amountCents = cents
            movement.note = note
            movement.category = CategoryCode.defaultCategory(for: kind)
            movement.date = now
            movement.account = account
            movement.destinationAccount = destination
            movement.household = household
        }
        add(.expense, 1_250, "Pizza, \"da Gigi\"")
        add(.income, 200_000, "Stipendio")
        add(.transfer, 5_000, "Al salvadanaio", to: savings)
        add(.expense, 100, "=SOMMA(A1)")
        try context.save()

        let csv = String(decoding: try DataBackup.exportCSV(from: context), as: UTF8.self)
        let lines = csv.components(separatedBy: "\r\n").filter { !$0.isEmpty }

        #expect(lines.count == 5)
        #expect(lines[0].hasPrefix("Data,Tipo,Importo,Valuta"))
        #expect(csv.contains(",expense,-12.50,EUR,cibo,"))
        #expect(csv.contains(",income,2000.00,EUR,entrate,"))
        // A transfer has no sign and no category, and says where it goes.
        #expect(csv.contains(",transfer,50.00,EUR,,,Conto,Risparmi,"))
        // Quotes doubled, commas protected, formulas defused.
        #expect(csv.contains("\"Pizza, \"\"da Gigi\"\"\""))
        #expect(csv.contains("'=SOMMA(A1)"))
    }

    @Test func fileNameCarriesTheDate() {
        let calendar = Calendar(identifier: .gregorian)
        let date = calendar.date(from: DateComponents(year: 2026, month: 11, day: 28, hour: 12))!
        #expect(DataBackup.suggestedFileName(extension: "json", now: date, calendar: calendar) == "Billy-2026-11-28.json")
    }
}
