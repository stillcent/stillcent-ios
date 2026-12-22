import Foundation
import SwiftUI
import UserNotifications
import XCTest

@testable import StillCent

@MainActor
final class DirectionBSettingsAndPhase5Tests: XCTestCase {
    func testAppearanceModeRoundTripPersistenceAndColorSchemeMapping() throws {
        let suiteName = "DirectionBPhase5Tests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .auto)
        XCTAssertNil(AppAppearanceMode.auto.preferredColorScheme)
        XCTAssertEqual(AppAppearanceMode.light.preferredColorScheme, .light)
        XCTAssertEqual(AppAppearanceMode.dark.preferredColorScheme, .dark)

        for mode in AppAppearanceMode.allCases {
            AppearanceSettings.setMode(mode, in: defaults)
            XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), mode)
        }

        AppearanceSettings.reset(in: defaults)
        XCTAssertEqual(AppearanceSettings.currentMode(in: defaults), .auto)
    }

    func testPrimaryCurrencyConfirmationAndStrictSpanSettingsRoundTrip() throws {
        let suiteName = "DirectionBPhase5CurrencyTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        let initialCurrency = PrimaryCurrencySettings.snapshot(in: defaults)
        XCTAssertFalse(initialCurrency.isConfirmed)
        XCTAssertEqual(initialCurrency.currentCode, "INR")

        PrimaryCurrencySettings.confirm("usd", in: defaults)
        let confirmed = PrimaryCurrencySettings.snapshot(in: defaults)
        XCTAssertTrue(confirmed.isConfirmed)
        XCTAssertEqual(confirmed.confirmedCode, "USD")
        XCTAssertEqual(confirmed.enabledProfiles, ["core-en"])

        XCTAssertFalse(ExtractionValidationSettings.isStrictSpanCoordinatesEnabled(in: defaults))
        defaults.set(true, forKey: ExtractionValidationSettings.strictSpanCoordinatesKey)
        XCTAssertTrue(ExtractionValidationSettings.isStrictSpanCoordinatesEnabled(in: defaults))
        ExtractionValidationSettings.reset(in: defaults)
        XCTAssertFalse(ExtractionValidationSettings.isStrictSpanCoordinatesEnabled(in: defaults))
    }

    func testStorageDiagnosticAggregatesLocalInboxCountsAccurately() {
        let counts = StorageDiagnostic.from(statuses: [
            .pending,
            .processing,
            .needsReview,
            .needsReview,
            .imported,
            .imported,
            .imported,
            .rejected,
            .duplicate,
        ])

        XCTAssertEqual(counts.pending, 2)
        XCTAssertEqual(counts.needsReview, 2)
        XCTAssertEqual(counts.imported, 3)
        XCTAssertEqual(counts.rejected, 1)
        XCTAssertEqual(counts.duplicates, 1)

        let message = DiagnosticsView.retryStatusMessage(
            retried: 2,
            before: StorageDiagnostic(pending: 1, needsReview: 1, imported: 0, rejected: 0, duplicates: 0),
            after: StorageDiagnostic(pending: 0, needsReview: 0, imported: 1, rejected: 1, duplicates: 0)
        )
        XCTAssertEqual(
            message,
            SettingsView.retryStatusMessage(
                retried: 2,
                before: StorageDiagnostic(pending: 1, needsReview: 1, imported: 0, rejected: 0, duplicates: 0),
                after: StorageDiagnostic(pending: 0, needsReview: 0, imported: 1, rejected: 1, duplicates: 0)
            )
        )
        XCTAssertTrue(message.contains("Retried 2 saved alerts locally."))
        XCTAssertTrue(message.contains("1 imported."))
        XCTAssertTrue(message.contains("1 cleared as non-transaction."))
    }

    func testNotificationPermissionRowVisibilityAndModeSpecificCopy() {
        XCTAssertFalse(SettingsView.showsNotificationPermissionRow(for: .manual))
        XCTAssertTrue(SettingsView.showsNotificationPermissionRow(for: .dailyPrompt))
        XCTAssertTrue(SettingsView.showsNotificationPermissionRow(for: .instant))

        let instantAuthorized = SettingsView.notificationStatusDetail(for: .authorized, mode: .instant)
        let dailyAuthorized = SettingsView.notificationStatusDetail(for: .authorized, mode: .dailyPrompt)
        XCTAssertNotEqual(instantAuthorized, dailyAuthorized)
        XCTAssertTrue(instantAuthorized.contains("instant"))
        XCTAssertTrue(instantAuthorized.contains("No amounts or alert text"))
        XCTAssertTrue(dailyAuthorized.contains("reminders"))

        let instantDenied = SettingsView.notificationStatusDetail(for: .denied, mode: .instant)
        let dailyDenied = SettingsView.notificationStatusDetail(for: .denied, mode: .dailyPrompt)
        XCTAssertNotEqual(instantDenied, dailyDenied)
        XCTAssertTrue(instantDenied.contains("instant"))
        XCTAssertFalse(instantDenied.contains("daily Sync Now"))
        XCTAssertTrue(dailyDenied.contains("daily Sync Now"))

        let instantNotDetermined = SettingsView.notificationStatusDetail(for: .notDetermined, mode: .instant)
        let dailyNotDetermined = SettingsView.notificationStatusDetail(for: .notDetermined, mode: .dailyPrompt)
        XCTAssertNotEqual(instantNotDetermined, dailyNotDetermined)
        XCTAssertTrue(instantNotDetermined.contains("instant"))
        XCTAssertFalse(instantNotDetermined.contains("daily Sync Now"))
        XCTAssertTrue(dailyNotDetermined.contains("daily Sync Now"))
    }

    func testPrimaryCurrencySMSHeavyAndIndianClassification() {
        let expectedSMSHeavy: Set<String> = [
            "INR", "AED", "SAR", "ZAR", "PHP", "IDR", "MYR", "THB", "VND", "TRY", "KRW",
        ]
        let expectedGlobal: Set<String> = [
            "USD", "EUR", "GBP", "CAD", "AUD", "NZD", "CHF", "SEK", "NOK", "DKK", "PLN",
            "CZK", "HUF", "RON", "JPY", "HKD", "SGD", "TWD", "ILS", "BRL", "MXN", "CNY",
        ]

        XCTAssertEqual(PrimaryCurrencySettings.smsHeavyCurrencies, expectedSMSHeavy)
        XCTAssertEqual(
            Set(PrimaryCurrencySettings.supportedCodes),
            expectedSMSHeavy.union(expectedGlobal)
        )

        for code in expectedSMSHeavy {
            XCTAssertTrue(PrimaryCurrencySettings.isSMSHeavyCurrency(code), code)
            XCTAssertTrue(PrimaryCurrencySettings.isSMSHeavyCurrency(" \(code.lowercased()) "), code)
        }
        for code in expectedGlobal {
            XCTAssertFalse(PrimaryCurrencySettings.isSMSHeavyCurrency(code), code)
        }
        XCTAssertFalse(PrimaryCurrencySettings.isSMSHeavyCurrency("XXX"))
        XCTAssertFalse(PrimaryCurrencySettings.isSMSHeavyCurrency(""))

        XCTAssertTrue(PrimaryCurrencySettings.isIndianCurrency("INR"))
        XCTAssertTrue(PrimaryCurrencySettings.isIndianCurrency(" inr "))
        XCTAssertFalse(PrimaryCurrencySettings.isIndianCurrency("USD"))
        XCTAssertFalse(PrimaryCurrencySettings.isIndianCurrency("AED"))
    }

    func testAlertSourceSettingsCurrencyDefaultsExplicitOverridesAndReset() throws {
        let suiteName = "DirectionBPhase5AlertSources-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        defer { defaults.removePersistentDomain(forName: suiteName) }

        // Unset default follows primary currency (default INR -> true).
        XCTAssertTrue(AlertSourceSettings.isBankSMSEnabled(in: defaults))
        XCTAssertFalse(AlertSourceSettings.isBankSMSExplicitlyConfigured(in: defaults))

        // Confirming a global currency resolves default to false before explicit configuration.
        PrimaryCurrencySettings.confirm("USD", in: defaults)
        XCTAssertFalse(AlertSourceSettings.isBankSMSEnabled(in: defaults))

        // applyDefaultIfUnset persists currency default without setting explicit override.
        AlertSourceSettings.applyDefaultIfUnset(for: "USD", in: defaults)
        XCTAssertFalse(AlertSourceSettings.isBankSMSEnabled(in: defaults))
        XCTAssertFalse(AlertSourceSettings.isBankSMSExplicitlyConfigured(in: defaults))

        // Changing currency while unset updates the stored default.
        AlertSourceSettings.applyDefaultIfUnset(for: "AED", in: defaults)
        XCTAssertTrue(AlertSourceSettings.isBankSMSEnabled(in: defaults))
        XCTAssertFalse(AlertSourceSettings.isBankSMSExplicitlyConfigured(in: defaults))

        // Explicit user toggle ON is preserved across currency changes.
        AlertSourceSettings.setBankSMSEnabled(true, in: defaults)
        XCTAssertTrue(AlertSourceSettings.isBankSMSEnabled(in: defaults))
        XCTAssertTrue(AlertSourceSettings.isBankSMSExplicitlyConfigured(in: defaults))
        AlertSourceSettings.applyDefaultIfUnset(for: "EUR", in: defaults)
        XCTAssertTrue(AlertSourceSettings.isBankSMSEnabled(in: defaults))

        // Explicit user toggle OFF is preserved across currency changes to SMS-heavy markets.
        AlertSourceSettings.setBankSMSEnabled(false, in: defaults)
        XCTAssertFalse(AlertSourceSettings.isBankSMSEnabled(in: defaults))
        AlertSourceSettings.applyDefaultIfUnset(for: "INR", in: defaults)
        XCTAssertFalse(AlertSourceSettings.isBankSMSEnabled(in: defaults))

        // Reset clears both keys and falls back to current primary currency.
        PrimaryCurrencySettings.confirm("INR", in: defaults)
        AlertSourceSettings.reset(in: defaults)
        XCTAssertFalse(AlertSourceSettings.isBankSMSExplicitlyConfigured(in: defaults))
        XCTAssertTrue(AlertSourceSettings.isBankSMSEnabled(in: defaults))
    }
}
