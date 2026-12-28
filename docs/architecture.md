# Architecture & Processing Transparency

## System boundary and authority

StillCent cannot read the iOS Messages database. User-created Shortcuts automations pass incoming payment alerts through two App Intents:

- `Import Transaction Alert` (`ImportTransactionAlertIntent`, accepting `body`, `title`, `subtitle` / `Notification Subtitle` on iOS 27+, `sender`, `receivedAt`, and `sourceApplication`) for **App Notifications** (iOS 27+) and optional **Bank SMS**. Before opening the store, it rejects StillCent self-notifications (`ignored_self`), empty bodies (`ignored_empty`), and incoming `.sms` alerts when **Bank SMS Alerts** is turned off (`ignored_disabled_channel`, controlled by `AlertSourceSettings` and defaulting ON for the 11 SMS-heavy currencies `INR`, `AED`, `SAR`, `ZAR`, `PHP`, `IDR`, `MYR`, `THB`, `VND`, `TRY`, `KRW` and OFF for the remaining 22 global currencies).
- `Import Wallet Transaction` (`ImportWalletTransactionIntent`) for deterministic, zero-AI background capture from Apple Pay `Wallet` / `Transaction` triggers. It parses amounts locally via `CurrencyProfileRegistry`, skips Apple Wallet `"0"`/empty quirk payloads, resolves or creates the Wallet pass account, and merges seamlessly with companion bank notifications or SMS via `CrossSourceMerger`.

Alert processing runs in one of three user-configured modes (`AlertProcessingSettings`): **Manual** (default, queued until Home `Sync Now`), **Daily** (queued with a count-only daily reminder scheduled by `DailySyncNotificationManager`), or **Instant** (immediate background ingestion once onboarding and primary currency are confirmed). Foreground batch syncs report count-only progress through `SyncLiveActivityManager` and the `StillCentWidgets` Live Activity extension. Manual transactions created through the amount-first `Add Transaction` sheet (`ManualAlertImportView`) write directly to the local ledger without invoking extraction.

