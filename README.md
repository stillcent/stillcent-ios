# StillCent — iOS

[![CI](https://img.shields.io/github/actions/workflow/status/stillcent/stillcent-ios/ci.yml?branch=main&style=flat-square&logo=github)](https://github.com/stillcent/stillcent-ios/actions/workflows/ci.yml)
[![Platform](https://img.shields.io/badge/Platform-iOS_26%2B-000000?style=flat-square&logo=apple&logoColor=white)](https://developer.apple.com/ios/)
[![Language](https://img.shields.io/badge/Language-Swift_6-F05138?style=flat-square&logo=swift&logoColor=white)](https://www.swift.org/)
[![UI](https://img.shields.io/badge/UI-SwiftUI-0D96F6?style=flat-square&logo=swift&logoColor=white)](https://developer.apple.com/xcode/swiftui/)
[![Intelligence](https://img.shields.io/badge/AI-Apple_Foundation_Models-34C759?style=flat-square&logo=apple&logoColor=white)](https://developer.apple.com/documentation/foundationmodels)

**StillCent — On-device money tracking. No logging. No cloud. Every cent.**

StillCent is a local-first personal finance tracker for iPhone. User-created Apple Shortcuts automations hand incoming payment alerts — **Apple Pay taps** (`Import Wallet Transaction`), **App Notifications** (`Import Transaction Alert` on iOS 27+), and optional **Bank SMS** (`Import Transaction Alert`) — directly into protected SwiftData storage. StillCent filters unambiguous non-financial messages, extracts structured transaction fields on device with Apple Foundation Models, validates every evidence span deterministically, merges companion alerts across channels without double-counting, and automatically saves verified transactions or retains exceptions for confirmation.

Alerts, prompts, model outputs, and transactions never leave the device. There is no server backend, analytics SDK, ad SDK, cloud sync, networking client, or third-party Swift package dependency.

> [!IMPORTANT]
> Automatic Shortcuts ingestion remains under physical-device validation until the full iOS 26 / iOS 27+ Shortcuts payload and locked-device matrix passes on a signed iPhone (see [docs/device-validation.md](docs/device-validation.md)). Amount-first manual entry (`+ Add`) works locally with zero automations required. Direct iOS Messages database access is intentionally out of scope.

## Screenshots

| Onboarding (Paper Light) | Home (Paper Light) | Home (Carbon Dark) | Settings & Diagnostics |
| :---: | :---: | :---: | :---: |
| <img src="docs/screenshots/onboarding-light.jpg" alt="Onboarding Paper Light" width="210"/> | <img src="docs/screenshots/home-light.jpg" alt="Home Cash-Flow Heatmap Paper Light" width="210"/> | <img src="docs/screenshots/home-dark.jpg" alt="Home Cash-Flow Heatmap Carbon Dark" width="210"/> | <img src="docs/screenshots/diagnostics-dark.jpg" alt="Settings and Local Inbox Diagnostics Carbon Dark" width="210"/> |

## Capture Channels & Currency-Aware Bank SMS

StillCent supports three independent, local-only intake channels plus quick manual entry:

1. **Apple Pay (`Import Wallet Transaction`):** Deterministic, zero-AI background capture from Apple Wallet taps (`Wallet` trigger on iOS 27+, `Transaction` trigger on iOS 26).
2. **App Notifications (`Import Transaction Alert`, iOS 27+):** Captures banking, wallet, and card app notifications (labeled **Bank & UPI Notifications** when primary currency is `INR`, and **Banking & Wallet Notifications** for all other currencies).
3. **Optional Bank SMS (`Import Transaction Alert`):** Currency-driven smart defaults across all 33 supported currencies:
   - **SMS-heavy markets (11 currencies):** `INR`, `AED`, `SAR`, `ZAR`, `PHP`, `IDR`, `MYR`, `THB`, `VND`, `TRY`, `KRW` — Bank SMS defaults **ON** and is shown during onboarding.
   - **Global / push-first markets (22 currencies):** `USD`, `EUR`, `GBP`, `CAD`, `AUD`, `NZD`, `CHF`, `SEK`, `NOK`, `DKK`, `PLN`, `CZK`, `HUF`, `RON`, `JPY`, `HKD`, `SGD`, `TWD`, `ILS`, `BRL`, `MXN`, `CNY` — Bank SMS defaults **OFF**, is hidden during onboarding with a plain Settings note, and drops incoming `.sms` Shortcut alerts (`ignored_disabled_channel`) before opening the store while continuing to accept App Notifications and Apple Pay.
   - Every user has an always-visible **Bank SMS Alerts** toggle in **Settings → Automations & Sync** and **Automation Setup**; explicit user toggles are never overridden by subsequent currency changes.

On **iOS 27+**, onboarding and **Settings → Automation Setup** provide 1-tap iCloud Shortcut template installation (`ShortcutTemplates.swift`) alongside collapsible manual setup steps; **iOS 26** uses direct manual Shortcuts instructions and badges App Notifications as `iOS 27+`.

## Alert Processing Pipeline (`stillcent.alert-pipeline/2`)

1. **Admit before inference (`AlertIngestionService`, `ImportTransactionAlertIntent`, `ImportWalletTransactionIntent`):**
   - `ImportWalletTransactionIntent` parses Apple Pay amounts deterministically without invoking the model and merges with companion alerts via `CrossSourceMerger`.
   - `ImportTransactionAlertIntent` rejects self-notifications (`ignored_self`), empty bodies (`ignored_empty`), and disabled Bank SMS alerts (`ignored_disabled_channel`) before touching the store, then saves an immutable `InboxAlert` inside `NSFileProtectionCompleteUntilFirstUserAuthentication` storage (excluded from backups) and links identical bodies arriving within 15 seconds.
   - Supports three user-selectable sync modes (`AlertProcessingSettings`): **Manual** (default, waits for Home `Sync Now`), **Daily** (count-only daily reminder via `DailySyncNotificationManager`), and **Instant** (immediate local ingestion once onboarding and primary currency are confirmed). Foreground sync progress surfaces in a count-only Live Activity (`StillCentWidgets`).
2. **Prefilter (`SmsPrefilter` — `stillcent.alert-prefilter/2`):** Runs deterministically against the alert body before model work. Empty texts, digit-less messages, gaming promos, OTP codes, collect/mandate requests, telecom notices, brokerage EOD reports, and texts with no financial cues become body-free `tombstoned_excluded` records (`rawBody = ""`).
3. **Advisory analysis (`StructuralSmsAnalyzer` — `stillcent.alert-analysis/3`):** Records deterministic clause boundaries, currency amounts, cues, and candidate spans as untrusted advice for the extractor input (`stillcent.alert-extractor-input/2`).
4. **On-device extraction (`FoundationSmsExtractor`):** Invokes `SystemLanguageModel.default` with `prompts/apple-fm-sms-extractor.txt` and an 18-field `@Generable` flat schema (`schemas/apple-fm-flat.schema.json`), projecting deterministically into canonical `stillcent.alert-extractor/2` JSON.
5. **Host validation (`SmsExtractorValidator`):** Enforces a single JSON object (rejecting duplicate keys, floats, and trailing content), exact verbatim source evidence (plus strict Unicode-scalar offsets when enabled in **Settings → Advanced → Diagnostics & Processing**), exact `Int64` minor units, ISO-4217 currency markers, grounded debit/credit cues, normalized masked account or VPA references, and normalized counterparties.
6. **Account resolution, cross-source merge, 5-minute duplicate window, and settlement (`SmsProcessingCoordinator` + `SmsProcessingStore` + `CrossSourceMerger`):**
   - `none` settles into a body-free `tombstoned_none` record with zero retained alert text.
   - `abstain` or validation/runtime failure opens or updates an `SmsReviewCase` while retaining evidence.
   - Companion alerts across channels (e.g., Apple Pay tap + bank notification/SMS for the same payment) merge cleanly onto the existing transaction via `TransactionLinkedAlert` without double-counting.
   - `posted` with a unique confirmed `SmsAccountAlias` (or eligible auto-created app/account) and clear of the 5-minute (`300` seconds) duplicate window `(accountID, direction, minorUnits, currency)` automatically persists `Transaction`, `SmsTransactionRevision`, and `.persisted` operation state.
   - `posted` with an unresolved/ambiguous account, a same-source repeat matching `(accountID, direction, minorUnits, currency)` within 300 seconds, or an ambiguous/delayed cross-source match routes to `SmsReviewCase` (`account_resolution_unresolved`, `account_resolution_ambiguous`, or `duplicate_possible`) for confirmation in the 4-field tap-word editor (`UnifiedGroundedEditorSheet`).

```mermaid
flowchart LR
    W["Apple Pay (Import Wallet Transaction)"] --> M["Deterministic Parse + Cross-Source Merge"]
    M --> F["Transactions (automatic save)"]
    A["App Notifications / Optional Bank SMS (Import Transaction Alert)"] --> G{"Self / Empty / Disabled SMS?"}
    G -->|"drop"| D0["Ignored before store open"]
    G -->|"admit"| B["Protected SwiftData InboxAlert"]
    B --> C["SmsPrefilter (stillcent.alert-prefilter/2)"]
    C -->|"exclude"| T1["Body-free tombstoned_excluded"]
    C -->|"pass"| D["StructuralSmsAnalyzer + FoundationSmsExtractor"]
    D --> E["SmsExtractorValidator + Account + Cross-Source / 300s Check"]
    E -->|"none"| T2["Body-free tombstoned_none"]
    E -->|"posted + resolved + clear"| F
    E -->|"abstain / unresolved / ambiguous / duplicate / error"| R["Needs Confirmation (4-Field Tap-Word Editor)"]
```

## Local Export & Backup

Under **Settings → Privacy & Data → Export & Backup**, StillCent provides 100% offline portability with zero cloud sync or network calls:

- **CSV ledger export:** Exports posted (`confirmed`) transactions via the native system file saver (`fileExporter`) with RFC 4180 escaping, UTC timestamps, exact `Int64` minor-unit decimal formatting across all supported ISO-4217 currencies, counterparty, account, and capture channel.
- **Versioned JSON backup & restore (`stillcent.local-backup/1`, `schema_version: 1`):** Exports accounts, aliases, and transactions into a versioned `.json` file with raw alert bodies excluded by default (`includes_raw_alert_bodies: false`). Local restore (`fileImporter`) is disabled while sync is active, validates files fail-closed before touching the store, and performs an atomic, duplicate-safe/idempotent SwiftData restore.

## Requirements & Local Setup

- macOS 26+ with Xcode 26+, targeting iOS 26+ (with iOS 27+ unlocking Notification triggers and 1-tap shareable automations).
- An Apple Intelligence-capable physical iPhone for on-device Foundation Models generation checks (with iPhone and Siri languages aligned to supported English; phone Region may remain anywhere).
- Optional `Config/Signing.local.xcconfig` (ignored by Git) with `DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER` for device builds. There are no Swift Package Manager dependencies to resolve.

## Verification

```sh
scripts/format.sh --lint
scripts/build.sh
scripts/test.sh
```

Synced canonical contracts, schemas, prompt, profiles, and golden test vectors live under `StillCent/Resources/SmsProcessing/` (18 iOS-bundled assets + `release-manifest.json`) and `StillCentTests/Fixtures/prefilter-vectors.json` (75 golden vectors). They are generated from [`stillcent-intelligence`](https://github.com/stillcent/stillcent-intelligence) via:

```sh
python ../stillcent-intelligence/scripts/sync_native_assets.py --check --target ios
```

Do not copy runtime code from [`stillcent-android`](https://github.com/stillcent/stillcent-android) or commit real personal alert messages into this repository.

## Documentation

- [Architecture & processing transparency](docs/architecture.md)
- [UX & UI design specification](docs/ux-spec.md)
- [Privacy and security](docs/privacy-and-security.md)
- [Shortcuts automation setup](docs/shortcuts-setup.md)
- [Physical-device validation](docs/device-validation.md)
- [CI, branching, and releasing](docs/releasing.md)
- [Agent and contributor invariants](AGENTS.md)
- [Contributing guide](CONTRIBUTING.md)
- [Security reporting policy](SECURITY.md)

## Copyright

Copyright © 2026 Manish Aradwad. All rights reserved. This repository is not open source at this time.
