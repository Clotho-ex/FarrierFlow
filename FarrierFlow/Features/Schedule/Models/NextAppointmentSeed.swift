import Foundation
import SwiftData

nonisolated struct NextAppointmentSeed: Equatable {
    let barnID: PersistentIdentifier
    let horseIDs: Set<PersistentIdentifier>
    let startDate: Date
    let hasFollowUpSuggestion: Bool
    let unbookedFollowUp: UnbookedFollowUpReference?
    let originalSuggestedStart: Date?

    init(barnID: PersistentIdentifier, horseIDs: Set<PersistentIdentifier>, startDate: Date,
         hasFollowUpSuggestion: Bool, unbookedFollowUp: UnbookedFollowUpReference? = nil,
         originalSuggestedStart: Date? = nil) {
        self.barnID = barnID
        self.horseIDs = horseIDs
        self.startDate = startDate
        self.hasFollowUpSuggestion = hasFollowUpSuggestion
        self.unbookedFollowUp = unbookedFollowUp
        self.originalSuggestedStart = originalSuggestedStart
    }
}