Text-alert processing executes the canonical `stillcent.alert-pipeline/2` contract synced from [`stillcent-intelligence`](https://github.com/stillcent/stillcent-intelligence):

1. `SmsPrefilter` (`stillcent.alert-prefilter/2`) evaluates only the immutable alert body before model invocation and settles unambiguous non-financial messages into body-free `tombstoned_excluded` records (`rawBody = ""`). When enqueued from Shortcuts with `discardPrefilterExcluded = true`, excluded alerts are tombstoned immediately so they never inflate pending counts or trigger daily sync reminders.
2. `StructuralSmsAnalyzer` (`stillcent.structural-alert-analyzer/3` emitting `stillcent.alert-analysis/3`) attaches deterministic clause boundaries, currency amounts, cues, and candidate spans as untrusted advisory evidence (`stillcent.alert-extractor-input/2`). Advisory rules never act as an allowlist or semantic override.
3. `FoundationSmsExtractor` runs Apple Foundation Models (`SystemLanguageModel.default`) serialized by `FoundationModelExecutionGate` using `prompts/apple-fm-sms-extractor.txt` and the 18-field `@Generable` guided flat schema (`schemas/apple-fm-flat.schema.json`), then deterministically projects the output into canonical `stillcent.alert-extractor/2` JSON.
4. `SmsExtractorValidator` treats every model response as untrusted and enforces a single JSON document (rejecting duplicate keys, floating-point numbers, and trailing content), exact verbatim source evidence text (and exact Unicode-scalar coordinates when strict span coordinate checking is enabled in **Settings → Advanced → Diagnostics & Processing**, default off), exact `Int64` minor units, ISO-4217 currency markers, grounded debit/credit cues, normalized masked account or VPA references, and normalized counterparties.
5. `SmsProcessingCoordinator`, `SmsProcessingStore`, `GroundedAccountResolver`, and `CrossSourceMerger` resolve or auto-create eligible accounts, merge companion cross-source alerts (`TransactionLinkedAlert`), check the 5-minute (`300` seconds) duplicate window, record the gate decision (`stillcent.persistence-policy/2`), and settle atomically.

```mermaid
flowchart LR
    W["Apple Pay (Import Wallet Transaction)"] --> M["Deterministic Parse + CrossSourceMerger"]
    M --> F["Transactions (automatic save)"]
    A["App Notifications / Optional Bank SMS"] --> G{"Self / Empty / Disabled SMS?"}
    G -->|"drop"| D0["Ignored before store open"]
    G -->|"admit"| B["Protected SwiftData InboxAlert"]
    B --> C["SmsPrefilter (stillcent.alert-prefilter/2)"]
    C -->|"exclude"| T1["Tombstone (tombstoned_excluded)"]
    C -->|"pass"| D["StructuralSmsAnalyzer + FoundationSmsExtractor"]
    D --> E["SmsExtractorValidator + Account + Cross-Source / 300s Check"]
    E -->|"none"| T2["Tombstone (tombstoned_none)"]
    E -->|"posted + resolved + clear"| F
    E -->|"abstain / unresolved / ambiguous / duplicate / error"| R["Review (atomic account + alias on confirm)"]
```

## Routing and settlement

- **Automatic save:** Valid `posted` extractions that resolve to a unique confirmed `SmsAccountAlias` (or auto-created contextual account) and clear the 5-minute (`300` seconds) duplicate window `(accountID, direction, minorUnits, currency)` atomically persist `Transaction`, `SmsTransactionRevision` (`automatic_grounded_extraction`), and `.persisted` operation state.
- **Cross-source merging:** When an Apple Pay tap and a companion bank notification or SMS describe the same payment within the merge window, `CrossSourceMerger` links the additional evidence via `TransactionLinkedAlert` and upgrades generic app/pass account attribution when more specific bank/card details arrive—without creating a duplicate ledger entry.
- **Review retention:** Unresolved, ambiguous, abstained, invalid, interrupted, failed, or 300-second duplicate extractions retain source evidence and open or update an `SmsReviewCase` (`stillcent.review-case/2`). Confirming or correcting in Review (`UnifiedGroundedEditorSheet`) atomically writes `Transaction`, links or creates the confirmed `Account` and `SmsAccountAlias`, and appends a hash-chained `SmsUserFeedbackEvent`.
- **Body-free tombstones:** Prefilter exclusions (`tombstoned_excluded`) and valid `none` extractions (`tombstoned_none`) erase `InboxAlert.rawBody` (`""`) and redact stored analysis and selector request text (`"{}"`), while keeping non-sensitive channel/timestamp metadata so live Shortcuts connection detection works even from a non-financial test alert.
- **Host-owned receipt time:** Transaction timestamps for extracted alerts come from host-owned `platform_received` receipt time and are read-only in grounded Review.

## Codebase layers

| Layer | Directory | Core responsibilities |
| --- | --- | --- |
| App | `StillCent/App/` | `StillCentApp`, `StoreBootstrapView` (fail-closed loading/recovery and UI-test reset), `AppRootView` (including `PrivacyShieldView` and `PendingAlertDrainPolicy`), `LiveEngineInspectorSheet` |
| Data | `StillCent/Data/` | Versioned SwiftData schemas (`StillCentSchemaV1`..`V8`), `AppDatabase`, `SecureStoreFilePolicy`, `SmsProcessingStore` (leases, fencing, trace/feedback hash chains, atomic settlement, projections, account rename/merge), domain and audit models |
| Domain | `StillCent/Domain/` | `AlertSourceIdentity` (self-notification guard, source channel resolution, canonical `[<App>]\n<Title>\n<Subtitle>\n<Body>` formatting), `AlertProcessingDiagnostics` code presentation |
| Services | `StillCent/Services/` | `AlertIngestionService`, `AlertSyncCoordinator`, `DailySyncNotificationManager`, `SyncLiveActivityManager`, `FoundationModelExecutionGate`, `LocalDataService`, `LocalLedgerBackupService`, `ModelDiagnostics`, and `SmsProcessing/` (`SmsContractAssets`, `SmsPrefilter`, `StructuralClauseSegmenter`, `SmsStructuralView`, `StructuralSmsAnalyzer`, `CurrencyProfileRegistry`, `FoundationSmsExtractor`, `SmsExtractorContracts`, `SmsExtractorNormalizer`, `SmsExtractorValidator`, `GroundedAccountResolver`, `CrossSourceMerger`, `SmsOperationSnapshotFactory`, `SmsProcessingContracts`, `SmsProcessingCoordinator`, `SmsReviewProjection`, `SmsProcessingJSON`, `UnicodeScalarSpan`) |
| Intents | `StillCent/Intents/` | Background-safe `ImportTransactionAlertIntent` (including optional `subtitle` for iOS 27+ App Notifications and Bank SMS disabled-channel guard) and `ImportWalletTransactionIntent` (deterministic Apple Pay intake) |
| Features | `StillCent/Features/` | SwiftUI `Onboarding` (`OnboardingView`), `Shortcuts` (`AutomationSetupView`, `ShortcutSetupComponents`), `Home` (`HomeView`, `CashFlowHeatmapEngine`, `CashFlowHeatmapCard`, `MonthlyStatementSheet`), `Transactions` (`TransactionsView`, `TimelineLedgerEngine`, `TransactionAccountFilter`, `ManualAlertImportView`, `AlertProcessingDetailView`, `DecisionTraceTimeline`, `GroundedEditorState`, `UnifiedGroundedEditorSheet`, `VerifiedLedgerReceiptSheet`), and `Settings` (`SettingsView`, `ExportAndBackupView`, `AccountsManagementView`, `DiagnosticsView`) |
| Shared | `StillCent/Shared/` | `AlertProcessingSettings`, `AlertSourceSettings` (`@AlertSourceState`), `PrimaryCurrencySettings` (`smsHeavyCurrencies`, `isSMSHeavyCurrency`, `isIndianCurrency`), `ShortcutTemplates` (`ShortcutTemplateLinks`, `ShortcutPlatformCapabilities`, `ShortcutTemplate`, `ShortcutConnectionSnapshot`), `CurrencyFormatter`, `ExtractionValidationSettings`, `ModelStatusView`, `SyncProgressActivityAttributes`, and `Theme/` (`DirectionBColors`, `DirectionBTypography`, `DirectionBSurfaceModifiers`, `AppearanceSettings`, `RamsCounterbalanceMark`, `LiveEngineCoordinator`) |
| Widgets | `StillCentWidgets/` | `StillCentWidgetsBundle` and `SyncProgressLiveActivity` (count-only Lock Screen and Dynamic Island sync progress) |
| Contract assets | `StillCent/Resources/SmsProcessing/` | `release-manifest.json` + 18 SHA-256-verified iOS schemas, profiles, and Apple FM prompt |

## Processing transparency and durable audit records

StillCent exposes owner-visible local audit records without fabricating private Apple model internals:

| Stage | Storage / Contract | Behavior |
| --- | --- | --- |
| Source admission | `InboxAlert` + `SmsSourceMetadataEvent` | Retained while pending, processing, review, or imported; body erased into `tombstoned_excluded` or `tombstoned_none` on terminal discard |
| Prefilter | `SmsPrefilter` (`stillcent.alert-prefilter/2`) | Body-only exclusion before inference for empty, digit-less, gaming promo, OTP, collect/mandate, telecom, brokerage EOD, and non-financial texts |
| Advisory analysis | `SmsProcessingAnalysis` (`stillcent.alert-analysis/3`) | Deterministic clauses, cues, and candidate spans supplied to the model as untrusted advice; redacted (`"{}"`) on `tombstoned_none` |
| Model attempt | `SmsSelectorAttempt` (`stillcent.alert-extractor/2`) | Stores request JSON, completion status, safe error code, and raw projected output JSON; request redacted (`"{}"`) on `tombstoned_none` |
| Normalized result & gate | `SmsReconstructedResult` + `SmsPersistenceDecision` | Stores `stillcent.processing-result/3` JSON and persistence gate checks (`stillcent.persistence-policy/2`, `rollout_mode: "automatic"`, `duplicate_assessment`, `account_resolution`) |
| Decision trace | `SmsProcessingTraceEvent` | Hash-chained ordered stages (`claim`, `prefilter`, `analysis`, `triage`, `selector_execution`, `selector_validation`, `account_resolution`, `reconstruction`, `persistence_gate`, `settlement`, `recovery`) |
| Ledger & revisions | `Transaction`, `TransactionLinkedAlert`, `SmsTransactionRevision`, `SmsUserFeedbackEvent` | Written atomically on automatic save, cross-source merge, or Review confirmation; subsequent ledger edits append new revisions without overwriting history |

### Processing Details screen (`AlertProcessingDetailView`)

Accessible from any saved transaction's receipt (`Processing & Audit Details`) or from the confirm/edit sheet (`Processing details`). Displays a plain-English outcome summary card (linked transaction/account, contextual review/retry actions) followed by an **Audit Inspector** card of four collapsed disclosures: `Decision Trace`, `Extractor Request & Response` (including nested `Pinned instructions`), `Source Metadata` (channel, source app, sender, retention state, original body or cleared notice), and `Database Record Values`.

### Optional strict span coordinate check (`ExtractionValidationSettings`)

**Settings → Advanced → Diagnostics & Processing → Strict span coordinate check** defaults to **off** (`strictSpanCoordinatesEnabled = false`). When off, `SmsExtractorValidator` still rejects empty or hallucinated evidence text, and resolves exact verbatim substrings in `source.unicodeScalars` to real Unicode-scalar coordinates (choosing the occurrence nearest any non-negative `start_scalar` hint, breaking ties to the earlier offset, or choosing the first occurrence when `start_scalar < 0`). When on, extracted `start_scalar`/`end_scalar` indices must strictly slice the declared text. Each `SmsProcessingOperation` snapshots `extractor.strict_span_coordinates` at admission; `"current"` retries read the current toggle, `"original"` retries preserve the parent snapshot (defaulting to `true` for legacy operations without the field), and grounded Review (`SmsReviewProjection`, `SmsProcessingStore`) always enforces strict Unicode-scalar coordinates.

### Apple Foundation Models API limitations

Apple's public iOS 26 Foundation Models API does not expose hidden reasoning, a stable owner-readable model build, per-request input/output token counts, tokens per second, numeric context-window size, KV-cache state, or confidence/logits. StillCent reports these metrics as unavailable rather than estimating them.

## Local export and backup (`stillcent.local-backup/1`)

Accessible at **Settings → Privacy & Data → Export & Backup** (`ExportAndBackupView`, `LocalLedgerBackupService`):

- **CSV export (`LedgerCSVExporter`, `LedgerCSVDocument`):** Exports confirmed (`reviewState == .confirmed`) transactions with header `timestamp,direction,amount,currency,counterparty,account,capture_channel`, RFC 4180 field escaping, and exact `Int64` minor-unit decimal formatting (`CurrencyFormatter.exactDecimalString`) via `fileExporter`.
- **Versioned JSON backup (`LocalLedgerBackup`, `LocalBackupJSONDocument`):** Encodes `schema: "stillcent.local-backup/1"`, `schema_version: 1`, `includes_raw_alert_bodies: false`, accounts, aliases, and transactions with deterministic sorted keys via `fileExporter`.
- **Fail-closed atomic restore (`fileImporter`):** Disabled while `AlertSyncCoordinator` or `LiveEngineCoordinator` is syncing. Validates schema, version, size, referential integrity, and raw-alert exclusion before writing, then performs a duplicate-safe/idempotent SwiftData insert and atomic `ModelContext.save()` (with rollback on error).

## Provenance, schema migrations, and cross-repo sync

- **Runtime provenance:** Every `SmsOperationConfiguration` records `model_identity_kind: "system_managed_runtime"`, `model_file_sha256: null`, `wire_transport: "apple_fm_guided_flat"`, `grammar_enabled: false`, `grammar_sha256: null`, `strict_span_coordinates` (`false` by default), OS/runtime version, and SHA-256 digests verified from `release-manifest.json` (`SmsContractAssets.verify()`).
- **Schema migrations:** Consecutive lightweight migrations across `StillCentSchemaV1`..`V8` preserve existing stores without fabricating missing historical audit fields. Pre-V5 transactions receive an idempotent `SmsLegacyTransactionSnapshot` and revision `0` (`legacy_current_state_original_history_unknown`).
- **Cross-repo contract sync:** `stillcent-intelligence/scripts/sync_native_assets.py --target ios` syncs `release-manifest.json` (20 total cross-platform artifacts), the 18 iOS-bundled assets under `StillCent/Resources/SmsProcessing/`, and the 75 golden vectors in `StillCentTests/Fixtures/prefilter-vectors.json`. [`stillcent-android`](https://github.com/stillcent/stillcent-android) consumes the Android target of the same release manifest.
