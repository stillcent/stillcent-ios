import Foundation
import XCTest

@testable import StillCent

@MainActor
final class SmsReviewProjectionTests: XCTestCase {
    private let source = "🔔 INR 1,250.00 debited from XX1234 at Café"

    func testGroundedProposalPreservesScalarSpansReceiptTimeAndAccountStatuses() throws {
        let unresolved = try XCTUnwrap(
            SmsReviewProjection.parse(resultJSON: try resultJSON(), source: source)
        )
        XCTAssertEqual(unresolved.amountMinorUnits, 125_000)
        XCTAssertEqual(unresolved.amountSpan.text, "INR 1,250.00")
        XCTAssertEqual(unresolved.accountSpan?.text, "XX1234")
        XCTAssertEqual(unresolved.counterpartySpan?.text, "Café")
        XCTAssertEqual(unresolved.duplicateIdempotencyKey, "source-id")
        XCTAssertEqual(unresolved.duplicateSourceEventKey, "event-id")
        XCTAssertEqual(
            Int64(unresolved.receiptTimestamp.timeIntervalSince1970 * 1_000),
            123_456_789
        )

        let resolvedAccountID = UUID()
        let unique = try XCTUnwrap(
            SmsReviewProjection.parse(
                resultJSON: try resultJSON(
                    accountStatus: "uniquely_resolved",
                    matchCount: 1,
                    accountID: resolvedAccountID.uuidString.lowercased(),
                    matchedAliasHash: CanonicalJSON.sha256("suffix:1234")
                ),
                source: source
            )
        )
        XCTAssertEqual(unique.accountStatus, "uniquely_resolved")
        XCTAssertEqual(unique.resolvedAccountID, resolvedAccountID)

        let ambiguous = try XCTUnwrap(
            SmsReviewProjection.parse(
                resultJSON: try resultJSON(accountStatus: "ambiguous", matchCount: 2),
                source: source
            )
        )
        XCTAssertEqual(ambiguous.accountStatus, "ambiguous")
        XCTAssertNil(ambiguous.resolvedAccountID)
    }

    func testProposalRejectsFloatingPointContractIntegersAndSemanticDisagreements() throws {
        let valid = try resultJSON()
        XCTAssertNil(
            SmsReviewProjection.parse(
                resultJSON: valid.replacingOccurrences(
                    of: "\"minor_units\":125000",
                    with: "\"minor_units\":125000.0"
                ),
                source: source
            )
        )
        XCTAssertNil(
            SmsReviewProjection.parse(
                resultJSON: valid.replacingOccurrences(
                    of: "\"epoch_ms\":123456789",
                    with: "\"epoch_ms\":123456789.0"
                ),
                source: source
            )
        )
        XCTAssertNil(
            SmsReviewProjection.parse(
                resultJSON: try resultJSON(amount: 125_001),
                source: source
            )
        )
    }

    func testProposalRejectsUnknownStatusesInvalidAliasesAndBrokenFingerprints() throws {
        let valid = try resultJSON()
        let validFingerprint = CanonicalJSON.sha256("125000\0INR\0debit\0\0123456789")

        let invalidMutations: [(String, String)] = [
            ("\"status\":\"blocked\"", "\"status\":\"eligible\""),
            ("\"status\":\"unresolved\"", "\"status\":\"guessed\""),
            ("\"status\":\"clear\"", "\"status\":\"unknown\""),
            ("\"provenance\":\"platform_received\"", "\"provenance\":\"inferred\""),
            ("\"match_count\":0", "\"match_count\":1"),
            ("\"transaction_fingerprint\":\"\(validFingerprint)\"", "\"transaction_fingerprint\":\"bad\""),
            ("\"normalized_reference\":\"suffix:1234\"", "\"normalized_reference\":\"1234\""),
            ("\"matched_alias_hash\":null", "\"matched_alias_hash\":\"\(CanonicalJSON.sha256("suffix:1234"))\""),
        ]
        for (target, replacement) in invalidMutations {
            XCTAssertNil(
                SmsReviewProjection.parse(
                    resultJSON: valid.replacingOccurrences(of: target, with: replacement),
                    source: source
                ),
                "Expected rejection for replacement \(replacement)"
            )
        }

        var missingAssessment = try XCTUnwrap(
            JSONSerialization.jsonObject(with: Data(valid.utf8)) as? [String: Any]
        )
        missingAssessment["duplicate_assessment"] = NSNull()
        XCTAssertNil(
            SmsReviewProjection.parse(
                resultJSON: String(
                    decoding: try JSONSerialization.data(withJSONObject: missingAssessment),
                    as: UTF8.self
                ),
                source: source
            )
        )
    }

    func testCreditProposalWithNeutralPaymentWordsPassesParse() throws {
        let creditSource = "Payment of Rs.1,500.00 received towards your Credit Card XX1234."
        let amountRange = try XCTUnwrap(creditSource.range(of: "Rs.1,500.00"))
        let directionRange = try XCTUnwrap(creditSource.range(of: "Payment of Rs.1,500.00 received"))
        let accountRange = try XCTUnwrap(creditSource.range(of: "XX1234"))

        let json = try resultJSON(
            amount: 150_000,
            direction: "credit",
            counterparty: nil,
            amountSpan: span(
                creditSource[..<amountRange.lowerBound].unicodeScalars.count,
                creditSource[..<amountRange.upperBound].unicodeScalars.count,
                "Rs.1,500.00"
            ),
            directionSpan: span(
                creditSource[..<directionRange.lowerBound].unicodeScalars.count,
                creditSource[..<directionRange.upperBound].unicodeScalars.count,
                "Payment of Rs.1,500.00 received"
            ),
            accountSpan: span(
                creditSource[..<accountRange.lowerBound].unicodeScalars.count,
                creditSource[..<accountRange.upperBound].unicodeScalars.count,
                "XX1234"
            ),
            includeCounterparty: false
        )
        let proposal = try XCTUnwrap(SmsReviewProjection.parse(resultJSON: json, source: creditSource))
        XCTAssertEqual(proposal.direction, "credit")
        XCTAssertEqual(proposal.amountMinorUnits, 150_000)
    }

