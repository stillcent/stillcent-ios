# Privacy and Security

## Local-only data boundary

StillCent contains no remote inference client, network client, analytics SDK, ad SDK, CloudKit sync entitlement, or third-party Swift package dependency. CI enforces the absence of remote SPM packages and `CloudKit`, `Network`, and `URLSession` references in the app target (`StillCent/`).

On iOS 27+, optional 1-tap Shortcut template installation opens static `https://www.icloud.com/shortcuts/<id>` URLs via SwiftUI's OS URL handoff (`openURL` / `Link`) directly into Apple Shortcuts. `ShortcutTemplateLinks.validatedURL(from:)` strictly allows only `https://www.icloud.com/shortcuts/<token>` and `https://icloud.com/shortcuts/<token>` with no query parameters, credentials, or fragments. StillCent makes zero in-app network requests, imports no networking or CloudKit frameworks, and appends no user or device data to those URLs.

On-device inference runs exclusively through Apple's system language model (`SystemLanguageModel.default`). Automated unit tests use deterministic mock extractors and synthetic fixtures (`StillCentTests/Fixtures/prefilter-vectors.json`).

## Storage protection

SwiftData files live inside an Application Support subdirectory (`StillCent/StillCent.store` plus `-wal`, `-shm`, and `.admission-lock` sidecars) configured by `SecureStoreFilePolicy`:

- `FileProtectionType.completeUntilFirstUserAuthentication` (`NSFileProtectionCompleteUntilFirstUserAuthentication`), allowing user-approved Shortcuts automations to save alerts while the device is locked after first unlock.
- `isExcludedFromBackup = true` on the store directory and every sidecar file so financial alerts never enter iCloud or iTunes/Finder backups.
- `PrivacyShieldView` obscures active app content whenever `scenePhase != .active` so sensitive balances and alerts do not appear in the iOS app switcher snapshot.

## Channel controls, evidence lifecycle, duplicates, and tombstones

- **Disabled Bank SMS channel guard (`ignored_disabled_channel`):** When **Bank SMS Alerts** is turned off (`AlertSourceSettings.isBankSMSEnabled == false` — the default for the 22 global push-first currencies, or whenever toggled off in Settings), `ImportTransactionAlertIntent` drops incoming `.sms` Shortcut alerts immediately before opening or writing to SwiftData, while continuing to accept App Notifications and Apple Pay taps.
- **Self-notification loop guard (`ignored_self`):** `ImportTransactionAlertIntent` rejects notifications originating from StillCent itself before opening the store.
- **Retained evidence:** Alerts awaiting processing, retained in `SmsReviewCase`, or linked to a `Transaction` keep `InboxAlert.rawBody` locally for Review span selection, auditing, and retries.
- **Prefilter tombstones (`tombstoned_excluded`):** Unambiguous non-financial messages excluded by `SmsPrefilter` (`stillcent.alert-prefilter/2`) settle immediately without invoking the model, erasing `InboxAlert` sensitive fields (`rawBody = ""`, `sender = ""`, `sourceApplication = nil`, `sourceIdentity = "erased:<uuid>"`). Non-sensitive channel metadata (`originRawValue`, `sourceChannelRawValue`, `createdAt`) remains intact so live Shortcuts connection verification can confirm an active automation even from a non-financial test alert without retaining message content.
- **Extractor `none` tombstones (`tombstoned_none`):** Valid `none` decisions erase `InboxAlert` sensitive fields and redact `SmsProcessingAnalysis.canonicalJSON` and `SmsSelectorAttempt.requestJSON` to `"{}"`.
- **Short-window acquisition deduplication (15 seconds):** Identical normalized bodies arriving within 15 seconds (independent of sender and line-ending/Unicode normalization) are linked via `duplicateOfAlertID` and marked for review rather than creating duplicate transactions.
- **Cross-source merging & semantic duplicate window (5 minutes / `300` seconds):** `CrossSourceMerger` first auto-merges eligible cross-channel companion alerts (e.g., Apple Pay tap + bank notification/SMS) within the merge window onto one transaction via `TransactionLinkedAlert`. Same-source repeats matching `(accountID, direction, minorUnits, currency)` within `300` seconds — as well as delayed or ambiguous cross-source candidates — route to Review (`duplicate_possible`) instead of auto-saving.

## Lock-screen privacy

Local sync notifications (`DailySyncNotificationManager`) and Dynamic Island / Lock Screen Live Activities (`SyncProgressLiveActivity`) display only aggregate alert counts and sync stages — never amounts, counterparty names, raw alert text, or account digits.

## Fail-closed store recovery

If the store fails file-protection verification, cannot be opened, or was created by an unrecognized or newer schema outside `StillCentSchemaV1`..`V8`, StillCent:

1. Leaves all existing store files untouched on disk.
2. Pauses UI access and Shortcuts imports (`ImportTransactionAlertIntent` and `ImportWalletTransactionIntent` fail closed with `localStoreUnavailable`).
3. Presents `LocalStoreUnavailableView` with sanitized diagnostic codes (`safeCode` and `diagnosticCode` that never expose file paths or message text) and a **Retry Local Store** action.

## Local export and backup

**Settings → Privacy & Data → Export & Backup** (`LocalLedgerBackupService`, `ExportAndBackupView`) runs 100% offline through SwiftUI's native `fileExporter` and `fileImporter`:

- **CSV export:** Exports only posted (`reviewState == .confirmed`) transactions with exact `Int64` minor-unit decimal formatting and RFC 4180 escaping.
- **Versioned JSON backup (`stillcent.local-backup/1`, `schema_version: 1`):** Exports accounts, aliases, and transactions while excluding raw alert bodies by default (`includes_raw_alert_bodies: false`).
- **Fail-closed local restore:** Disabled while alert sync is active. Rejects oversized, unreadable, malformed, unsupported/future-version, raw-alert-bearing, duplicate-ID, or referentially broken files before modifying the store, and commits valid restores atomically with duplicate-safe/idempotent deduplication and rollback on failure.

## Scoped local erasure

**Settings → Privacy & Data → Erase All Local Data** (`LocalDataService.eraseAll()`) requires explicit confirmation, is disabled while live sync is running, resets `AlertSyncCoordinator`, `AlertProcessingSettings`, `AlertSourceSettings`, and sync notifications, increments `AlertIngestionService` processing epoch to invalidate any in-flight claims, and deletes all 21 SwiftData model types (transactions, linked cross-source alerts, accounts, aliases, alerts, operations, analyses, attempts, traces, results, gate decisions, review cases, feedback events, revisions, legacy snapshots, import receipts, contract release state, and historical V1–V4 audit records). Uninstalling the app removes the entire local container.

## Privacy verification checklist

- No log, error description, diagnostic string, notification, Live Activity, or Shortcuts dialog interpolates alert bodies, senders, account references, or transactions.
- No network, cloud, or third-party runtime dependency exists in `StillCent/` or `StillCent.xcodeproj`.
- Both tombstone paths (`tombstoned_excluded`, `tombstoned_none`) clear `InboxAlert.rawBody` and redact stored analysis/request text.
- No real personal SMS, phone numbers, account identifiers, or signing credentials appear in source, tests, fixtures, docs, logs, or CI artifacts.

For vulnerability reporting instructions, see [SECURITY.md](../SECURITY.md).
