import SwiftData

nonisolated enum VisitDraftViolation: Error, Equatable {
    case unknownOutcome
    case duplicateHorse
    case notServicedHorseHasWorkItems
    case invalidWorkItem(WorkItemDraftViolation)
    case pendingOutcomePreventsCompletion
    case servicedHorseRequiresWorkItem
}

nonisolated enum VisitRules {
    static func outcome(for rawValue: String) -> Result<VisitOutcome, VisitDraftViolation> {
        guard let outcome = VisitOutcome(rawValue: rawValue) else {
            return .failure(.unknownOutcome)
        }
        return .success(outcome)
    }

    static func progressViolation(in draft: VisitDraft) -> VisitDraftViolation? {
        guard Set(draft.horses.map(\.horseID)).count == draft.horses.count else {
            return .duplicateHorse
        }
        for horse in draft.horses {
            if let violation = WorkItemRules.violation(in: horse.workItems) {
                return .invalidWorkItem(violation)
            }
        }
        return nil
    }

    static func completionViolation(in draft: VisitDraft) -> VisitDraftViolation? {
        if let violation = progressViolation(in: draft) {
            return violation
        }
        guard !draft.horses.contains(where: { $0.outcome == .pending }) else {
            return .pendingOutcomePreventsCompletion
        }
        if draft.horses.contains(where: { $0.outcome == .notServiced && !$0.workItems.isEmpty }) {
            return .notServicedHorseHasWorkItems
        }
        guard draft.horses.allSatisfy({
            $0.outcome != .serviced || !$0.workItems.isEmpty
        }) else {
            return .servicedHorseRequiresWorkItem
        }
        return nil
    }

    static func correctionViolation(in draft: VisitDraft) -> VisitDraftViolation? {
        if let violation = progressViolation(in: draft) { return violation }
        if draft.horses.contains(where: { $0.outcome == .pending }) { return .pendingOutcomePreventsCompletion }
        if draft.horses.contains(where: { $0.outcome == .notServiced && !$0.workItems.isEmpty }) {
            return .notServicedHorseHasWorkItems
        }
        if draft.horses.contains(where: { $0.outcome == .serviced && $0.workItems.isEmpty }) {
            return .servicedHorseRequiresWorkItem
        }
        return nil
    }
}
