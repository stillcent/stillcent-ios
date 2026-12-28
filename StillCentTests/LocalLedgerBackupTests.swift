import Foundation
import SwiftData
import XCTest

@testable import StillCent

@MainActor
final class LocalLedgerBackupTests: XCTestCase {
    func testExactDecimalStringFormattingAcrossCurrenciesWithoutFloatingPointLoss() {
        // 2-decimal currencies
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 0, currencyCode: "USD"), "0.00")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 1, currencyCode: "USD"), "0.01")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 5, currencyCode: "usd"), "0.05")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 100, currencyCode: "INR"), "1.00")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 123_456, currencyCode: "EUR"), "1234.56")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: -250, currencyCode: "GBP"), "-2.50")

        // Beyond IEEE-754 Double exact integer precision (2^53 = 9_007_199_254_740_992)
        XCTAssertEqual(
            CurrencyFormatter.exactDecimalString(minorUnits: 9_007_199_254_740_993, currencyCode: "USD"),
            "90071992547409.93"
        )
        XCTAssertEqual(
            CurrencyFormatter.exactDecimalString(minorUnits: Int64.max, currencyCode: "USD"),
            "92233720368547758.07"
        )
        XCTAssertEqual(
            CurrencyFormatter.exactDecimalString(minorUnits: Int64.min, currencyCode: "USD"),
            "-92233720368547758.08"
        )

        // 0-decimal currencies
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 0, currencyCode: "JPY"), "0")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 1_500, currencyCode: "jpy"), "1500")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 250_000, currencyCode: "KRW"), "250000")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: 50_000, currencyCode: "VND"), "50000")
        XCTAssertEqual(CurrencyFormatter.exactDecimalString(minorUnits: -500, currencyCode: "JPY"), "-500")
    }

    func testCSVExportEscapingMultiCurrencyAndConfirmedFiltering() throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext

        let usdAccount = Account(
            name: "Synthetic Checking, \"Main\"",
            bank: "Demo Bank",
            kind: .account,
            accountKind: .bankAccount,
            suffix: "0001",
            now: TestFixtures.receivedAt
        )
        let jpyAccount = Account(
            name: "Tokyo Travel Card",
            bank: "Synthetic Card",
            kind: .card,
            accountKind: .card,
            suffix: "0002",
            now: TestFixtures.receivedAt
        )
        context.insert(usdAccount)
        context.insert(jpyAccount)

        let walletAlert = TestFixtures.makeAlert(
            body: "[Apple Wallet Tap] Synthetic merchant",
            sender: "Apple Wallet",
            receivedAt: TestFixtures.receivedAt,
            origin: .shortcut,
            sourceApplication: "Wallet"
        )
        walletAlert.sourceChannel = .walletTap
        let smsAlert = TestFixtures.makeAlert(
            body: "Synthetic Bank SMS body that must not appear in CSV",
            sender: "SYNTHBANK",
            receivedAt: TestFixtures.receivedAt.addingTimeInterval(60),
            origin: .shortcut,
            sourceApplication: "Messages"
        )
        smsAlert.sourceChannel = .sms
        context.insert(walletAlert)
        context.insert(smsAlert)

        let tx1 = Transaction(
            amountMinorUnits: 1_250,
            currencyCode: "USD",
            merchant: "Demo, \"Quoted\" Cafe",
            occurredAt: Date(timeIntervalSince1970: 1_785_955_200),
            direction: .debit,
            accountID: usdAccount.id,
            accountLabel: usdAccount.name,
            parserName: "apple_wallet_deterministic",
            reviewState: .confirmed,
            sourceAlertID: walletAlert.id,
            amountEvidenceText: "$12.50",
            dateEvidenceText: nil,
            now: TestFixtures.receivedAt
        )
        let tx2 = Transaction(
            amountMinorUnits: 4_800,
            currencyCode: "JPY",
            merchant: "Synth\nRamen",
            occurredAt: Date(timeIntervalSince1970: 1_785_955_260),
            direction: .credit,
            accountID: jpyAccount.id,
            accountLabel: jpyAccount.name,
            parserName: "stillcent.sms-pipeline/1",
            reviewState: .confirmed,
            sourceAlertID: smsAlert.id,
            amountEvidenceText: "¥4800",
            dateEvidenceText: nil,
            now: TestFixtures.receivedAt
        )
        let unconfirmedTx = Transaction(
            amountMinorUnits: 99_900,
            currencyCode: "INR",
            merchant: "Unconfirmed Pending Item",
            occurredAt: Date(timeIntervalSince1970: 1_785_955_320),
            direction: .debit,
            accountID: nil,
            accountLabel: nil,
            parserName: "manual_entry",
            reviewState: .needsReview,
            sourceAlertID: UUID(),
            amountEvidenceText: "Rs.999.00",
            dateEvidenceText: nil,
            now: TestFixtures.receivedAt
        )
        context.insert(tx1)
        context.insert(tx2)
        context.insert(unconfirmedTx)
        try context.save()

        let csv = try LocalLedgerBackupService(context: context).exportPostedTransactionsCSV()

        XCTAssertTrue(csv.hasPrefix(LedgerCSVExporter.headerLine + "\n"))
        XCTAssertFalse(csv.contains("Unconfirmed Pending Item"))
        XCTAssertFalse(csv.contains("Synthetic Bank SMS body"))

        let expectedLine1 =
            "2026-08-05T18:40:00Z,debit,12.50,USD,\"Demo, \"\"Quoted\"\" Cafe\","
            + "\"Synthetic Checking, \"\"Main\"\"\",wallet_tap"
        let expectedLine2 = "2026-08-05T18:41:00Z,credit,4800,JPY,\"Synth\nRamen\",Tokyo Travel Card,sms"

        XCTAssertEqual(
            csv,
            LedgerCSVExporter.headerLine + "\n" + expectedLine1 + "\n" + expectedLine2 + "\n"
        )
    }

    func testJSONBackupDeterministicRoundTripExcludesRawAlertsAndRestoresIdempotently() throws {
        let sourceDB = try TestFixtures.makeInMemoryDatabase()
        let sourceContext = sourceDB.container.mainContext

        let account = Account(
            name: "Synthetic Savings",
            bank: "Demo Bank",
            kind: .account,
            accountKind: .bankAccount,
            suffix: "1234",
            now: TestFixtures.receivedAt
        )
        sourceContext.insert(account)

        let alias = SmsAccountAlias(
            accountID: account.id,
            normalizedAliasHash: CanonicalJSON.sha256("suffix:1234"),
            aliasKind: "suffix",
            matchingScope: "bank_account",
            confirmedByUser: true,
            createdAt: TestFixtures.receivedAt
        )
        sourceContext.insert(alias)

        let rawAlertSecret = "SYNTHETIC_SECRET_RAW_ALERT_BODY_DO_NOT_EXPORT"
        let alert = TestFixtures.makeAlert(body: rawAlertSecret, sender: "SYNTH-SENDER")
        sourceContext.insert(alert)

        let transaction = Transaction(
            amountMinorUnits: 987_654,
            currencyCode: "INR",
            merchant: "Synthetic Grocery",
            occurredAt: TestFixtures.receivedAt,
            direction: .debit,
            accountID: account.id,
            accountLabel: account.name,
            isEdited: true,
            parserName: "stillcent.sms-pipeline/1",
            reviewState: .confirmed,
            sourceAlertID: alert.id,
            amountEvidenceText: "Rs.9876.54",
            dateEvidenceText: "05-08-2026",
            now: TestFixtures.receivedAt
        )
        sourceContext.insert(transaction)
        try sourceContext.save()

        let sourceService = LocalLedgerBackupService(context: sourceContext)
        let exportedAt = Date(timeIntervalSince1970: 1_785_960_000)
        let data1 = try sourceService.exportBackupJSON(now: exportedAt)
        let data2 = try sourceService.exportBackupJSON(now: exportedAt)

        // Deterministic formatting
        XCTAssertEqual(data1, data2)

        // Privacy boundary: raw alert body and sender must never appear in backup JSON
        let jsonString = String(decoding: data1, as: UTF8.self)
        XCTAssertFalse(jsonString.contains(rawAlertSecret))
        XCTAssertFalse(jsonString.contains("SYNTH-SENDER"))
        XCTAssertTrue(jsonString.contains("\"includes_raw_alert_bodies\" : false"))
        XCTAssertTrue(jsonString.contains("\"schema\" : \"stillcent.local-backup/1\""))
        XCTAssertTrue(jsonString.contains("\"schema_version\" : 1"))

        // Round-trip restore into a fresh empty database
        let targetDB = try TestFixtures.makeInMemoryDatabase()
        let targetContext = targetDB.container.mainContext
        let targetService = LocalLedgerBackupService(context: targetContext)

        let firstSummary = try targetService.restoreBackup(from: data1, isSyncing: false)
        XCTAssertEqual(firstSummary.accountsImported, 1)
        XCTAssertEqual(firstSummary.accountsSkipped, 0)
        XCTAssertEqual(firstSummary.aliasesImported, 1)
        XCTAssertEqual(firstSummary.aliasesSkipped, 0)
        XCTAssertEqual(firstSummary.transactionsImported, 1)
        XCTAssertEqual(firstSummary.transactionsSkipped, 0)

        let restoredAccounts = try targetContext.fetch(FetchDescriptor<Account>())
        let restoredAliases = try targetContext.fetch(FetchDescriptor<SmsAccountAlias>())
        let restoredTransactions = try targetContext.fetch(FetchDescriptor<Transaction>())

        XCTAssertEqual(restoredAccounts.count, 1)
        XCTAssertEqual(restoredAccounts[0].id, account.id)
        XCTAssertEqual(restoredAccounts[0].name, "Synthetic Savings")
        XCTAssertEqual(restoredAccounts[0].resolutionKind, .bankAccount)
        XCTAssertEqual(restoredAccounts[0].suffix, "1234")

        XCTAssertEqual(restoredAliases.count, 1)
        XCTAssertEqual(restoredAliases[0].id, alias.id)
        XCTAssertEqual(restoredAliases[0].accountID, account.id)
        XCTAssertEqual(restoredAliases[0].normalizedAliasHash, alias.normalizedAliasHash)
        XCTAssertTrue(restoredAliases[0].confirmedByUser)

        XCTAssertEqual(restoredTransactions.count, 1)
        XCTAssertEqual(restoredTransactions[0].id, transaction.id)
        XCTAssertEqual(restoredTransactions[0].amountMinorUnits, 987_654)
        XCTAssertEqual(restoredTransactions[0].currencyCode, "INR")
        XCTAssertEqual(restoredTransactions[0].counterparty, "Synthetic Grocery")
        XCTAssertEqual(restoredTransactions[0].direction, .debit)
        XCTAssertEqual(restoredTransactions[0].reviewState, .confirmed)
        XCTAssertTrue(restoredTransactions[0].isEdited)

        // Second restore of same backup must be duplicate-safe / idempotent
        let secondSummary = try targetService.restoreBackup(from: data1, isSyncing: false)
        XCTAssertEqual(secondSummary.accountsImported, 0)
        XCTAssertEqual(secondSummary.accountsSkipped, 1)
        XCTAssertEqual(secondSummary.aliasesImported, 0)
        XCTAssertEqual(secondSummary.aliasesSkipped, 1)
        XCTAssertEqual(secondSummary.transactionsImported, 0)
        XCTAssertEqual(secondSummary.transactionsSkipped, 1)

        XCTAssertEqual(try targetContext.fetch(FetchDescriptor<Account>()).count, 1)
        XCTAssertEqual(try targetContext.fetch(FetchDescriptor<SmsAccountAlias>()).count, 1)
        XCTAssertEqual(try targetContext.fetch(FetchDescriptor<Transaction>()).count, 1)
    }

    func testFailClosedRestoreLeavesExistingStoreUntouched() throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext

        let existingAccount = Account(
            name: "Existing Local Account",
            bank: "Local Demo Bank",
            kind: .account,
            accountKind: .bankAccount,
            suffix: "9999",
            now: TestFixtures.receivedAt
        )
        let existingTx = Transaction(
            amountMinorUnits: 5_000,
            currencyCode: "USD",
            merchant: "Existing Local Merchant",
            occurredAt: TestFixtures.receivedAt,
            direction: .debit,
            accountID: existingAccount.id,
            accountLabel: existingAccount.name,
            parserName: "manual_entry",
            reviewState: .confirmed,
            sourceAlertID: UUID(),
            amountEvidenceText: "$50.00",
            dateEvidenceText: nil,
            now: TestFixtures.receivedAt
        )
        context.insert(existingAccount)
        context.insert(existingTx)
        try context.save()

        let service = LocalLedgerBackupService(context: context)

        func assertStoreUntouched(file: StaticString = #filePath, line: UInt = #line) throws {
            let accounts = try context.fetch(FetchDescriptor<Account>())
            let transactions = try context.fetch(FetchDescriptor<Transaction>())
            let aliases = try context.fetch(FetchDescriptor<SmsAccountAlias>())
            XCTAssertEqual(accounts.map(\.id), [existingAccount.id], file: file, line: line)
            XCTAssertEqual(transactions.map(\.id), [existingTx.id], file: file, line: line)
            XCTAssertTrue(aliases.isEmpty, file: file, line: line)
        }

        // 1. Corrupt / non-JSON data
        XCTAssertThrowsError(
            try service.restoreBackup(from: Data("{not valid json".utf8), isSyncing: false)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .invalidJSON)
        }
        try assertStoreUntouched()

        // 2. Empty payload
        XCTAssertThrowsError(
            try service.restoreBackup(from: Data(), isSyncing: false)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .invalidJSON)
        }
        try assertStoreUntouched()

        // 3. Future schema version (even with unknown future fields)
        let futureJSON = """
            {
              "schema": "stillcent.local-backup/2",
              "schema_version": 2,
              "exported_at": "2026-08-05T18:40:00.000Z",
              "includes_raw_alert_bodies": false,
              "future_only_field": true,
              "accounts": [],
              "aliases": [],
              "transactions": []
            }
            """
        XCTAssertThrowsError(
            try service.restoreBackup(from: Data(futureJSON.utf8), isSyncing: false)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .unsupportedFutureVersion(2))
        }
        try assertStoreUntouched()

        // 4. Unsupported schema identifier
        let wrongSchemaJSON = """
            {
              "schema": "other.app/1",
              "schema_version": 1,
              "exported_at": "2026-08-05T18:40:00.000Z",
              "includes_raw_alert_bodies": false,
              "accounts": [],
              "aliases": [],
              "transactions": []
            }
            """
        XCTAssertThrowsError(
            try service.restoreBackup(from: Data(wrongSchemaJSON.utf8), isSyncing: false)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .unsupportedSchema("other.app/1"))
        }
        try assertStoreUntouched()

        // 5. Raw alert bodies flag true
        let rawBodiesJSON = """
            {
              "schema": "stillcent.local-backup/1",
              "schema_version": 1,
              "exported_at": "2026-08-05T18:40:00.000Z",
              "includes_raw_alert_bodies": true,
              "accounts": [],
              "aliases": [],
              "transactions": []
            }
            """
        XCTAssertThrowsError(
            try service.restoreBackup(from: Data(rawBodiesJSON.utf8), isSyncing: false)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .rawAlertBodiesNotSupported)
        }
        try assertStoreUntouched()

        // 6. Transaction referencing a missing account ID
        let orphanTxBackup = LocalLedgerBackup(
            schema: LocalLedgerBackup.currentSchema,
            schemaVersion: LocalLedgerBackup.currentSchemaVersion,
            exportedAt: TestFixtures.receivedAt,
            includesRawAlertBodies: false,
            accounts: [],
            aliases: [],
            transactions: [
                LocalBackupTransaction(
                    id: UUID(),
                    amountMinorUnits: 1_000,
                    currencyCode: "USD",
                    counterparty: "Orphan Merchant",
                    occurredAt: TestFixtures.receivedAt,
                    direction: TransactionDirection.debit.rawValue,
                    accountID: UUID(),
                    accountLabel: "Missing Account",
                    isEdited: false,
                    createdAt: TestFixtures.receivedAt,
                    updatedAt: TestFixtures.receivedAt,
                    parserName: "manual_entry",
                    reviewState: ReviewState.confirmed.rawValue,
                    sourceAlertID: UUID(),
                    amountEvidenceText: "$10.00",
                    dateEvidenceText: nil
                )
            ]
        )
        let orphanData = try LocalBackupCodec.encode(orphanTxBackup)
        XCTAssertThrowsError(
            try service.restoreBackup(from: orphanData, isSyncing: false)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .missingReferencedAccount)
        }
        try assertStoreUntouched()

        // 7. Invalid currency code & non-positive minor units
        let invalidCurrencyBackup = LocalLedgerBackup(
            schema: LocalLedgerBackup.currentSchema,
            schemaVersion: LocalLedgerBackup.currentSchemaVersion,
            exportedAt: TestFixtures.receivedAt,
            includesRawAlertBodies: false,
            accounts: [],
            aliases: [],
            transactions: [
                LocalBackupTransaction(
                    id: UUID(),
                    amountMinorUnits: 1_000,
                    currencyCode: "FAKE",
                    counterparty: "Demo Merchant",
                    occurredAt: TestFixtures.receivedAt,
                    direction: TransactionDirection.debit.rawValue,
                    accountID: nil,
                    accountLabel: nil,
                    isEdited: false,
                    createdAt: TestFixtures.receivedAt,
                    updatedAt: TestFixtures.receivedAt,
                    parserName: "manual_entry",
                    reviewState: ReviewState.confirmed.rawValue,
                    sourceAlertID: UUID(),
                    amountEvidenceText: "10.00",
                    dateEvidenceText: nil
                )
            ]
        )
        let invalidCurrencyData = try LocalBackupCodec.encode(invalidCurrencyBackup)
        XCTAssertThrowsError(
            try service.restoreBackup(from: invalidCurrencyData, isSyncing: false)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .invalidField("transaction.currency_code"))
        }
        try assertStoreUntouched()

        // 8. Blocked while AlertSyncCoordinator is actively syncing
        let validBackupData = try service.exportBackupJSON(now: TestFixtures.receivedAt)
        XCTAssertThrowsError(
            try service.restoreBackup(from: validBackupData, isSyncing: true)
        ) { error in
            XCTAssertEqual(error as? LocalBackupError, .syncInProgress)
        }
        try assertStoreUntouched()
    }

    func testDuplicateAliasNaturalKeyIsSkippedDuringRestore() throws {
        let database = try TestFixtures.makeInMemoryDatabase()
        let context = database.container.mainContext

        let account = Account(
            name: "Synth Card",
            bank: "Demo Bank",
            kind: .card,
            accountKind: .card,
            suffix: "4321",
            now: TestFixtures.receivedAt
        )
        let existingAlias = SmsAccountAlias(
            accountID: account.id,
            normalizedAliasHash: CanonicalJSON.sha256("suffix:4321"),
            aliasKind: "suffix",
            matchingScope: "card",
            confirmedByUser: true,
            createdAt: TestFixtures.receivedAt
        )
        context.insert(account)
        context.insert(existingAlias)
        try context.save()

        // Backup contains the same alias hash/kind/scope under a different UUID
        let backup = LocalLedgerBackup(
            schema: LocalLedgerBackup.currentSchema,
            schemaVersion: LocalLedgerBackup.currentSchemaVersion,
            exportedAt: TestFixtures.receivedAt,
            includesRawAlertBodies: false,
            accounts: [],
            aliases: [
                LocalBackupAccountAlias(
                    id: UUID(),
                    accountID: account.id,
                    normalizedAliasHash: existingAlias.normalizedAliasHash,
                    aliasKind: "suffix",
                    matchingScope: "card",
                    confirmedByUser: true,
                    createdAt: TestFixtures.receivedAt
                )
            ],
            transactions: []
        )
        let data = try LocalBackupCodec.encode(backup)

        let summary = try LocalLedgerBackupService(context: context).restoreBackup(
            from: data,
            isSyncing: false
        )
        XCTAssertEqual(summary.aliasesImported, 0)
        XCTAssertEqual(summary.aliasesSkipped, 1)
        XCTAssertEqual(try context.fetch(FetchDescriptor<SmsAccountAlias>()).count, 1)
    }
}