    func testRetainedEvidenceRoundTrip() throws {
        let noAccountSource = "Alert: INR 75.00 at Demo Cafe"
        let amountSpan = try UnicodeScalarSpan(
            source: noAccountSource,
            startScalar: 7,
            endScalar: 16,
            text: "INR 75.00"
        )

        let partial = SmsReviewPartialField(
            field: .amount,
            sourceSpan: amountSpan,
            normalizedValue: .amount(SmsNormalizedAmountValue(minorUnits: 7_500, currency: "INR")),
            validationState: .valid,
            originatingStage: "normalization"
        )
        let encodedPartial = try JSONEncoder().encode(partial)
        let decodedPartial = try JSONDecoder().decode(SmsReviewPartialField.self, from: encodedPartial)
        XCTAssertEqual(decodedPartial, partial)

        let retainedObject = SmsReviewProjection.retainedEvidenceJSONObject(
            furthestStage: "extractor_validation",
            slmFields: [partial],
            analysis: nil,
            source: noAccountSource
        )
        let envelopeData = try JSONSerialization.data(
            withJSONObject: [
                "receipt_timestamp": [
                    "epoch_ms": 123_456_789,
                    "provenance": "platform_received",
                    "read_only": true,
                ],
                "retained_evidence": retainedObject,
            ] as [String: Any]
        )
        let envelopeJSON = String(decoding: envelopeData, as: UTF8.self)
        let parsedRetained = SmsReviewProjection.parseRetainedEvidence(
            resultJSON: envelopeJSON,
            analysisJSON: nil,
            operationConfigurationJSON: nil,
            source: noAccountSource,
            fallbackPrimaryCurrency: "INR"
        )
        XCTAssertEqual(parsedRetained.furthestStage, "extractor_validation")
        XCTAssertEqual(parsedRetained.receiptTimestampEpochMilliseconds, 123_456_789)
        XCTAssertEqual(parsedRetained.slmFields[.amount], partial)

        let tamperedRetained = SmsReviewProjection.parseRetainedEvidence(
            resultJSON: envelopeJSON,
            analysisJSON: nil,
            operationConfigurationJSON: nil,
            source: "Completely different SMS body"
        )
        XCTAssertTrue(tamperedRetained.slmFields.isEmpty)
    }

    private func resultJSON(
        amount: Any = 125_000,
        epochMilliseconds: Any = 123_456_789,
        direction: String = "debit",
        counterparty: String? = "café",
        amountSpan: [String: Any]? = nil,
        directionSpan: [String: Any]? = nil,
        accountSpan: [String: Any]? = nil,
        counterpartySpan: [String: Any]? = nil,
        includeCounterparty: Bool = true,
        accountStatus: String = "unresolved",
        matchCount: Int = 0,
        accountID: String? = nil,
        matchedAliasHash: String? = nil
    ) throws -> String {
        let fingerprint = CanonicalJSON.sha256(
            "\(amount)\0INR\0\(direction)\0\(accountID ?? "")\0\(epochMilliseconds)"
        )
        let counterpartyValue: Any = includeCounterparty ? (counterparty as Any? ?? NSNull()) : NSNull()
        let counterpartySpanValue: Any =
            includeCounterparty ? (counterpartySpan ?? span(38, 42, "Café")) : NSNull()
        let object: [String: Any] = [
            "contract": "stillcent.processing-result/3",
            "status": "blocked",
            "recognition_decision": "posted",
            "semantic_result": [
                "money": ["minor_units": amount, "currency": "INR"],
                "direction": direction,
                "account_reference": "1234",
                "counterparty": counterpartyValue,
                "evidence": [
                    "amount": amountSpan ?? span(2, 14, "INR 1,250.00"),
                    "direction": directionSpan ?? span(15, 22, "debited"),
                    "account": accountSpan ?? span(28, 34, "XX1234"),
                    "counterparty": counterpartySpanValue,
                ],
            ],
            "receipt_timestamp": [
                "epoch_ms": epochMilliseconds,
                "provenance": "platform_received",
                "read_only": true,
            ],
            "account_resolution": [
                "status": accountStatus,
                "match_count": matchCount,
                "account_id": (accountID as Any?) ?? NSNull(),
                "normalized_reference": "suffix:1234",
                "matched_alias_hash": (matchedAliasHash as Any?) ?? NSNull(),
                "provenance": "stillcent.account-resolution-profile/1",
            ],
            "duplicate_assessment": [
                "status": "clear",
                "idempotency_key": "source-id",
                "source_event_key": "event-id",
                "transaction_fingerprint": fingerprint,
            ],
        ]
        return String(
            decoding: try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys]),
            as: UTF8.self
        )
    }

    private func span(_ start: Int, _ end: Int, _ text: String) -> [String: Any] {
        ["start_scalar": start, "end_scalar": end, "text": text]
    }
}
