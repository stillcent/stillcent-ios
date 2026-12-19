import Foundation
import SwiftUI

nonisolated struct AlertSourceSnapshot: Equatable, Hashable, Sendable {
    let bankSMSEnabled: Bool
    let isBankSMSExplicitlyConfigured: Bool
}

nonisolated enum AlertSourceSettings {
    static let bankSMSEnabledKey = "alertSources.bankSMSEnabled.v1"
    static let bankSMSExplicitlyConfiguredKey = "alertSources.bankSMSExplicit.v1"

    static func defaultBankSMSEnabled(for currencyCode: String) -> Bool {
        PrimaryCurrencySettings.isSMSHeavyCurrency(currencyCode)
    }

    static func snapshot(
        storedBankSMSEnabled: Bool?,
        isExplicitlyConfigured: Bool,
        currencyCode: String
    ) -> AlertSourceSnapshot {
        let resolvedEnabled = storedBankSMSEnabled ?? defaultBankSMSEnabled(for: currencyCode)
        return AlertSourceSnapshot(
            bankSMSEnabled: resolvedEnabled,
            isBankSMSExplicitlyConfigured: isExplicitlyConfigured
        )
    }

    static func snapshot(in defaults: UserDefaults = .standard) -> AlertSourceSnapshot {
        let currencyCode = PrimaryCurrencySettings.snapshot(in: defaults).currentCode
        let storedEnabled = defaults.object(forKey: bankSMSEnabledKey) as? Bool
        let isExplicit = defaults.bool(forKey: bankSMSExplicitlyConfiguredKey)
        return snapshot(
            storedBankSMSEnabled: storedEnabled,
            isExplicitlyConfigured: isExplicit,
            currencyCode: currencyCode
        )
    }

    static func isBankSMSEnabled(in defaults: UserDefaults = .standard) -> Bool {
        snapshot(in: defaults).bankSMSEnabled
    }

    static var isBankSMSEnabled: Bool {
        isBankSMSEnabled(in: .standard)
    }

    static func isBankSMSExplicitlyConfigured(in defaults: UserDefaults = .standard) -> Bool {
        defaults.bool(forKey: bankSMSExplicitlyConfiguredKey)
    }

    static func setBankSMSEnabled(_ enabled: Bool, in defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: bankSMSEnabledKey)
        defaults.set(true, forKey: bankSMSExplicitlyConfiguredKey)
    }

    static func applyDefaultIfUnset(for currencyCode: String, in defaults: UserDefaults = .standard) {
        guard !defaults.bool(forKey: bankSMSExplicitlyConfiguredKey) else { return }
        defaults.set(defaultBankSMSEnabled(for: currencyCode), forKey: bankSMSEnabledKey)
    }

    static func reset(in defaults: UserDefaults = .standard) {
        defaults.removeObject(forKey: bankSMSEnabledKey)
        defaults.removeObject(forKey: bankSMSExplicitlyConfiguredKey)
    }
}

@propertyWrapper
struct AlertSourceState: DynamicProperty {
    @AppStorage(AlertSourceSettings.bankSMSEnabledKey) private var storedBankSMSEnabled: Bool?
    @AppStorage(AlertSourceSettings.bankSMSExplicitlyConfiguredKey) private var isExplicit = false
    @PrimaryCurrencyState private var primaryCurrency

    var wrappedValue: AlertSourceSnapshot {
        AlertSourceSettings.snapshot(
            storedBankSMSEnabled: storedBankSMSEnabled,
            isExplicitlyConfigured: isExplicit,
            currencyCode: primaryCurrency.currentCode
        )
    }

    var projectedValue: Self { self }

    func setBankSMSEnabled(_ enabled: Bool) {
        storedBankSMSEnabled = enabled
        isExplicit = true
        AlertSourceSettings.setBankSMSEnabled(enabled)
    }
}
