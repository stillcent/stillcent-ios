import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

// MARK: - Versioned Backup Schema

nonisolated struct LocalLedgerBackup: Codable, Equatable, Sendable {
    static let currentSchema = "stillcent.local-backup/1"
    static let currentSchemaVersion = 1

    let schema: String
    let schemaVersion: Int
    let exportedAt: Date
    let includesRawAlertBodies: Bool
    let accounts: [LocalBackupAccount]
    let aliases: [LocalBackupAccountAlias]
    let transactions: [LocalBackupTransaction]

    enum CodingKeys: String, CodingKey {
        case schema
        case schemaVersion = "schema_version"
        case exportedAt = "exported_at"
        case includesRawAlertBodies = "includes_raw_alert_bodies"
        case accounts
        case aliases
        case transactions
    }
}

nonisolated struct LocalBackupAccount: Codable, Equatable, Sendable {
    let id: UUID
    let name: String
    let bank: String
    let kind: String
    let accountKind: String?
    let suffix: String?
    let createdAt: Date
    let updatedAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case name
        case bank
        case kind
        case accountKind = "account_kind"
        case suffix
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

nonisolated struct LocalBackupAccountAlias: Codable, Equatable, Sendable {
    let id: UUID
    let accountID: UUID
    let normalizedAliasHash: String
    let aliasKind: String
    let matchingScope: String
    let confirmedByUser: Bool
    let createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id
        case accountID = "account_id"
        case normalizedAliasHash = "normalized_alias_hash"
        case aliasKind = "alias_kind"
        case matchingScope = "matching_scope"
        case confirmedByUser = "confirmed_by_user"
        case createdAt = "created_at"
    }
}

nonisolated struct LocalBackupTransaction: Codable, Equatable, Sendable {
    let id: UUID
    let amountMinorUnits: Int64
    let currencyCode: String
    let counterparty: String
    let occurredAt: Date
    let direction: String
    let accountID: UUID?
    let accountLabel: String?
    let isEdited: Bool
    let createdAt: Date
    let updatedAt: Date
    let parserName: String
    let reviewState: String
    let sourceAlertID: UUID
    let amountEvidenceText: String
    let dateEvidenceText: String?

    enum CodingKeys: String, CodingKey {
        case id
        case amountMinorUnits = "amount_minor_units"
        case currencyCode = "currency_code"
        case counterparty
        case occurredAt = "occurred_at"
        case direction
        case accountID = "account_id"
        case accountLabel = "account_label"
        case isEdited = "is_edited"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
        case parserName = "parser_name"
        case reviewState = "review_state"
        case sourceAlertID = "source_alert_id"
        case amountEvidenceText = "amount_evidence_text"
        case dateEvidenceText = "date_evidence_text"
    }
}

// MARK: - Restore Summary & Errors

nonisolated struct LocalBackupRestoreSummary: Equatable, Sendable {
    let accountsImported: Int
    let accountsSkipped: Int
    let aliasesImported: Int
    let aliasesSkipped: Int
    let transactionsImported: Int
    let transactionsSkipped: Int

    var totalImported: Int {
        accountsImported + aliasesImported + transactionsImported
    }

    var totalSkipped: Int {
        accountsSkipped + aliasesSkipped + transactionsSkipped
    }

    var userMessage: String {
        if totalImported == 0 && totalSkipped == 0 {
            return "Backup contained no records. Your local ledger was left unchanged."
        }
        if totalImported == 0 {
            return "Everything in this backup is already on this iPhone (\(totalSkipped) existing "
                + "\(totalSkipped == 1 ? "record" : "records") skipped)."
        }
        var parts: [String] = []
        if transactionsImported > 0 {
            parts.append("\(transactionsImported) \(transactionsImported == 1 ? "transaction" : "transactions")")
        }
        if accountsImported > 0 {
            parts.append("\(accountsImported) \(accountsImported == 1 ? "account" : "accounts")")
        }
        if aliasesImported > 0 {
            parts.append("\(aliasesImported) \(aliasesImported == 1 ? "alias" : "aliases")")
        }
        let importedText = "Restored " + parts.joined(separator: ", ") + "."
        if totalSkipped > 0 {
            return "\(importedText) Skipped \(totalSkipped) existing \(totalSkipped == 1 ? "record" : "records")."
        }
        return importedText
    }
}

