//
//  DataBackup.swift
//  billy
//
//  Export and import of the user's data. This is the way out (and the way to move to another device),
//  so it stays free and it never depends on iCloud.
//
//  JSON = the whole household, enough to rebuild everything. CSV = the movements only, for spreadsheets.
//  Objects point at each other with small local ids ("0", "1", ...), not with Core Data ids, which only
//  mean something inside one store.
//

import CoreData
import Foundation

/// The shape of the JSON file. Plain `Codable` structs: think of them as the TypeScript interfaces of the backup.
/// Enum values are kept as the raw strings stored in the database, so a case added in the future survives a round trip.
nonisolated enum Backup {
    /// 2: goals carry their deposits. 3: planned purchases. 4: the profile photo. Older files still read (without
    /// what they predate); a NEWER file is refused, so a photo is never silently dropped.
    static let currentVersion = 4

    struct File: Codable, Equatable, Sendable {
        var formatVersion: Int
        var exportedAt: Date
        var householdName: String
        var people: [PersonRecord]
        var accounts: [AccountRecord]
        var subcategories: [SubcategoryRecord]
        var recurringRules: [RecurringRuleRecord]
        var movements: [MovementRecord]
        var goals: [GoalRecord]
        var wishlistItems: [WishlistItemRecord]
        var exaggerationRules: [ExaggerationRuleRecord]
        /// Version 3. Optional so that a file written before it (no such key) still reads.
        var plannedPurchases: [PlannedPurchaseRecord]?
    }

    /// `userRecordID` is left out on purpose: it names an iCloud account, and a backup can land on another one.
    struct PersonRecord: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var initial: String
        var colorHex: String
        /// Version 4. A small square JPEG (see `ProfilePhoto`), written as text in the file.
        var photoData: Data?
    }

    struct AccountRecord: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var kind: String
        var currencyCode: String
        var initialBalanceCents: Int64
        var isSavings: Bool
        var isShared: Bool
    }

    struct SubcategoryRecord: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var parentCategoryCode: String
        var iconName: String?
    }

    struct RecurringRuleRecord: Codable, Equatable, Sendable {
        var id: String
        var name: String
        var kind: String
        var frequency: String
        var interval: Int16
        var dayOfMonth: Int16
        var nextDueDate: Date?
        var endDate: Date?
        var amountCents: Int64
        var autoBook: Bool
        var categoryCode: String
        var accountID: String?
        var subcategoryID: String?
    }

    struct MovementRecord: Codable, Equatable, Sendable {
        var amountCents: Int64
        var date: Date?
        var kind: String
        var note: String
        var categoryCode: String
        var accountID: String?
        var destinationAccountID: String?
        var authorID: String?
        var subcategoryID: String?
        var recurringRuleID: String?
    }

    struct GoalRecord: Codable, Equatable, Sendable {
        var name: String
        var targetCents: Int64
        var savedCents: Int64
        var deadline: Date?
        var deposits: [GoalDepositRecord]

        init(name: String, targetCents: Int64, savedCents: Int64, deadline: Date?, deposits: [GoalDepositRecord] = []) {
            self.name = name
            self.targetCents = targetCents
            self.savedCents = savedCents
            self.deadline = deadline
            self.deposits = deposits
        }

        init(from decoder: Decoder) throws {
            let container = try decoder.container(keyedBy: CodingKeys.self)
            name = try container.decode(String.self, forKey: .name)
            targetCents = try container.decode(Int64.self, forKey: .targetCents)
            savedCents = try container.decode(Int64.self, forKey: .savedCents)
            deadline = try container.decodeIfPresent(Date.self, forKey: .deadline)
            // Files of version 1 have no deposits.
            deposits = try container.decodeIfPresent([GoalDepositRecord].self, forKey: .deposits) ?? []
        }
    }

    /// Money put aside for a goal (or taken back, with a negative amount), on a day.
    struct GoalDepositRecord: Codable, Equatable, Sendable {
        var date: Date?
        var amountCents: Int64
    }

    struct PlannedPurchaseRecord: Codable, Equatable, Sendable {
        var name: String
        var priceCents: Int64
        var payment: String
        var installmentCount: Int16
        var installmentCents: Int64
        var downPaymentCents: Int64
        var startDate: Date?
    }

    struct WishlistItemRecord: Codable, Equatable, Sendable {
        var name: String
        var priceCents: Int64
        var priority: Int16
        var status: String
    }

    struct ExaggerationRuleRecord: Codable, Equatable, Sendable {
        var categoryCode: String
        var period: String
        var thresholdCents: Int64
        var isActive: Bool
        var snoozedUntil: Date?
        var subcategoryID: String?
    }
}

