import Foundation
import SwiftData
import SwiftUI
import UniformTypeIdentifiers

struct ExportAndBackupView: View {
    @Environment(\.modelContext) private var modelContext
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(AlertSyncCoordinator.self) private var syncCoordinator: AlertSyncCoordinator?
    @Environment(LiveEngineCoordinator.self) private var liveEngine: LiveEngineCoordinator?

    @Query private var transactions: [Transaction]
    @Query private var accounts: [Account]
    @Query private var aliases: [SmsAccountAlias]

    @State private var csvDocument: LedgerCSVDocument?
    @State private var isExportingCSV = false
    @State private var backupDocument: LocalBackupJSONDocument?
    @State private var isExportingBackup = false
    @State private var isImportingBackup = false
    @State private var statusTitle = "Export & Backup"
    @State private var statusMessage: String?

    private var confirmedTransactionsCount: Int {
        transactions.count { $0.reviewState == .confirmed }
    }

    private var isSyncing: Bool {
        (syncCoordinator?.isSyncing ?? AlertSyncCoordinator.shared.isSyncing)
            || (liveEngine?.isActive ?? false)
    }

    private var csvDefaultFilename: String {
        LedgerCSVExporter.defaultFilename(prefix: "stillcent-ledger", extension: "csv")
    }