nonisolated enum LocalBackupError: Error, Equatable, LocalizedError, Sendable {
    case syncInProgress
    case fileTooLarge
    case unreadableFile
    case invalidJSON
    case unsupportedSchema(String)
    case unsupportedFutureVersion(Int)
    case unsupportedSchemaVersion(Int)
    case rawAlertBodiesNotSupported
    case duplicateRecordID(String)
    case invalidField(String)
    case missingReferencedAccount
    case persistenceFailed

    var errorDescription: String? {
        switch self {
        case .syncInProgress:
            "Restore is unavailable while alerts are syncing. Wait for sync to finish and try again."
        case .fileTooLarge:
            "This backup file exceeds the supported size limit. Your existing local data was not changed."
        case .unreadableFile:
            "The selected file could not be read. Your existing local data was not changed."
        case .invalidJSON:
            "This file is not a valid StillCent backup. Your existing local data was not changed."
        case .unsupportedSchema:
            "This file is not a recognized StillCent backup format. Your existing local data was not changed."
        case .unsupportedFutureVersion(let version):
            "This backup uses a newer format (v\(version)) than this version of StillCent supports. "
                + "Update StillCent before restoring. Your existing local data was not changed."
        case .unsupportedSchemaVersion:
            "This backup uses an unsupported format version. Your existing local data was not changed."
        case .rawAlertBodiesNotSupported:
            "This backup includes unsupported raw alert content and was rejected. "
                + "Your existing local data was not changed."
        case .duplicateRecordID:
            "This backup contains duplicate record identifiers and was rejected. "
                + "Your existing local data was not changed."
        case .invalidField:
            "This backup contains invalid or incomplete ledger fields and was rejected. "
                + "Your existing local data was not changed."
        case .missingReferencedAccount:
            "This backup references an account that is missing from both the backup and this iPhone. "
                + "Your existing local data was not changed."
        case .persistenceFailed:
            "The backup could not be saved locally. Your existing local data was rolled back unchanged."
        }
    }
}

// MARK: - CSV Export Engine

nonisolated struct LedgerCSVRow: Equatable, Sendable {
    let timestamp: Date
    let direction: TransactionDirection
    let amountMinorUnits: Int64
    let currencyCode: String
    let counterparty: String
    let account: String
    let captureChannel: String
}

nonisolated enum LedgerCSVExporter {
    static let headerLine = "timestamp,direction,amount,currency,counterparty,account,capture_channel"

    static func encode(rows: [LedgerCSVRow]) -> String {
        var lines: [String] = [headerLine]
        lines.reserveCapacity(rows.count + 1)

        for row in rows {
            let normalizedCurrency = row.currencyCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
            let fields: [String] = [
                formatTimestampUTC(row.timestamp),
                row.direction.rawValue,
                CurrencyFormatter.exactDecimalString(
                    minorUnits: row.amountMinorUnits,
                    currencyCode: normalizedCurrency
                ),
                normalizedCurrency,
                row.counterparty,
                row.account,
                row.captureChannel,
            ]
            lines.append(fields.map(escapeCSVField).joined(separator: ","))
        }

        return lines.joined(separator: "\n") + "\n"
    }

    static func escapeCSVField(_ field: String) -> String {
        let needsQuoting = field.contains { character in
            character == "," || character == "\"" || character == "\n" || character == "\r"
        }
        guard needsQuoting else { return field }
        let escaped = field.replacingOccurrences(of: "\"", with: "\"\"")
        return "\"\(escaped)\""
    }

    static func formatTimestampUTC(_ date: Date) -> String {
        let formatter = ISO8601DateFormatter()
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.string(from: date)
    }

    static func defaultFilename(prefix: String, extension fileExtension: String, now: Date = .now) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd"
        return "\(prefix)-\(formatter.string(from: now)).\(fileExtension)"
    }
}

// MARK: - JSON Backup Codec & Validator