/// What an import wrote, for the confirmation message.
nonisolated struct ImportSummary: Equatable, Sendable {
    var accounts: Int
    var movements: Int
    var recurringRules: Int
}

nonisolated enum BackupError: LocalizedError, Equatable {
    case nothingToExport
    case unreadable
    case newerVersion
    case inconsistent

    var errorDescription: String? {
        switch self {
        case .nothingToExport: String(localized: "Non c'è ancora niente da esportare.")
        case .unreadable: String(localized: "Questo file non sembra una copia di Billy.")
        case .newerVersion: String(localized: "Questa copia arriva da una versione più nuova di Billy. Aggiorna l'app e riprova.")
        case .inconsistent: String(localized: "La copia è danneggiata: non ho importato niente e i tuoi dati sono intatti.")
        }
    }
}

enum DataBackup {
    // MARK: Export

    /// The household to export: the first one of the given store (the private one; `nil` = any, for single-store stacks).
    private static func household(in context: NSManagedObjectContext, store: NSPersistentStore?) throws -> Household {
        let request = Household.fetchRequest()
        // The backup is the personal data: the common account belongs to two people and is not ours to export.
        request.predicate = .personalHouseholds
        request.fetchLimit = 1
        if let store { request.affectedStores = [store] }
        guard let household = try context.fetch(request).first else { throw BackupError.nothingToExport }
        return household
    }

    static func exportJSON(
        from context: NSManagedObjectContext, store: NSPersistentStore? = nil, now: Date = .now
    ) throws -> Data {
        try encode(makeFile(from: try household(in: context, store: store), now: now))
    }

    /// The backup of one given household (used to keep a copy of what is discarded when two households meet).
    static func exportJSON(of household: Household, now: Date = .now) throws -> Data {
        try encode(makeFile(from: household, now: now))
    }

