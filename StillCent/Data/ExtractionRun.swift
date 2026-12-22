import Foundation
import SwiftData

/// A local, owner-visible snapshot of one historical parser attempt.
///
/// `exactInstructions`, `exactRequest`, and the draft fields are sensitive financial
/// evidence. They belong only in the protected SwiftData store and must never be logged.
@Model
final class ExtractionRun {
    @Attribute(.unique) var id: UUID
    var alertID: UUID
    var attemptIndex: Int
    var startedAt: Date
    var responseReceivedAt: Date?
    var completedAt: Date?
    var parserName: String
    var contractVersion: String
    var profileVersion: String
    var localeIdentifier: String
    var localeWasSupported: Bool?
    var supportedLanguageIdentifiersRawValue: String
    var exactInstructions: String
    var exactRequest: String
    var draftClassificationRawValue: String?
    var draftDirection: String?
    var draftAmountText: String?
    var draftMerchant: String?
    var draftAccountLabel: String?
    var draftOccurredAtText: String?
    var draftCurrencyCode: String?
    var validationClassificationStateRawValue: String?
    var validationDirectionStateRawValue: String?
    var validationAmountStateRawValue: String?
    var validationMerchantStateRawValue: String?
    var validationAccountStateRawValue: String?
    var validationDateStateRawValue: String?
    var validationOutcomeRawValue: String?
    var safeResultCode: String?
    var terminalDispositionRawValue: String?
    var acceptedTransactionID: UUID?
    var acceptedAmountMinorUnits: Int64?
    var acceptedCurrencyCode: String?
    var acceptedDirectionRawValue: String?
    var acceptedMerchant: String?
    var acceptedAccountLabel: String?
    var acceptedOccurredAt: Date?
    var acceptedReviewStateRawValue: String?
    var acceptedAmountEvidenceText: String?
    var acceptedDateEvidenceText: String?

    init(
        id: UUID = UUID(),
        alertID: UUID,
        attemptIndex: Int,
        startedAt: Date,
        parserName: String,
        contractVersion: String,
        profileVersion: String,
        localeIdentifier: String,
        localeWasSupported: Bool? = nil,
        supportedLanguageIdentifiers: [String] = [],
        exactInstructions: String,
        exactRequest: String
    ) {
        self.id = id
        self.alertID = alertID
        self.attemptIndex = attemptIndex
        self.startedAt = startedAt
        self.parserName = parserName
        self.contractVersion = contractVersion
        self.profileVersion = profileVersion
        self.localeIdentifier = localeIdentifier
        self.localeWasSupported = localeWasSupported
        self.supportedLanguageIdentifiersRawValue = Array(Set(supportedLanguageIdentifiers))
            .sorted()
            .joined(separator: "\n")
        self.exactInstructions = exactInstructions
        self.exactRequest = exactRequest
    }
}