nonisolated enum LocalBackupCodec {
    static let maxBackupBytes = 50_000_000

    static func encode(_ backup: LocalLedgerBackup) throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        encoder.dateEncodingStrategy = .custom { date, encoder in
            var container = encoder.singleValueContainer()
            let formatter = ISO8601DateFormatter()
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            try container.encode(formatter.string(from: date))
        }
        return try encoder.encode(backup)
    }

    static func decodeAndValidate(
        _ data: Data,
        existingAccountIDs: Set<UUID> = []
    ) throws -> LocalLedgerBackup {
        guard data.count <= maxBackupBytes else {
            throw LocalBackupError.fileTooLarge
        }
        guard !data.isEmpty else {
            throw LocalBackupError.invalidJSON
        }

        // Reject top-level non-object JSON or future schema versions cleanly before full decoding.
        guard
            let rawObject = try? JSONSerialization.jsonObject(with: data, options: []),
            let dictionary = rawObject as? [String: Any]
        else {
            throw LocalBackupError.invalidJSON
        }

        if let versionNumber = dictionary["schema_version"] as? NSNumber,
            CFGetTypeID(versionNumber) != CFBooleanGetTypeID()
        {
            let doubleValue = versionNumber.doubleValue
            guard doubleValue.rounded() == doubleValue else {
                throw LocalBackupError.invalidJSON
            }
            let version = versionNumber.intValue
            if version > LocalLedgerBackup.currentSchemaVersion {
                throw LocalBackupError.unsupportedFutureVersion(version)
            }
            if version < 1 {
                throw LocalBackupError.unsupportedSchemaVersion(version)
            }
        }

        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let container = try decoder.singleValueContainer()
            let raw = try container.decode(String.self)
            let fractional = ISO8601DateFormatter()
            fractional.timeZone = TimeZone(secondsFromGMT: 0)
            fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = fractional.date(from: raw) {
                return date
            }
            let wholeSeconds = ISO8601DateFormatter()
            wholeSeconds.timeZone = TimeZone(secondsFromGMT: 0)
            wholeSeconds.formatOptions = [.withInternetDateTime]
            if let date = wholeSeconds.date(from: raw) {
                return date
            }
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Invalid ISO-8601 timestamp."
            )
        }

        let backup: LocalLedgerBackup
        do {
            backup = try decoder.decode(LocalLedgerBackup.self, from: data)
        } catch {
            throw LocalBackupError.invalidJSON
        }

        try validate(backup, existingAccountIDs: existingAccountIDs)
        return backup
    }

    static func validate(
        _ backup: LocalLedgerBackup,
        existingAccountIDs: Set<UUID> = []
    ) throws {
        if backup.schemaVersion > LocalLedgerBackup.currentSchemaVersion {
            throw LocalBackupError.unsupportedFutureVersion(backup.schemaVersion)
        }
        if backup.schemaVersion < 1 {
            throw LocalBackupError.unsupportedSchemaVersion(backup.schemaVersion)
        }
        guard backup.schema == LocalLedgerBackup.currentSchema else {
            throw LocalBackupError.unsupportedSchema(backup.schema)
        }
        guard !backup.includesRawAlertBodies else {
            throw LocalBackupError.rawAlertBodiesNotSupported
        }

        var backupAccountIDs = Set<UUID>()
        for account in backup.accounts {
            guard backupAccountIDs.insert(account.id).inserted else {
                throw LocalBackupError.duplicateRecordID("account")
            }
            guard !account.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LocalBackupError.invalidField("account.name")
            }
            guard AccountKind(rawValue: account.kind) != nil else {
                throw LocalBackupError.invalidField("account.kind")
            }
            if let accountKind = account.accountKind, AccountResolutionKind(rawValue: accountKind) == nil {
                throw LocalBackupError.invalidField("account.account_kind")
            }
        }

        let knownAccountIDs = existingAccountIDs.union(backupAccountIDs)

        var backupAliasIDs = Set<UUID>()
        for alias in backup.aliases {
            guard backupAliasIDs.insert(alias.id).inserted else {
                throw LocalBackupError.duplicateRecordID("alias")
            }
            guard knownAccountIDs.contains(alias.accountID) else {
                throw LocalBackupError.missingReferencedAccount
            }
            guard !alias.normalizedAliasHash.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LocalBackupError.invalidField("alias.normalized_alias_hash")
            }
            guard !alias.aliasKind.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LocalBackupError.invalidField("alias.alias_kind")
            }
            guard !alias.matchingScope.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LocalBackupError.invalidField("alias.matching_scope")
            }
        }

        var backupTransactionIDs = Set<UUID>()
        for transaction in backup.transactions {
            guard backupTransactionIDs.insert(transaction.id).inserted else {
                throw LocalBackupError.duplicateRecordID("transaction")
            }
            guard transaction.amountMinorUnits > 0 else {
                throw LocalBackupError.invalidField("transaction.amount_minor_units")
            }
            let normalizedCurrency = transaction.currencyCode
                .trimmingCharacters(in: .whitespacesAndNewlines)
                .uppercased()
            guard CurrencyFormatter.supportedScales[normalizedCurrency] != nil else {
                throw LocalBackupError.invalidField("transaction.currency_code")
            }
            guard !transaction.counterparty.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LocalBackupError.invalidField("transaction.counterparty")
            }
            guard TransactionDirection(rawValue: transaction.direction) != nil else {
                throw LocalBackupError.invalidField("transaction.direction")
            }
            guard ReviewState(rawValue: transaction.reviewState) != nil else {
                throw LocalBackupError.invalidField("transaction.review_state")
            }
            guard !transaction.parserName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                throw LocalBackupError.invalidField("transaction.parser_name")
            }
            if let accountID = transaction.accountID, !knownAccountIDs.contains(accountID) {
                throw LocalBackupError.missingReferencedAccount
            }
        }
    }
}

