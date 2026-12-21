import Foundation
import SwiftData

/// Preserved historical deterministic filter trace for migrated V4..V7 stores.
@Model
final class DeterministicFilterRun {
    @Attribute(.unique) var id: UUID
    var alertID: UUID
    var evaluationIndex: Int
    var evaluatedAt: Date
    var rulesVersion: String
    var decisionRawValue: String
    var rejectionCodeRawValue: String?
    var completedStagesRawValue: String
    var senderWasUsed: Bool
    var stagesJSON: String
    var extractionRunID: UUID?

    init(
        id: UUID = UUID(),
        alertID: UUID,
        evaluationIndex: Int,
        evaluatedAt: Date,
        rulesVersion: String,
        decisionRawValue: String,
        rejectionCodeRawValue: String?,
        completedStages: [String],
        senderWasUsed: Bool,
        stagesJSON: String,
        extractionRunID: UUID? = nil
    ) {
        self.id = id
        self.alertID = alertID
        self.evaluationIndex = evaluationIndex
        self.evaluatedAt = evaluatedAt
        self.rulesVersion = rulesVersion
        self.decisionRawValue = decisionRawValue
        self.rejectionCodeRawValue = rejectionCodeRawValue
        self.completedStagesRawValue = completedStages.joined(separator: "\n")
        self.senderWasUsed = senderWasUsed
        self.stagesJSON = stagesJSON
        self.extractionRunID = extractionRunID
    }
}
