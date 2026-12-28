# Physical-Device Validation

Run this checklist on a signed, Apple Intelligence-capable iPhone before treating automatic Shortcuts ingestion or on-device extraction as release-ready. Never record, screenshot, or share real message bodies, senders, prompts, or extracted values outside the device.

## Prerequisites

- Physical Apple Intelligence-capable iPhone running iOS 26+ (and an iOS 27+ device when validating 1-tap iCloud Shortcut links and the `Notification` trigger).
- iPhone and Siri languages aligned to supported English (`en-US` model check); iPhone Region may remain anywhere.
- Local signing configured in ignored `Config/Signing.local.xcconfig` (`DEVELOPMENT_TEAM` and `PRODUCT_BUNDLE_IDENTIFIER`). Note that `Config/Signing.local.xcconfig` often overrides `PRODUCT_BUNDLE_IDENTIFIER` (e.g. with a `.dev` suffix) for local Xcode testing; when authoring or testing production iCloud Shortcut links on iOS 27+, build with `PRODUCT_BUNDLE_IDENTIFIER = com.stillcent` (from [Config/App.xcconfig](../Config/App.xcconfig)) — and after changing any AppIntent `parameterSummary`, clean the build folder, reinstall, and open the app once so Shortcuts re-indexes all exposed parameters.

## Currency-Aware Onboarding & Bank SMS Toggle Matrix

1. **Global currency onboarding (e.g. `USD` or `EUR`):**
   - Select `USD` on **Onboarding** page 3 (`Choose your primary currency`) and advance to page 4 (`Turn on automatic capture`).
   - Confirm **Bank SMS** is hidden, **Banking & Wallet Notifications** (no `"UPI"` mention) appears alongside **Apple Pay**, and the plain note *"Get bank alerts over SMS too? You can enable Bank SMS anytime in Settings."* appears below the card (not a tappable link).
   - Finish onboarding and open **Settings → Automations & Sync**: verify **Bank SMS Alerts** is **OFF**, `Automation Setup` omits the Bank SMS card and pill, and triggering a synthetic `.sms` Shortcut returns `ignored_disabled_channel` (*"Bank SMS capture is turned off in StillCent Settings."*) without writing to the store, while `.appNotification` alerts still queue.
   - Toggle **Bank SMS Alerts** **ON** in Settings (or inside **Automation Setup**): verify the Bank SMS card and pill appear immediately and changing primary currency later does not override the explicit toggle.
2. **SMS-heavy currency onboarding (e.g. `INR` or `AED`):**
   - Select `INR` on page 3 and verify page 4 shows **Apple Pay**, **Bank & UPI Notifications**, and **Bank SMS** (select `AED` to verify **Banking & Wallet Notifications** + **Bank SMS**).
   - Finish onboarding and verify **Bank SMS Alerts** defaults **ON** in Settings.

## iOS 26 vs. iOS 27+ Shortcuts Onboarding & Setup Matrix

1. **iOS 26 (simulator or physical iPhone):**
   - Walk through **Onboarding** page 4 (`Turn on automatic capture`) and **Settings → Automation Setup**.
   - With **Bank SMS Alerts** ON, confirm **Apple Pay** and **Bank SMS** appear first with direct manual setup steps, and **App Notifications** displays the `REQUIRES iOS 27+` badge (`iOS 27+` in onboarding) without dead-end instructions.
   - Confirm skipping Shortcuts during onboarding reaches Home cleanly with `+ Add` amount-first manual entry working end-to-end (App Store Review Guideline 2.1 check).
   - Trigger an Apple Pay or Bank SMS automation and verify `ShortcutConnectionStatusBanner` in **Settings → Automation Setup** flips from `Waiting for first alert…` (`READY`) to `Connected` (`LIVE`) with the matching channel pill checked.