// MARK: - SwiftData Export & Restore Service

@MainActor
struct LocalLedgerBackupService {
    let context: ModelContext

    func exportPostedTransactionsCSV() throws -> String {
        let confirmedRaw = ReviewState.confirmed.rawValue
        let descriptor = FetchDescriptor<Transaction>(
            predicate: #Predicate<Transaction> { $0.reviewStateRawValue == confirmedRaw }
        )
        let transactions = try context.fetch(descriptor).sorted { lhs, rhs in
            if lhs.occurredAt != rhs.occurredAt {
                return lhs.occurredAt < rhs.occurredAt
            }
            if lhs.createdAt != rhs.createdAt {
                return lhs.createdAt < rhs.createdAt
            }
            return lhs.id.uuidString < rhs.id.uuidString
        }

        let accountsByID = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<Account>()).map { ($0.id, $0) }
        )
        let alertsByID = Dictionary(
            uniqueKeysWithValues: try context.fetch(FetchDescriptor<InboxAlert>()).map { ($0.id, $0) }
        )
        let linkedAlertsByTxID = Dictionary(
            grouping: try context.fetch(FetchDescriptor<TransactionLinkedAlert>()),
            by: \.transactionID
        )

        let rows: [LedgerCSVRow] = transactions.map { transaction in
            let accountName: String =
                if let accountID = transaction.accountID, let account = accountsByID[accountID] {
                    account.name
                } else {
                    transaction.accountLabel ?? ""
                }

            let channel = resolveCaptureChannel(
                for: transaction,
                linkedAlerts: linkedAlertsByTxID[transaction.id] ?? [],
                sourceAlert: alertsByID[transaction.sourceAlertID]
            )

            return LedgerCSVRow(
                timestamp: transaction.occurredAt,
                direction: transaction.direction,
                amountMinorUnits: transaction.amountMinorUnits,
                currencyCode: transaction.currencyCode,
                counterparty: transaction.counterparty,
                account: accountName,
                captureChannel: channel
            )
        }

        return LedgerCSVExporter.encode(rows: rows)
    }

    func makeBackup(now: Date = .now) throws -> LocalLedgerBackup {
        let accounts = try context.fetch(FetchDescriptor<Account>())
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { account in
                LocalBackupAccount(
                    id: account.id,
                    name: account.name,
                    bank: account.bank,
                    kind: account.kindRawValue,
                    accountKind: account.accountKindRawValue,
                    suffix: account.suffix,
                    createdAt: account.createdAt,
                    updatedAt: account.updatedAt
                )
            }

        let aliases = try context.fetch(FetchDescriptor<SmsAccountAlias>())
            .sorted { $0.id.uuidString < $1.id.uuidString }
            .map { alias in
                LocalBackupAccountAlias(
                    id: alias.id,
                    accountID: alias.accountID,
                    normalizedAliasHash: alias.normalizedAliasHash,
                    aliasKind: alias.aliasKindRawValue,
                    matchingScope: alias.matchingScopeRawValue,
                    confirmedByUser: alias.confirmedByUser,
                    createdAt: alias.createdAt
                )
            }

        let transactions = try context.fetch(FetchDescriptor<Transaction>())
            .sorted { lhs, rhs in
                if lhs.occurredAt != rhs.occurredAt {
                    return lhs.occurredAt < rhs.occurredAt
                }
                return lhs.id.uuidString < rhs.id.uuidString
            }
            .map { transaction in
                LocalBackupTransaction(
                    id: transaction.id,
                    amountMinorUnits: transaction.amountMinorUnits,
                    currencyCode: transaction.currencyCode.uppercased(),
                    counterparty: transaction.counterparty,
                    occurredAt: transaction.occurredAt,
                    direction: transaction.directionRawValue,
                    accountID: transaction.accountID,
                    accountLabel: transaction.accountLabel,
                    isEdited: transaction.isEdited,
                    createdAt: transaction.createdAt,
                    updatedAt: transaction.updatedAt,
                    parserName: transaction.parserName,
                    reviewState: transaction.reviewStateRawValue,
                    sourceAlertID: transaction.sourceAlertID,
                    amountEvidenceText: transaction.amountEvidenceText,
                    dateEvidenceText: transaction.dateEvidenceText
                )
            }

        return LocalLedgerBackup(
            schema: LocalLedgerBackup.currentSchema,
            schemaVersion: LocalLedgerBackup.currentSchemaVersion,
            exportedAt: now,
            includesRawAlertBodies: false,
            accounts: accounts,
            aliases: aliases,
            transactions: transactions
        )
    }

    func exportBackupJSON(now: Date = .now) throws -> Data {
        let backup = try makeBackup(now: now)
        return try LocalBackupCodec.encode(backup)
    }

    func restoreBackup(
        fromFileURL url: URL,
        isSyncing: Bool = AlertSyncCoordinator.shared.isSyncing
    ) throws -> LocalBackupRestoreSummary {
        guard !isSyncing else {
            throw LocalBackupError.syncInProgress
        }

        let didAccess = url.startAccessingSecurityScopedResource()
        defer {
            if didAccess {
                url.stopAccessingSecurityScopedResource()
            }
        }

        if let values = try? url.resourceValues(forKeys: [.fileSizeKey]),
            let fileSize = values.fileSize,
            fileSize > LocalBackupCodec.maxBackupBytes
        {
            throw LocalBackupError.fileTooLarge
        }

        let data: Data
        do {
            data = try Data(contentsOf: url)
        } catch {
            throw LocalBackupError.unreadableFile
        }

        return try restoreBackup(from: data, isSyncing: isSyncing)
    }

    func restoreBackup(
        from data: Data,
        isSyncing: Bool = AlertSyncCoordinator.shared.isSyncing
    ) throws -> LocalBackupRestoreSummary {
        guard !isSyncing else {
            throw LocalBackupError.syncInProgress
        }

        let existingAccounts = try context.fetch(FetchDescriptor<Account>())
        let existingAliases = try context.fetch(FetchDescriptor<SmsAccountAlias>())
        let existingTransactions = try context.fetch(FetchDescriptor<Transaction>())

        let existingAccountIDs = Set(existingAccounts.map(\.id))
        let backup = try LocalBackupCodec.decodeAndValidate(
            data,
            existingAccountIDs: existingAccountIDs
        )

        var knownAccountIDs = existingAccountIDs
        var knownAliasIDs = Set(existingAliases.map(\.id))
        var knownAliasKeys = Set(existingAliases.map(aliasNaturalKey))
        var knownTransactionIDs = Set(existingTransactions.map(\.id))

        var accountsImported = 0
        var accountsSkipped = 0
        var aliasesImported = 0
        var aliasesSkipped = 0
        var transactionsImported = 0
        var transactionsSkipped = 0

        do {
            for item in backup.accounts {
                if knownAccountIDs.contains(item.id) {
                    accountsSkipped += 1
                    continue
                }
                let kind = AccountKind(rawValue: item.kind) ?? .unknown
                let resolutionKind = item.accountKind.flatMap(AccountResolutionKind.init(rawValue:))
                let account = Account(
                    id: item.id,
                    name: item.name,
                    bank: item.bank,
                    kind: kind,
                    accountKind: resolutionKind,
                    suffix: item.suffix,
                    now: item.createdAt
                )
                account.updatedAt = item.updatedAt
                context.insert(account)
                knownAccountIDs.insert(item.id)
                accountsImported += 1
            }

            for item in backup.aliases {
                let key = AliasNaturalKey(
                    accountID: item.accountID,
                    normalizedAliasHash: item.normalizedAliasHash,
                    aliasKind: item.aliasKind,
                    matchingScope: item.matchingScope
                )
                if knownAliasIDs.contains(item.id) || knownAliasKeys.contains(key) {
                    aliasesSkipped += 1
                    continue
                }
                let alias = SmsAccountAlias(
                    id: item.id,
                    accountID: item.accountID,
                    normalizedAliasHash: item.normalizedAliasHash,
                    aliasKind: item.aliasKind,
                    matchingScope: item.matchingScope,
                    confirmedByUser: item.confirmedByUser,
                    createdAt: item.createdAt
                )
                context.insert(alias)
                knownAliasIDs.insert(item.id)
                knownAliasKeys.insert(key)
                aliasesImported += 1
            }

            for item in backup.transactions {
                if knownTransactionIDs.contains(item.id) {
                    transactionsSkipped += 1
                    continue
                }
                let direction = TransactionDirection(rawValue: item.direction) ?? .debit
                let reviewState = ReviewState(rawValue: item.reviewState) ?? .confirmed
                let normalizedCurrency = item.currencyCode
                    .trimmingCharacters(in: .whitespacesAndNewlines)
                    .uppercased()
                let transaction = Transaction(
                    id: item.id,
                    amountMinorUnits: item.amountMinorUnits,
                    currencyCode: normalizedCurrency,
                    merchant: item.counterparty,
                    occurredAt: item.occurredAt,
                    direction: direction,
                    accountID: item.accountID,
                    accountLabel: item.accountLabel,
                    isEdited: item.isEdited,
                    parserName: item.parserName,
                    reviewState: reviewState,
                    sourceAlertID: item.sourceAlertID,
                    amountEvidenceText: item.amountEvidenceText,
                    dateEvidenceText: item.dateEvidenceText,
                    now: item.createdAt
                )
                transaction.updatedAt = item.updatedAt
                context.insert(transaction)
                knownTransactionIDs.insert(item.id)
                transactionsImported += 1
            }

            try context.save()
        } catch {
            context.rollback()
            throw LocalBackupError.persistenceFailed
        }

        return LocalBackupRestoreSummary(
            accountsImported: accountsImported,
            accountsSkipped: accountsSkipped,
            aliasesImported: aliasesImported,
            aliasesSkipped: aliasesSkipped,
            transactionsImported: transactionsImported,
            transactionsSkipped: transactionsSkipped
        )
    }

    private func resolveCaptureChannel(
        for transaction: Transaction,
        linkedAlerts: [TransactionLinkedAlert],
        sourceAlert: InboxAlert?
    ) -> String {
        if let primaryLinked = linkedAlerts.first(where: \.isPrimary) ?? linkedAlerts.first {
            return primaryLinked.sourceChannel.rawValue
        }
        if let sourceAlert {
            return sourceAlert.sourceChannel.rawValue
        }
        if transaction.parserName == "manual_entry" {
            return AlertSourceChannel.manual.rawValue
        }
        if transaction.parserName == "apple_wallet_deterministic" {
            return AlertSourceChannel.walletTap.rawValue
        }
        if transaction.parserName.hasPrefix("stillcent.") {
            return AlertSourceChannel.sms.rawValue
        }
        return "unknown"
    }

    private func aliasNaturalKey(_ alias: SmsAccountAlias) -> AliasNaturalKey {
        AliasNaturalKey(
            accountID: alias.accountID,
            normalizedAliasHash: alias.normalizedAliasHash,
            aliasKind: alias.aliasKindRawValue,
            matchingScope: alias.matchingScopeRawValue
        )
    }
}

private nonisolated struct AliasNaturalKey: Hashable, Sendable {
    let accountID: UUID
    let normalizedAliasHash: String
    let aliasKind: String
    let matchingScope: String
}

// MARK: - SwiftUI FileDocument Wrappers

nonisolated struct LedgerCSVDocument: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.commaSeparatedText] }

    let data: Data

    init(csvText: String) {
        self.data = Data(csvText.utf8)
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = contents
    }

    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

nonisolated struct LocalBackupJSONDocument: FileDocument, Sendable {
    static var readableContentTypes: [UTType] { [.json] }

    let data: Data

    init(data: Data) {
        self.data = data
    }

    init(configuration: ReadConfiguration) throws {
        guard let contents = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = contents
    }

    func fileWrapper(configuration _: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}