    private var backupDefaultFilename: String {
        LedgerCSVExporter.defaultFilename(prefix: "stillcent-backup", extension: "json")
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                localSummarySection
                csvExportSection
                jsonBackupSection
            }
            .padding(.horizontal, 16)
            .padding(.top, 10)
            .padding(.bottom, 28)
        }
        .directionBCanvas()
        .navigationTitle("Export & Backup")
        .navigationBarTitleDisplayMode(.inline)
        .fileExporter(
            isPresented: $isExportingCSV,
            document: csvDocument,
            contentType: .commaSeparatedText,
            defaultFilename: csvDefaultFilename
        ) { result in
            csvDocument = nil
            handleExportCompletion(result, kind: "CSV ledger")
        }
        .fileExporter(
            isPresented: $isExportingBackup,
            document: backupDocument,
            contentType: .json,
            defaultFilename: backupDefaultFilename
        ) { result in
            backupDocument = nil
            handleExportCompletion(result, kind: "JSON backup")
        }
        .fileImporter(
            isPresented: $isImportingBackup,
            allowedContentTypes: [.json],
            allowsMultipleSelection: false
        ) { result in
            handleBackupImport(result)
        }
        .alert(
            statusTitle,
            isPresented: Binding(
                get: { statusMessage != nil },
                set: { if !$0 { statusMessage = nil } }
            )
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(statusMessage ?? "")
        }
    }

    private var localSummarySection: some View {
        sectionCard("LOCAL LEDGER") {
            VStack(spacing: 0) {
                HStack(spacing: 12) {
                    summaryMetric(
                        label: "POSTED",
                        value: "\(confirmedTransactionsCount)",
                        accessibilityLabel: "\(confirmedTransactionsCount) posted transactions"
                    )
                    DirectionBHairlineRule(axis: .vertical)
                        .frame(height: 32)
                    summaryMetric(
                        label: "ACCOUNTS",
                        value: "\(accounts.count)",
                        accessibilityLabel: "\(accounts.count) local accounts"
                    )
                    DirectionBHairlineRule(axis: .vertical)
                        .frame(height: 32)
                    summaryMetric(
                        label: "ALIASES",
                        value: "\(aliases.count)",
                        accessibilityLabel: "\(aliases.count) account aliases"
                    )
                }
                .padding(14)

                DirectionBHairlineRule()

                HStack(spacing: 8) {
                    Image(systemName: "lock.shield")
                        .font(.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .accessibilityHidden(true)
                    Text(
                        "Exports run 100% offline on this iPhone. "
                            + "Raw alert text is excluded from backups by default."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(14)
            }
        }
    }

    private var csvExportSection: some View {
        sectionCard("SPREADSHEET EXPORT (CSV)") {
            VStack(alignment: .leading, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Export Posted Transactions")
                        .font(DirectionBFont.bodyMedium)
                        .foregroundStyle(DirectionBColor.inkPrimary)
                    Text(
                        "Saves a UTF-8 .csv file with UTC timestamp, direction, exact currency amount, "
                            + "ISO currency code, counterparty, account, and capture channel."
                    )
                    .font(DirectionBFont.caption)
                    .foregroundStyle(DirectionBColor.inkMuted)
                    .fixedSize(horizontal: false, vertical: true)
                }

                Button {
                    prepareCSVExport()
                } label: {
                    HStack(spacing: 8) {
                        Image(systemName: "tablecells")
                            .font(.subheadline.weight(.medium))
                            .accessibilityHidden(true)
                        Text("Export CSV")
                            .font(DirectionBFont.bodyMedium)
                    }
                    .foregroundStyle(DirectionBColor.canvas)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 11)
                    .background(
                        DirectionBColor.inkPrimary,
                        in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                    )
                }
                .buttonStyle(.plain)
                .disabled(confirmedTransactionsCount == 0)
                .opacity(confirmedTransactionsCount == 0 ? 0.45 : 1.0)
                .accessibilityLabel("Export posted transactions as CSV")
                .accessibilityHint(
                    confirmedTransactionsCount == 0
                        ? "No posted transactions available to export."
                        : "Opens the system file saver to store a spreadsheet-ready CSV file."
                )
                .accessibilityIdentifier("export-csv-button")

                if confirmedTransactionsCount == 0 {
                    Text("No posted transactions to export yet.")
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(14)
        }
    }

    private var jsonBackupSection: some View {
        sectionCard("LOCAL BACKUP & RESTORE (JSON)") {
            VStack(spacing: 0) {
                if isSyncing {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .font(.caption)
                            .foregroundStyle(DirectionBColor.amber)
                            .accessibilityHidden(true)
                        Text("Restore is disabled while alerts are syncing. Wait for sync to finish.")
                            .font(DirectionBFont.caption)
                            .foregroundStyle(DirectionBColor.amber)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(14)
                    .background(DirectionBColor.amberSoft)
                    .accessibilityIdentifier("backup-restore-sync-warning")

                    DirectionBHairlineRule()
                }

                VStack(alignment: .leading, spacing: 12) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Versioned Local Backup")
                            .font(DirectionBFont.bodyMedium)
                            .foregroundStyle(DirectionBColor.inkPrimary)
                        Text(
                            "Exports accounts, confirmed aliases, and transactions into a versioned .json file "
                                + "so you can move your ledger to another iPhone without cloud sync."
                        )
                        .font(DirectionBFont.caption)
                        .foregroundStyle(DirectionBColor.inkMuted)
                        .fixedSize(horizontal: false, vertical: true)
                    }

                    Button {
                        prepareJSONBackupExport()
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.up")
                                .font(.subheadline.weight(.medium))
                                .accessibilityHidden(true)
                            Text("Export Local Backup")
                                .font(DirectionBFont.bodyMedium)
                        }
                        .foregroundStyle(DirectionBColor.inkPrimary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            DirectionBColor.surfaceRecessed,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                .strokeBorder(DirectionBColor.ruleStrong, lineWidth: DirectionBRadius.hairline)
                        )
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Export local JSON backup")
                    .accessibilityHint(
                        "Saves your accounts, aliases, and transactions as a versioned JSON file without raw alert text."
                    )
                    .accessibilityIdentifier("export-json-backup-button")

                    Button {
                        isImportingBackup = true
                    } label: {
                        HStack(spacing: 8) {
                            Image(systemName: "square.and.arrow.down")
                                .font(.subheadline.weight(.medium))
                                .accessibilityHidden(true)
                            Text("Restore from Backup")
                                .font(DirectionBFont.bodyMedium)
                        }
                        .foregroundStyle(DirectionBColor.vermilion)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 11)
                        .background(
                            DirectionBColor.vermilionSoft,
                            in: RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: DirectionBRadius.row, style: .continuous)
                                .strokeBorder(DirectionBColor.vermilion, lineWidth: DirectionBRadius.hairline)
                        )
                    }
                    .buttonStyle(.plain)
                    .disabled(isSyncing)
                    .opacity(isSyncing ? 0.45 : 1.0)
                    .accessibilityLabel("Restore from local JSON backup")
                    .accessibilityHint(
                        isSyncing
                            ? "Disabled while alerts are syncing."
                            : "Select a StillCent JSON backup to import without creating duplicates."
                    )
                    .accessibilityIdentifier("restore-json-backup-button")
                }
                .padding(14)
                .animation(reduceMotion ? nil : .easeInOut(duration: 0.18), value: isSyncing)
            }
        }
    }

    private func summaryMetric(label: String, value: String, accessibilityLabel: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(label)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
            Text(value)
                .font(DirectionBFont.monoAmount)
                .foregroundStyle(DirectionBColor.inkPrimary)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityLabel)
    }

    private func sectionCard<Content: View>(
        _ title: String,
        @ViewBuilder content: () -> Content
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(DirectionBFont.monoEyebrow)
                .foregroundStyle(DirectionBColor.inkMuted)
                .padding(.horizontal, 4)

            content()
                .frame(maxWidth: .infinity, alignment: .leading)
                .directionBCard(padding: 0, cornerRadius: DirectionBRadius.card)
        }
    }

    private func prepareCSVExport() {
        do {
            let csvText = try LocalLedgerBackupService(context: modelContext).exportPostedTransactionsCSV()
            csvDocument = LedgerCSVDocument(csvText: csvText)
            isExportingCSV = true
        } catch {
            statusTitle = "Export Failed"
            statusMessage = "Could not prepare the CSV ledger export. Please try again."
        }
    }

    private func prepareJSONBackupExport() {
        do {
            let data = try LocalLedgerBackupService(context: modelContext).exportBackupJSON()
            backupDocument = LocalBackupJSONDocument(data: data)
            isExportingBackup = true
        } catch {
            statusTitle = "Backup Failed"
            statusMessage = "Could not prepare the local JSON backup. Please try again."
        }
    }

    private func handleExportCompletion(_ result: Result<URL, Error>, kind: String) {
        switch result {
        case .success:
            statusTitle = "Export Complete"
            statusMessage = "Saved your \(kind) locally."
        case .failure(let error):
            if (error as NSError).code == NSUserCancelledError {
                return
            }
            statusTitle = "Export Failed"
            statusMessage = "Could not save the \(kind). Please try again."
        }
    }

    private func handleBackupImport(_ result: Result<[URL], Error>) {
        guard !isSyncing else {
            statusTitle = "Restore Unavailable"
            statusMessage = LocalBackupError.syncInProgress.localizedDescription
            return
        }

        switch result {
        case .success(let urls):
            guard let url = urls.first else { return }
            do {
                let summary = try LocalLedgerBackupService(context: modelContext).restoreBackup(
                    fromFileURL: url,
                    isSyncing: isSyncing
                )
                statusTitle = "Restore Complete"
                statusMessage = summary.userMessage
            } catch let error as LocalBackupError {
                statusTitle = "Restore Failed"
                statusMessage = error.localizedDescription
            } catch {
                statusTitle = "Restore Failed"
                statusMessage = LocalBackupError.persistenceFailed.localizedDescription
            }
        case .failure(let error):
            if (error as NSError).code == NSUserCancelledError {
                return
            }
            statusTitle = "Restore Failed"
            statusMessage = LocalBackupError.unreadableFile.localizedDescription
        }
    }
}