2. **iOS 27+ physical iPhone (using the iCloud Shortcut links in `ShortcutTemplates.swift`):**
   - Tap **Add to Shortcuts ↗** (**Apple Pay** / **App Notifications**) and **Add INR ↗** / **Add Rs ↗** / **Add ₹ ↗** (**Bank SMS**, when enabled) and confirm iOS opens Apple's native **Add Shortcut** sheet with the inline **`Automation`** trigger (`Wallet` / `Notification` / `Message`) and StillCent intent pre-wired.
   - Expand the blue **`(⌄)`** chevron on each StillCent action and verify all optional parameters are visible (`Counterparty / Merchant`, `Card or Pass`, `Currency`; or `Notification Title`, `Notification Subtitle`, `Sender`, `Received At`, `Source Application`) alongside **`Show When Run`**.
   - Follow the post-import checklist on each imported shortcut: toggle **`Automation` ON**, choose cards/apps/SMS keyword, keep **`Notify` OFF** and **`Show When Run` OFF**, and allow running when locked / tap **Always Allow** if prompted on first run.
   - Trigger a real or synthetic notification containing `Title`, `Subtitle`, and `Notification Body`; confirm it canonicalizes to `[<App>]\n<Title>\n<Subtitle>\n<Body>` (omitting duplicate/empty lines) and flips `ShortcutConnectionStatusBanner` to `Connected` with the **Notifications** pill checked.
   - Confirm skipping Shortcuts during onboarding reaches Home cleanly and `+ Add` amount-first manual entry works without any Shortcuts installed.

## Pipeline and Shortcuts Matrix

1. **First run & currency:** Install and launch StillCent once, complete onboarding, and confirm your primary currency.
2. **Initial Shortcuts proof:** Follow [shortcuts-setup.md](shortcuts-setup.md) to set up Apple Pay, App Notifications (iOS 27+), and/or a sender-free Message shortcut/automation (`Message Contains → debited`, passing `Shortcut Input → Content` to `Import Transaction Alert` with **`Show When Run` OFF**).
3. **End-to-end transaction routing (synthetic alerts from another phone):**
   - **Unlinked account (first time):** Confirm the alert opens **Confirm Transaction** (`account_resolution_unresolved`), and confirming atomically creates the `Transaction`, `Account`, and confirmed `SmsAccountAlias`.
   - **Linked account (outside 5 minutes):** Send a second valid `posted` alert for the same account more than 300 seconds later; confirm it auto-saves directly into **Transactions** without creating an `SmsReviewCase`.
   - **5-minute duplicate (`<= 300` seconds):** Send an identical-amount/direction alert for the same linked account within 300 seconds; confirm it routes to **Confirm Transaction** (`duplicate_possible`) instead of auto-saving.
   - **Cross-source merge:** Trigger an Apple Pay tap followed by a matching bank notification/SMS and verify they merge onto one transaction without double-counting.
4. **Tombstone privacy checks:**
   - Send a synthetic OTP or collect-request alert; confirm `SmsPrefilter` discards it as `tombstoned_excluded` with an empty body and no transaction.
   - Send a synthetic non-transaction balance/statement alert; confirm `FoundationSmsExtractor` `none` discards it as `tombstoned_none` with an empty body and redacted analysis/request JSON.
5. **Production-like Bank SMS triggers (when Bank SMS Alerts is ON):** Install separate sender-free automations for `Rs`, `INR`, and `₹`, and verify overlapping matches within 15 seconds coalesce cleanly.
6. **Sync modes, Live Activity & locked-device recovery:**
   - Test **Manual**, **Daily** (count-only reminder), and **Instant** modes in **Settings → Automations & Sync**, verifying notifications and the foreground sync Live Activity show only counts/stages — never amounts or counterparties.
   - Lock the iPhone (after first unlock since reboot) and send a synthetic alert; confirm Shortcuts saves it without unlocking, and opening StillCent processes the queued item.
   - Disable Apple Intelligence (or force-quit mid-drain), send a synthetic alert, re-enable Apple Intelligence, and open **Processing Details** (`AlertProcessingDetailView`) to inspect `Decision Trace`, stored attempt metadata, and retry behavior.

## Store-Recovery, Backup, and Migration Checks

1. Launch a Debug build with `--ui-testing-store-unavailable` and verify **Local store unavailable** blocks UI and Shortcut imports without deleting or replacing existing store files. Remove the launch argument and relaunch to confirm clean recovery.
2. Open **Settings → Privacy & Data → Export & Backup** and verify **Export CSV** (posted transactions), **Export Local Backup** (`stillcent.local-backup/1` JSON via Files), and **Restore Local Backup** (idempotent re-import skips existing records, invalid/corrupt files fail closed, and restore is disabled during active sync).
3. Verify `SchemaMigrationTests` passes in Xcode / GitHub Actions CI so consecutive `StillCentSchemaV1`..`V8` stores migrate forward without data loss.