    private static func encode(_ file: Backup.File) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            try container.encode(date.formatted(BackupDates.withFraction))
        }
        return try encoder.encode(file)
    }

    /// Builds the file from the Core Data graph. Every list is sorted on ALL its fields, so exporting twice
    /// (or exporting an imported backup) gives the same ids and the same text.
    static func makeFile(from household: Household, now: Date) -> Backup.File {
        let people = ((household.people as? Set<Person>) ?? []).sorted {
            ($0.name ?? "", $0.initial ?? "", $0.colorHex ?? "") < ($1.name ?? "", $1.initial ?? "", $1.colorHex ?? "")
        }
        let accounts = ((household.accounts as? Set<Account>) ?? []).sorted {
            ($0.name ?? "", $0.kindRaw ?? "", $0.initialBalanceCents, $0.currencyCode ?? "")
                < ($1.name ?? "", $1.kindRaw ?? "", $1.initialBalanceCents, $1.currencyCode ?? "")
        }
        let subcategories = ((household.subcategories as? Set<Subcategory>) ?? []).sorted {
            ($0.parentCategoryCode ?? "", $0.name ?? "", $0.iconName ?? "")
                < ($1.parentCategoryCode ?? "", $1.name ?? "", $1.iconName ?? "")
        }
        let rules = ((household.recurringRules as? Set<RecurringRule>) ?? []).sorted {
            ($0.name ?? "", $0.amountCents, $0.frequencyRaw ?? "", $0.nextDueDate?.timeIntervalSinceReferenceDate ?? 0)
                < ($1.name ?? "", $1.amountCents, $1.frequencyRaw ?? "", $1.nextDueDate?.timeIntervalSinceReferenceDate ?? 0)
        }
        let movements = ((household.movements as? Set<Movement>) ?? []).sorted {
            ($0.date?.timeIntervalSinceReferenceDate ?? 0, $0.amountCents, $0.note ?? "", $0.kindRaw ?? "", $0.categoryCode ?? "")
                < ($1.date?.timeIntervalSinceReferenceDate ?? 0, $1.amountCents, $1.note ?? "", $1.kindRaw ?? "", $1.categoryCode ?? "")
        }

        let personIDs = localIDs(people)
        let accountIDs = localIDs(accounts)
        let subcategoryIDs = localIDs(subcategories)
        let ruleIDs = localIDs(rules)

        return Backup.File(
            formatVersion: Backup.currentVersion,
            exportedAt: now,
            householdName: household.name ?? "",
            people: people.map {
                .init(
                    id: personIDs[$0.objectID] ?? "", name: $0.name ?? "", initial: $0.initial ?? "",
                    colorHex: $0.colorHex ?? "", photoData: $0.photoData
                )
            },
            accounts: accounts.map {
                .init(
                    id: accountIDs[$0.objectID] ?? "", name: $0.name ?? "", kind: $0.kindRaw ?? "",
                    currencyCode: $0.currencyCode ?? Money.defaultCurrencyCode,
                    initialBalanceCents: $0.initialBalanceCents, isSavings: $0.isSavings, isShared: $0.isShared
                )
            },
            subcategories: subcategories.map {
                .init(
                    id: subcategoryIDs[$0.objectID] ?? "", name: $0.name ?? "",
                    parentCategoryCode: $0.parentCategoryCode ?? "", iconName: $0.iconName
                )
            },
            recurringRules: rules.map {
                .init(
                    id: ruleIDs[$0.objectID] ?? "", name: $0.name ?? "", kind: $0.kindRaw ?? "",
                    frequency: $0.frequencyRaw ?? "", interval: $0.interval, dayOfMonth: $0.dayOfMonth,
                    nextDueDate: $0.nextDueDate, endDate: $0.endDate, amountCents: $0.amountCents,
                    autoBook: $0.autoBook, categoryCode: $0.categoryCode ?? "",
                    accountID: $0.account.flatMap { accountIDs[$0.objectID] },
                    subcategoryID: $0.subcategory.flatMap { subcategoryIDs[$0.objectID] }
                )
            },
            movements: movements.map {
                .init(
                    amountCents: $0.amountCents, date: $0.date, kind: $0.kindRaw ?? "", note: $0.note ?? "",
                    categoryCode: $0.categoryCode ?? "",
                    accountID: $0.account.flatMap { accountIDs[$0.objectID] },
                    destinationAccountID: $0.destinationAccount.flatMap { accountIDs[$0.objectID] },
                    authorID: $0.author.flatMap { personIDs[$0.objectID] },
                    subcategoryID: $0.subcategory.flatMap { subcategoryIDs[$0.objectID] },
                    recurringRuleID: $0.recurringRule.flatMap { ruleIDs[$0.objectID] }
                )
            },
            goals: ((household.goals as? Set<Goal>) ?? []).sorted {
                ($0.name ?? "", $0.targetCents, $0.savedCents) < ($1.name ?? "", $1.targetCents, $1.savedCents)
            }.map {
                .init(
                    name: $0.name ?? "", targetCents: $0.targetCents, savedCents: $0.savedCents, deadline: $0.deadline,
                    deposits: $0.sortedDeposits.map { .init(date: $0.date, amountCents: $0.amountCents) }
                )
            },
            wishlistItems: ((household.wishlistItems as? Set<WishlistItem>) ?? []).sorted {
                ($0.name ?? "", $0.priceCents, $0.priority) < ($1.name ?? "", $1.priceCents, $1.priority)
            }.map {
                .init(name: $0.name ?? "", priceCents: $0.priceCents, priority: $0.priority, status: $0.statusRaw ?? "")
            },
            exaggerationRules: ((household.exaggerationRules as? Set<ExaggerationRule>) ?? []).sorted {
                ($0.categoryCode ?? "", $0.periodRaw ?? "", $0.thresholdCents) < ($1.categoryCode ?? "", $1.periodRaw ?? "", $1.thresholdCents)
            }.map {
                .init(
                    categoryCode: $0.categoryCode ?? "", period: $0.periodRaw ?? "", thresholdCents: $0.thresholdCents,
                    isActive: $0.isActive, snoozedUntil: $0.snoozedUntil,
                    subcategoryID: $0.subcategory.flatMap { subcategoryIDs[$0.objectID] }
                )
            },
            plannedPurchases: ((household.plannedPurchases as? Set<PlannedPurchase>) ?? []).sorted {
                ($0.name ?? "", $0.priceCents, $0.installmentCents, $0.installmentCount, $0.startDate ?? .distantPast)
                    < ($1.name ?? "", $1.priceCents, $1.installmentCents, $1.installmentCount, $1.startDate ?? .distantPast)
            }.map {
                .init(
                    name: $0.name ?? "", priceCents: $0.priceCents, payment: $0.paymentRaw ?? "",
                    installmentCount: $0.installmentCount, installmentCents: $0.installmentCents,
                    downPaymentCents: $0.downPaymentCents, startDate: $0.startDate
                )
            }
        )
    }

    /// "0", "1", ... in the order of the (already sorted) array.
    private static func localIDs<T: NSManagedObject>(_ objects: [T]) -> [NSManagedObjectID: String] {
        Dictionary(uniqueKeysWithValues: objects.enumerated().map { ($0.element.objectID, String($0.offset)) })
    }

    // MARK: CSV

    private static let csvHeader = [
        "Data", "Tipo", "Importo", "Valuta", "Categoria", "Sottocategoria", "Conto", "Conto di destinazione", "Nota", "Autore",
    ]

    /// The movements, oldest first, one per line. Amounts carry their sign (expenses negative, income positive,
    /// transfers unsigned) with a dot as decimal separator, so a spreadsheet reads them in any language.
    static func exportCSV(
        from context: NSManagedObjectContext, store: NSPersistentStore? = nil, calendar: Calendar = .current
    ) throws -> Data {
        let household = try household(in: context, store: store)
        let movements = ((household.movements as? Set<Movement>) ?? []).sorted {
            ($0.date?.timeIntervalSinceReferenceDate ?? 0, $0.amountCents, $0.note ?? "")
                < ($1.date?.timeIntervalSinceReferenceDate ?? 0, $1.amountCents, $1.note ?? "")
        }

        var lines = [csvLine(csvHeader)]
        for movement in movements {
            let day = movement.date.map { date in
                let parts = calendar.dateComponents([.year, .month, .day], from: date)
                return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
            } ?? ""
            lines.append(csvLine([
                day,
                movement.kind.rawValue,
                plainAmount(cents: movement.signedAmount.cents == 0 ? movement.amountCents : movement.signedAmount.cents),
                movement.account?.currencyCode ?? Money.defaultCurrencyCode,
                movement.kind == .transfer ? "" : movement.category.rawValue,
                movement.subcategory?.name ?? "",
                movement.account?.name ?? "",
                movement.destinationAccount?.name ?? "",
                movement.note ?? "",
                movement.author?.name ?? "",
            ], textColumns: [5, 6, 7, 8, 9]))
        }
        return Data((lines.joined(separator: "\r\n") + "\r\n").utf8)
    }

    /// 1250 -> "12.50", -5 -> "-0.05". Integer maths only.
    static func plainAmount(cents: Int64) -> String {
        let magnitude = cents.magnitude
        let fraction = magnitude % 100
        return "\(cents < 0 ? "-" : "")\(magnitude / 100).\(fraction < 10 ? "0" : "")\(fraction)"
    }

    /// Quotes what needs it. Text typed by the user that starts with `= + - @` gets a leading apostrophe,
    /// so a spreadsheet never runs it as a formula.
    private static func csvLine(_ fields: [String], textColumns: Set<Int> = []) -> String {
        fields.enumerated().map { index, field in
            var value = field
            if textColumns.contains(index), let first = value.first, "=+-@".contains(first) {
                value = "'" + value
            }
            guard value.contains(where: { ",\"\r\n".contains($0) }) else { return value }
            return "\"" + value.replacingOccurrences(of: "\"", with: "\"\"") + "\""
        }.joined(separator: ",")
    }

    /// File name proposed in the save panel, e.g. "Billy-2026-11-28.json".
    static func suggestedFileName(extension fileExtension: String, now: Date = .now, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: now)
        return String(format: "Billy-%04d-%02d-%02d.%@", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, fileExtension)
    }

    // MARK: Import (replaces everything)

    /// Replaces the data of `store` (`nil` = the only store) with the content of the backup.
    /// Everything is checked BEFORE touching anything, and the deletion and the new data are saved together:
    /// if anything fails, the old data is still there.
    @discardableResult
    static func importJSON(
        _ data: Data, into context: NSManagedObjectContext, store: NSPersistentStore? = nil
    ) throws -> ImportSummary {
        let file = try decode(data)
        try validate(file)

        do {
            try deleteEverything(in: context, store: store)
            insert(file, into: context, store: store)
            try context.save()
            return summary(of: file)
        } catch {
            context.rollback()
            throw error
        }
    }

    /// Reads and checks a backup WITHOUT touching any data: lets the UI refuse a bad file, and say what a good one
    /// contains, before asking the user to confirm the replacement.
    static func inspect(_ data: Data) throws -> ImportSummary {
        let file = try decode(data)
        try validate(file)
        return summary(of: file)
    }

    private static func summary(of file: Backup.File) -> ImportSummary {
        ImportSummary(accounts: file.accounts.count, movements: file.movements.count, recurringRules: file.recurringRules.count)
    }

    private static func decode(_ data: Data) throws -> Backup.File {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let text = try decoder.singleValueContainer().decode(String.self)
            if let date = try? Date(text, strategy: BackupDates.withFraction) { return date }
            if let date = try? Date(text, strategy: BackupDates.plain) { return date }
            throw BackupError.unreadable
        }
        // The version is read on its own first: a newer file may have a shape we can't decode yet.
        struct Header: Decodable { var formatVersion: Int }
        guard let header = try? decoder.decode(Header.self, from: data) else { throw BackupError.unreadable }
        guard header.formatVersion <= Backup.currentVersion else { throw BackupError.newerVersion }
        guard let file = try? decoder.decode(Backup.File.self, from: data) else { throw BackupError.unreadable }
        return file
    }

    /// Every reference must point at something that exists, and amounts are positive (the sign comes from the kind).
    private static func validate(_ file: Backup.File) throws {
        let people = Set(file.people.map(\.id))
        let accounts = Set(file.accounts.map(\.id))
        let subcategories = Set(file.subcategories.map(\.id))
        let rules = Set(file.recurringRules.map(\.id))

        func exists(_ id: String?, in ids: Set<String>) -> Bool { id.map(ids.contains) ?? true }

        let unique = people.count == file.people.count && accounts.count == file.accounts.count
            && subcategories.count == file.subcategories.count && rules.count == file.recurringRules.count
        let rulesOK = file.recurringRules.allSatisfy {
            exists($0.accountID, in: accounts) && exists($0.subcategoryID, in: subcategories) && $0.amountCents >= 0
        }
        let movementsOK = file.movements.allSatisfy {
            exists($0.accountID, in: accounts) && exists($0.destinationAccountID, in: accounts)
                && exists($0.authorID, in: people) && exists($0.subcategoryID, in: subcategories)
                && exists($0.recurringRuleID, in: rules) && $0.amountCents >= 0
        }
        let exaggerationsOK = file.exaggerationRules.allSatisfy { exists($0.subcategoryID, in: subcategories) }

        guard unique, rulesOK, movementsOK, exaggerationsOK else { throw BackupError.inconsistent }
    }

    /// Deletes every object of every entity, but only in `store` when one is given: with iCloud on, the shared
    /// store holds data other people shared with us, and it must never be touched.
    private static func deleteEverything(in context: NSManagedObjectContext, store: NSPersistentStore?) throws {
        guard let model = context.persistentStoreCoordinator?.managedObjectModel else { return }
        for entity in model.entities {
            guard let name = entity.name else { continue }
            let request = NSFetchRequest<NSManagedObject>(entityName: name)
            if let store { request.affectedStores = [store] }
            // The common household (and everything in it) is not part of the backup, so it is not replaced either.
            if name == "Household" {
                request.predicate = .personalHouseholds
            } else if entity.relationshipsByName["household"] != nil {
                request.predicate = .inPersonalHousehold
            }
            for object in try context.fetch(request) { context.delete(object) }
        }
    }

    private static func insert(_ file: Backup.File, into context: NSManagedObjectContext, store: NSPersistentStore?) {
        var created: [NSManagedObject] = []
        func make<T: NSManagedObject>(_ type: T.Type) -> T {
            let object = T(context: context)
            created.append(object)
            return object
        }

        let household = make(Household.self)
        household.name = file.householdName

        var people: [String: Person] = [:]
        for record in file.people {
            let person = make(Person.self)
            person.name = record.name
            person.initial = record.initial
            person.colorHex = record.colorHex
            person.photoData = record.photoData
            person.household = household
            people[record.id] = person
        }

        var accounts: [String: Account] = [:]
        for record in file.accounts {
            let account = make(Account.self)
            account.name = record.name
            account.kindRaw = record.kind
            account.currencyCode = record.currencyCode
            account.initialBalanceCents = record.initialBalanceCents
            account.isSavings = record.isSavings
            account.isShared = record.isShared
            account.household = household
            accounts[record.id] = account
        }

        var subcategories: [String: Subcategory] = [:]
        for record in file.subcategories {
            let subcategory = make(Subcategory.self)
            subcategory.name = record.name
            subcategory.parentCategoryCode = record.parentCategoryCode
            subcategory.iconName = record.iconName
            subcategory.household = household
            subcategories[record.id] = subcategory
        }

        var rules: [String: RecurringRule] = [:]
        for record in file.recurringRules {
            let rule = make(RecurringRule.self)
            rule.name = record.name
            rule.kindRaw = record.kind
            rule.frequencyRaw = record.frequency
            rule.interval = record.interval
            rule.dayOfMonth = record.dayOfMonth
            rule.nextDueDate = record.nextDueDate
            rule.endDate = record.endDate
            rule.amountCents = record.amountCents
            rule.autoBook = record.autoBook
            rule.categoryCode = record.categoryCode
            rule.account = record.accountID.flatMap { accounts[$0] }
            rule.subcategory = record.subcategoryID.flatMap { subcategories[$0] }
            rule.household = household
            rules[record.id] = rule
        }

        for record in file.movements {
            let movement = make(Movement.self)
            movement.amountCents = record.amountCents
            movement.date = record.date
            movement.kindRaw = record.kind
            movement.note = record.note
            movement.categoryCode = record.categoryCode
            movement.account = record.accountID.flatMap { accounts[$0] }
            movement.destinationAccount = record.destinationAccountID.flatMap { accounts[$0] }
            movement.author = record.authorID.flatMap { people[$0] }
            movement.subcategory = record.subcategoryID.flatMap { subcategories[$0] }
            movement.recurringRule = record.recurringRuleID.flatMap { rules[$0] }
            movement.household = household
        }

        for record in file.goals {
            let goal = make(Goal.self)
            goal.name = record.name
            goal.targetCents = record.targetCents
            goal.savedCents = record.savedCents
            goal.deadline = record.deadline
            goal.household = household
            for depositRecord in record.deposits {
                let deposit = make(GoalDeposit.self)
                deposit.date = depositRecord.date
                deposit.amountCents = depositRecord.amountCents
                deposit.goal = goal
            }
        }

        for record in file.wishlistItems {
            let item = make(WishlistItem.self)
            item.name = record.name
            item.priceCents = record.priceCents
            item.priority = record.priority
            item.statusRaw = record.status
            item.household = household
        }

        for record in file.plannedPurchases ?? [] {
            let plan = make(PlannedPurchase.self)
            plan.name = record.name
            plan.priceCents = record.priceCents
            plan.paymentRaw = record.payment
            plan.installmentCount = record.installmentCount
            plan.installmentCents = record.installmentCents
            plan.downPaymentCents = record.downPaymentCents
            plan.startDate = record.startDate
            plan.household = household
        }

        for record in file.exaggerationRules {
            let rule = make(ExaggerationRule.self)
            rule.categoryCode = record.categoryCode
            rule.periodRaw = record.period
            rule.thresholdCents = record.thresholdCents
            rule.isActive = record.isActive
            rule.snoozedUntil = record.snoozedUntil
            rule.subcategory = record.subcategoryID.flatMap { subcategories[$0] }
            rule.household = household
        }

        // New objects land in the store we just emptied (otherwise Core Data would pick one on its own).
        if let store {
            for object in created { context.assign(object, to: store) }
        }
    }
}

/// ISO 8601 with and without fractional seconds: new files have them, hand-edited ones may not.
nonisolated enum BackupDates {
    static let withFraction = Date.ISO8601FormatStyle(includingFractionalSeconds: true)
    static let plain = Date.ISO8601FormatStyle()
}
