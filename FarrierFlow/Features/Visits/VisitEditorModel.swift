import Foundation
import Observation
import OSLog
import SwiftData

nonisolated enum VisitEditorLoadState: Equatable {
    case loading
    case loaded
    case failed
}

nonisolated enum VisitEditorMode: Equatable {
    case inProgress
    case correction
}

nonisolated struct VisitHorseContext: Equatable {
    let clientID: PersistentIdentifier?
    let clientName: String?
    let safetyNotes: String?
    let scheduledServiceName: String?
}

nonisolated struct VisitWorkRecipient: Identifiable, Equatable {
    let id: PersistentIdentifier
    let horseName: String
    let stableDetails: [VisitHorseRecordingIdentity.Detail]

    func displayName(locale: Locale) -> String {
        stableDetails.compactMap(\.value).reduce(horseName) { name, cue in
            String(localized: "\(name) · \(cue)", locale: locale)
        }
    }
}

nonisolated struct VisitBatchWorkReceipt: Identifiable, Equatable {
    let id: UUID
    let recipients: [VisitWorkRecipient]
    var horseCount: Int { recipients.count }
}

nonisolated struct VisitServiceRemovalReceipt: Identifiable, Equatable {
    let id: UUID
    let recipient: VisitWorkRecipient
    let serviceName: String
}

@MainActor
@Observable
final class VisitEditorModel {
    private static let logger = Logger(
        subsystem: "com.farrierflow.yusufcan.FarrierFlow",
        category: "VisitEditor"
    )

    @ObservationIgnored
    private var context: ModelContext
    @ObservationIgnored
    private let loading: (PersistentIdentifier, ModelContext) throws -> VisitDraft
    @ObservationIgnored
    private let saving: (VisitDraft, ModelContext) throws -> VisitDraft
    @ObservationIgnored
    private let completing: (VisitDraft, Date, ModelContext) throws -> VisitDraft
    @ObservationIgnored
    private let correcting: (VisitDraft, ModelContext) throws -> VisitDraft

    private(set) var loadState: VisitEditorLoadState = .loading
    private(set) var lastSavedDraft: VisitDraft?
    private(set) var hasScheduledAppointment = false
    private(set) var serviceLocationName: String?
    private(set) var serviceLocationAddress: String?
    private(set) var horseContext: [PersistentIdentifier: VisitHorseContext] = [:]
    var draft: VisitDraft?
    private var backgroundSaveErrorPending = false
    private var didCompleteVisit = false
    private var draftBatchWork: DraftBatchWork?
    private var draftServiceRemoval: DraftServiceRemoval?
    var alert: FeatureAlert?

    private struct DraftBatchWork {
        let receipt: VisitBatchWorkReceipt
        let copiedWork: [PersistentIdentifier: [WorkItemDraft]]
    }

    private struct DraftServiceRemoval {
        let receipt: VisitServiceRemovalReceipt
        let removedWork: WorkItemDraft
        let workIndex: Int
        let previousOutcome: VisitOutcome
        let remainingWork: [WorkItemDraft]
        let remainingOutcome: VisitOutcome
    }

    private enum DraftWorkUndoError: Error {
        case serviceUnavailable
    }

    let visitID: PersistentIdentifier
    let mode: VisitEditorMode

    var isDirty: Bool {
        draft != lastSavedDraft
    }

    var recordedServiceCount: Int {
        draft?.horses.reduce(0) { $0 + $1.workItems.count } ?? 0
    }

    var notServicedHorseCount: Int {
        draft?.horses.filter { $0.outcome == .notServiced && $0.workItems.isEmpty }.count ?? 0
    }

    var pendingOutcomeCount: Int {
        draft?.horses.filter { $0.outcome == .pending }.count ?? 0
    }

    var recordedHorseCount: Int {
        draft?.horses.filter(\.hasRecordedOutcome).count ?? 0
    }

    var sharedClientName: String? {
        guard let horses = draft?.horses, !horses.isEmpty,
              let first = horses.first.flatMap({ horseContext[$0.id] }),
              let clientID = first.clientID,
              let name = first.clientName.flatMap(TextNormalization.optional),
              horses.allSatisfy({ horseContext[$0.id]?.clientID == clientID }) else {
            return nil
        }
        return name
    }

    var savedRecordedTotal: VisitRecordedTotal {
        lastSavedDraft?.recordedTotal ?? .none
    }

    var recordingIdentities: [PersistentIdentifier: VisitHorseRecordingIdentity] {
        guard let draft else { return [:] }
        return VisitHorseRecordingIdentity.choices(in: draft, contexts: horseContext)
    }

    var lastBatchWorkReceipt: VisitBatchWorkReceipt? { draftBatchWork?.receipt }
    var lastServiceRemovalReceipt: VisitServiceRemovalReceipt? { draftServiceRemoval?.receipt }

    var canUndoLastBatchWork: Bool {
        guard mode == .inProgress, loadState == .loaded, let draft, let batch = draftBatchWork else { return false }
        return batch.copiedWork.allSatisfy { id, work in
            guard let horse = draft.horses.first(where: { $0.id == id }) else { return false }
            return horse.outcome == .serviced && horse.workItems == work
        }
    }

    var canUndoLastServiceRemoval: Bool {
        guard loadState == .loaded, let draft, let removal = draftServiceRemoval,
              let horse = draft.horses.first(where: { $0.id == removal.receipt.recipient.id })
        else { return false }
        return horse.outcome == removal.remainingOutcome && horse.workItems == removal.remainingWork
    }

    func authorizeHorseEdit(_ visitHorseID: PersistentIdentifier) -> Bool {
        authorizeHorseEdits([visitHorseID])
    }

    private func authorizeHorseEdits(_ visitHorseIDs: [PersistentIdentifier]) -> Bool {
        let reviewed = recordingIdentities
        guard visitHorseIDs.allSatisfy({ reviewed[$0]?.isAmbiguous == false }) else {
            alert = unresolvedHorseAlert
            return false
        }
        do {
            let reading = ModelContext(context.container)
            guard let visit = try reading.existingModel(Visit.self, for: visitID),
                  (visit.completedAt == nil) == (mode == .inProgress) else {
                throw DraftSaveError.changedSinceEditing
            }
            try Self.validateHorseEdits(
                visitHorseIDs, reviewed: reviewed, current: VisitHorseRecordingIdentity.choices(for: visit)
            )
            return true
        } catch {
            alert = FeatureAlert(
                title: "Horse Details Changed",
                message: "If your only changes are for other horses, try saving them first. Close and reopen the visit to review this horse before editing its work."
            )
            return false
        }
    }

    private static func validateHorseEdits(
        _ visitHorseIDs: [PersistentIdentifier],
        reviewed: [PersistentIdentifier: VisitHorseRecordingIdentity],
        current: [PersistentIdentifier: VisitHorseRecordingIdentity]
    ) throws {
        guard visitHorseIDs.allSatisfy({ id in
            current[id]?.isAmbiguous == false && current[id] == reviewed[id]
        }) else {
            throw DraftSaveError.changedSinceEditing
        }
    }

    var canSaveProgress: Bool {
        guard mode == .inProgress, loadState == .loaded, let draft else { return false }
        return isDirty && VisitRules.progressViolation(in: draft) == nil
    }

    var canComplete: Bool {
        guard mode == .inProgress, loadState == .loaded, draft != nil else { return false }
        return completionBlocker == nil
    }

    var completionBlocker: VisitDraftViolation? {
        guard mode == .inProgress, loadState == .loaded, let draft else { return nil }
        return VisitRules.completionViolation(in: draft)
    }

    var correctionBlocker: VisitDraftViolation? {
        guard mode == .correction, let draft else { return nil }
        return VisitRules.correctionViolation(in: draft)
    }

    var canSaveCorrection: Bool {
        guard mode == .correction, loadState == .loaded, let draft else { return false }
        return VisitRules.correctionViolation(in: draft) == nil
    }

    var batchWorkSourceChoices: [VisitBatchWorkChoice] {
        batchWorkSourceChoices(locale: .current)
    }

    func batchWorkSourceChoices(locale: Locale) -> [VisitBatchWorkChoice] {
        guard mode == .inProgress, loadState == .loaded, let draft else { return [] }
        return VisitBatchWorkChoice.sources(in: draft, contexts: horseContext, locale: locale)
    }

    var canApplyWorkToHorses: Bool {
        guard mode == .inProgress, loadState == .loaded, let draft else { return false }
        let identities = recordingIdentities
        guard draft.horses.contains(where: {
            identities[$0.id]?.isAmbiguous == false && VisitRules.batchTargetViolation(for: $0) == nil
        }) else { return false }
        return batchWorkSourceChoices.contains(where: \.isSelectable)
    }

    init(
        visitID: PersistentIdentifier,
        in container: ModelContainer,
        mode: VisitEditorMode = .inProgress,
        loading: @escaping (PersistentIdentifier, ModelContext) throws -> VisitDraft = {
            try VisitEditorModel.loadDraft(visitID: $0, in: $1)
        },
        saving: @escaping (VisitDraft, ModelContext) throws -> VisitDraft = {
            try VisitSaveUseCase.saveProgress(draft: $0, in: $1)
        },
        completing: @escaping (VisitDraft, Date, ModelContext) throws -> VisitDraft = {
            try VisitSaveUseCase.complete(draft: $0, completedAt: $1, in: $2)
        },
        correcting: @escaping (VisitDraft, ModelContext) throws -> VisitDraft = {
            try VisitSaveUseCase.saveCorrection(draft: $0, in: $1)
        }
    ) {
        self.visitID = visitID
        self.mode = mode
        context = ModelContext(container)
        self.loading = loading
        self.saving = saving
        self.completing = completing
        self.correcting = correcting
    }

    func load() {
        loadState = .loading
        do {
            let storedMode = try VisitSaveUseCase.editorMode(visitID: visitID, in: context)
            guard storedMode == mode else {
                throw VisitSaveError.visitUnavailable
            }
            let loadedDraft = try loading(visitID, context)
            guard let visit = try context.existingModel(Visit.self, for: visitID) else {
                throw VisitSaveError.visitUnavailable
            }
            if mode == .inProgress {
                hasScheduledAppointment = visit.appointment != nil
                serviceLocationName = visit.serviceLocationNameSnapshot
                serviceLocationAddress = visit.serviceLocationAddressSnapshot
            }
            draft = loadedDraft
            lastSavedDraft = loadedDraft
            draftBatchWork = nil
            draftServiceRemoval = nil
            horseContext = Self.contexts(for: visit)
            alert = nil
            loadState = .loaded
        } catch {
            loadState = .failed
            Self.logger.error("Failed to load visit editor: \(error, privacy: .public)")
            alert = FeatureAlert(
                title: "Visit Unavailable",
                message: "The visit couldn’t be loaded. Try again."
            )
        }
    }

    func retry() {
        load()
    }

    @discardableResult
    func requestOutcomeChange(
        for visitHorseID: PersistentIdentifier,
        to outcome: VisitOutcome
    ) -> Bool {
        guard var updatedDraft = draft,
              let index = updatedDraft.horses.firstIndex(where: { $0.id == visitHorseID })
        else { return false }
        let horse = updatedDraft.horses[index]
        guard horse.outcome != outcome,
              (outcome == .serviced) == !horse.workItems.isEmpty,
              authorizeHorseEdit(visitHorseID)
        else { return false }

        updatedDraft.horses[index].outcome = outcome
        invalidateServiceRemoval(for: visitHorseID)
        draft = updatedDraft
        return true
    }

    func undoingServicedRequiresConfirmation(for horse: VisitHorseDraft) -> Bool {
        let savedWork = lastSavedDraft?.horses.first { $0.id == horse.id }?.workItems ?? []
        return horse.workItems.count > 1 || !savedWork.isEmpty
    }

    @discardableResult
    func undoServicedOutcome(
        for visitHorseID: PersistentIdentifier,
        confirmsRemovingRecordedWork: Bool = false
    ) -> Bool {
        guard mode == .inProgress, loadState == .loaded,
              var updatedDraft = draft,
              let index = updatedDraft.horses.firstIndex(where: { $0.id == visitHorseID })
        else { return false }
        let horse = updatedDraft.horses[index]
        guard horse.outcome == .serviced,
              confirmsRemovingRecordedWork || !undoingServicedRequiresConfirmation(for: horse),
              authorizeHorseEdit(visitHorseID)
        else { return false }

        updatedDraft.horses[index].workItems.removeAll()
        updatedDraft.horses[index].outcome = .pending
        invalidateServiceRemoval(for: visitHorseID)
        draft = updatedDraft
        return true
    }

    func setWorkNotes(_ workNotes: String, formatting: Data? = nil, for visitHorseID: PersistentIdentifier) {
        guard var updatedDraft = draft,
              recordingIdentities[visitHorseID]?.isAmbiguous == false,
              let index = updatedDraft.horses.firstIndex(where: { $0.id == visitHorseID })
        else {
            return
        }
        updatedDraft.horses[index].workNotes = workNotes
        updatedDraft.horses[index].workNoteFormatting = formatting
        draft = updatedDraft
    }

    func batchWorkTargetChoices(
        for sourceID: PersistentIdentifier, locale: Locale = .current
    ) -> [VisitBatchWorkChoice] {
        guard
            mode == .inProgress,
            loadState == .loaded,
            let draft,
            draft.horses.contains(where: {
                $0.id == sourceID && VisitRules.batchSourceViolation(for: $0) == nil
            })
        else {
            return []
        }
        return VisitBatchWorkChoice.targets(in: draft, excluding: sourceID, contexts: horseContext, locale: locale)
    }

    @discardableResult
    func applyRecordedWork(
        from sourceID: PersistentIdentifier,
        to targetIDs: [PersistentIdentifier]
    ) -> Bool {
        guard mode == .inProgress, loadState == .loaded, let draft,
              targetIDs.isEmpty || authorizeHorseEdits(targetIDs) else {
            return false
        }
        return applyRecordedWork(from: sourceID, to: targetIDs, in: draft)
    }

    @discardableResult
    func applyReviewedWork(
        from source: VisitBatchWorkChoice, to targets: [VisitBatchWorkChoice], locale: Locale
    ) -> Bool {
        guard mode == .inProgress, loadState == .loaded, let draft, let lastSavedDraft else { return false }
        guard !targets.isEmpty else {
            alert = batchWorkAlert(for: .targetSelectionRequired)
            return false
        }

        do {
            let reading = ModelContext(context.container)
            guard let visit = try reading.existingModel(Visit.self, for: visitID), visit.completedAt == nil else {
                throw DraftSaveError.changedSinceEditing
            }
            let saved = try VisitSaveUseCase.loadDraftForMutationReconciliation(visitID: visitID, in: reading)
            let refreshed = try DraftSaveRules.merge(original: lastSavedDraft, proposed: draft, current: saved)
            let contexts = Self.contexts(for: visit)
            let validSources = VisitBatchWorkChoice.sources(in: refreshed, contexts: contexts, locale: locale)
                .filter(\.isSelectable)
            let validTargets = VisitBatchWorkChoice.targets(
                in: refreshed, excluding: source.id, contexts: contexts, locale: locale
            ).filter(\.isSelectable)

            self.draft = refreshed
            self.lastSavedDraft = saved
            horseContext = contexts
            guard validSources.contains(source), targets.allSatisfy(validTargets.contains) else {
                alert = FeatureAlert(
                    title: "Work Choices Changed",
                    message: "Choose the source and horses again. No work was copied."
                )
                return false
            }
            return applyRecordedWork(from: source.id, to: targets.map(\.id), in: refreshed)
        } catch {
            alert = DraftSaveRules.changedAlert
            return false
        }
    }

    private func applyRecordedWork(
        from sourceID: PersistentIdentifier, to targetIDs: [PersistentIdentifier], in draft: VisitDraft
    ) -> Bool {
        switch VisitRules.applyingRecordedWork(
            from: sourceID,
            to: targetIDs,
            in: draft
        ) {
        case let .success(updatedDraft):
            let identities = VisitHorseRecordingIdentity.choices(in: draft, contexts: horseContext)
            var copiedWork: [PersistentIdentifier: [WorkItemDraft]] = [:]
            let recipients = targetIDs.compactMap { id -> VisitWorkRecipient? in
                guard let horse = updatedDraft.horses.first(where: { $0.id == id }) else { return nil }
                copiedWork[id] = horse.workItems
                invalidateServiceRemoval(for: id)
                return VisitWorkRecipient(
                    id: id, horseName: horse.horseName, stableDetails: identities[id]?.stableDetails ?? []
                )
            }
            self.draft = updatedDraft
            draftBatchWork = DraftBatchWork(
                receipt: VisitBatchWorkReceipt(id: UUID(), recipients: recipients), copiedWork: copiedWork
            )
            alert = nil
            return true
        case let .failure(violation):
            alert = batchWorkAlert(for: violation)
            return false
        }
    }

    @discardableResult
    func undoBatchWork(id: UUID) -> Bool {
        guard canUndoLastBatchWork, let batch = draftBatchWork, batch.receipt.id == id,
              var updatedDraft = draft else { return false }
        let horseIDs = Array(batch.copiedWork.keys)
        do {
            try validateDraftWorkUndo(horseIDs)
        } catch {
            alert = DraftSaveRules.changedAlert
            return false
        }

        // The batch can only apply to pending horses with no recorded work.
        for index in updatedDraft.horses.indices where batch.copiedWork[updatedDraft.horses[index].id] != nil {
            invalidateServiceRemoval(for: updatedDraft.horses[index].id)
            updatedDraft.horses[index].outcome = .pending
            updatedDraft.horses[index].workItems.removeAll()
        }
        draft = updatedDraft
        draftBatchWork = nil
        alert = nil
        return true
    }

    func dismissBatchWorkReceipt(id: UUID) {
        guard draftBatchWork?.receipt.id == id else { return }
        draftBatchWork = nil
    }

    @discardableResult
    func undoServiceRemoval(id: UUID) -> Bool {
        guard canUndoLastServiceRemoval, let removal = draftServiceRemoval, removal.receipt.id == id,
              var updatedDraft = draft,
              let index = updatedDraft.horses.firstIndex(where: { $0.id == removal.receipt.recipient.id })
        else { return false }
        do {
            try validateDraftWorkUndo([removal.receipt.recipient.id], restoring: removal.removedWork)
        } catch DraftWorkUndoError.serviceUnavailable {
            alert = FeatureAlert(
                title: "Service Unavailable",
                message: "This service was archived or removed. The visit is unchanged."
            )
            return false
        } catch {
            alert = DraftSaveRules.changedAlert
            return false
        }
        updatedDraft.horses[index].workItems.insert(removal.removedWork, at: removal.workIndex)
        updatedDraft.horses[index].outcome = removal.previousOutcome
        draft = updatedDraft
        draftServiceRemoval = nil
        alert = nil
        return true
    }

    func dismissServiceRemovalReceipt(id: UUID) {
        guard draftServiceRemoval?.receipt.id == id else { return }
        draftServiceRemoval = nil
    }

    private func invalidateServiceRemoval(for visitHorseID: PersistentIdentifier) {
        if draftServiceRemoval?.receipt.recipient.id == visitHorseID {
            draftServiceRemoval = nil
        }
    }

    private func validateDraftWorkUndo(_ horseIDs: [PersistentIdentifier], restoring work: WorkItemDraft? = nil) throws {
        let reading = ModelContext(context.container)
        guard let lastSavedDraft, let visit = try reading.existingModel(Visit.self, for: visitID),
              (visit.completedAt == nil) == (mode == .inProgress) else {
            throw DraftSaveError.changedSinceEditing
        }
        try Self.validateHorseEdits(
            horseIDs, reviewed: recordingIdentities, current: VisitHorseRecordingIdentity.choices(for: visit)
        )
        let saved = try VisitSaveUseCase.loadDraftForMutationReconciliation(visitID: visitID, in: reading)
        guard horseIDs.allSatisfy({ horseID in
            guard let savedHorse = saved.horses.first(where: { $0.id == horseID }),
                  let original = lastSavedDraft.horses.first(where: { $0.id == horseID }) else { return false }
            return savedHorse.outcome == original.outcome && savedHorse.workItems == original.workItems
        }) else {
            throw DraftSaveError.changedSinceEditing
        }
        if let work, work.persistentID == nil {
            guard let serviceID = work.serviceID, let service = try reading.existingModel(Service.self, for: serviceID),
                  !service.isArchived else {
                throw DraftWorkUndoError.serviceUnavailable
            }
        }
    }

    private static func contexts(for visit: Visit) -> [PersistentIdentifier: VisitHorseContext] {
        let scheduledServices = (visit.appointment?.appointmentHorses ?? []).reduce(into: [PersistentIdentifier: String]()) {
            if let horse = $1.horse, let service = $1.plannedService {
                $0[horse.persistentModelID] = service.name
            }
        }
        return visit.visitHorses.reduce(into: [:]) { contexts, membership in
            let horse = membership.horse
            contexts[membership.persistentModelID] = VisitHorseContext(
                clientID: horse?.client?.persistentModelID,
                clientName: horse?.client?.name,
                safetyNotes: horse?.safetyNotes,
                scheduledServiceName: horse.flatMap { scheduledServices[$0.persistentModelID] }
            )
        }
    }

    func eligibleServices(
        for visitHorseID: PersistentIdentifier,
        replacing workItemID: UUID? = nil
    ) -> [ServiceChoice] {
        guard let horse = draft?.horses.first(where: { $0.id == visitHorseID }) else {
            return []
        }
        do {
            let services = try context.fetch(FetchDescriptor<Service>())
            let usedServiceIDs = Set(
                horse.workItems
                    .filter { $0.id != workItemID }
                    .compactMap(\.serviceID)
            )
            return ServiceRules.activeChoices(services).filter { !usedServiceIDs.contains($0.id) }
        } catch {
            Self.logger.error("Failed to load Services: \(error, privacy: .public)")
            return []
        }
    }

    func isRecordablePlan(_ plan: ServiceChoice) -> Bool {
        do {
            guard let service = try context.existingModel(Service.self, for: plan.id) else { return false }
            return ServiceRules.activeChoices([service]).contains(plan)
        } catch {
            Self.logger.error("Failed to check planned Service: \(error, privacy: .public)")
            return false
        }
    }

    @discardableResult
    func addService(
        _ serviceID: PersistentIdentifier,
        to visitHorseID: PersistentIdentifier
    ) -> Bool {
        guard
            authorizeHorseEdit(visitHorseID),
            let service = eligibleServices(for: visitHorseID).first(where: { $0.id == serviceID })
        else {
            return false
        }

        return addService(service, to: visitHorseID)
    }

    private func addService(
        _ service: ServiceChoice,
        to visitHorseID: PersistentIdentifier
    ) -> Bool {
        guard
            var updatedDraft = draft,
            let horseIndex = updatedDraft.horses.firstIndex(where: { $0.id == visitHorseID })
        else {
            return false
        }

        updatedDraft.horses[horseIndex].workItems.append(
            WorkItemDraft(
                serviceID: service.id,
                serviceNameSnapshot: service.name,
                amountMinorUnits: service.defaultAmountMinorUnits,
                currencyCode: service.currencyCode
            )
        )
        updatedDraft.horses[horseIndex].workItems = WorkItemRules.sorted(
            updatedDraft.horses[horseIndex].workItems
        )
        updatedDraft.horses[horseIndex].outcome = .serviced
        invalidateServiceRemoval(for: visitHorseID)
        draft = updatedDraft
        return true
    }

    @discardableResult
    func confirmPlannedService(for visitHorseID: PersistentIdentifier) -> Bool {
        guard let service = draft?.horses.first(where: { $0.id == visitHorseID })?.plannedService else {
            return false
        }
        return addService(service.id, to: visitHorseID)
    }

    @discardableResult
    func removeWorkItem(
        _ workItemID: UUID,
        from visitHorseID: PersistentIdentifier
    ) -> Bool {
        guard
            var updatedDraft = draft,
            let horseIndex = updatedDraft.horses.firstIndex(where: { $0.id == visitHorseID }),
            let workItemIndex = updatedDraft.horses[horseIndex].workItems.firstIndex(
                where: { $0.id == workItemID }
            ),
            authorizeHorseEdit(visitHorseID)
        else {
            return false
        }
        let previousOutcome = updatedDraft.horses[horseIndex].outcome
        let removed = updatedDraft.horses[horseIndex].workItems.remove(at: workItemIndex)
        if updatedDraft.horses[horseIndex].workItems.isEmpty,
           updatedDraft.horses[horseIndex].outcome == .serviced {
            updatedDraft.horses[horseIndex].outcome = .pending
        }
        let horse = updatedDraft.horses[horseIndex]
        let recipient = VisitWorkRecipient(
            id: horse.id, horseName: horse.horseName, stableDetails: recordingIdentities[horse.id]?.stableDetails ?? []
        )
        draftServiceRemoval = DraftServiceRemoval(
            receipt: VisitServiceRemovalReceipt(id: UUID(), recipient: recipient, serviceName: removed.serviceNameSnapshot),
            removedWork: removed, workIndex: workItemIndex, previousOutcome: previousOutcome,
            remainingWork: horse.workItems, remainingOutcome: horse.outcome
        )
        draft = updatedDraft
        return true
    }

    @discardableResult
    func replaceWorkItem(
        _ workItemID: UUID,
        with serviceID: PersistentIdentifier,
        for visitHorseID: PersistentIdentifier
    ) -> Bool {
        guard
            var updatedDraft = draft,
            let horseIndex = updatedDraft.horses.firstIndex(where: { $0.id == visitHorseID }),
            let workItemIndex = updatedDraft.horses[horseIndex].workItems.firstIndex(
                where: { $0.id == workItemID }
            ),
            let service = eligibleServices(for: visitHorseID, replacing: workItemID)
                .first(where: { $0.id == serviceID }),
            updatedDraft.horses[horseIndex].workItems[workItemIndex].serviceID != serviceID,
            authorizeHorseEdit(visitHorseID)
        else {
            return false
        }

        updatedDraft.horses[horseIndex].workItems[workItemIndex].serviceID = service.id
        updatedDraft.horses[horseIndex].workItems[workItemIndex].serviceNameSnapshot = service.name
        updatedDraft.horses[horseIndex].workItems[workItemIndex].amountMinorUnits = service.defaultAmountMinorUnits
        updatedDraft.horses[horseIndex].workItems = WorkItemRules.sorted(
            updatedDraft.horses[horseIndex].workItems
        )
        invalidateServiceRemoval(for: visitHorseID)
        draft = updatedDraft
        return true
    }

    func discardUnsavedChanges() {
        draft = lastSavedDraft
        draftBatchWork = nil
        draftServiceRemoval = nil
    }

    @discardableResult
    func saveProgress() -> Bool {
        guard let draft, canSaveProgress else {
            return false
        }

        return saveProgress(draft: draft, surfacesFailureImmediately: true)
    }

    @discardableResult
    func saveProgressForBackground() -> Bool {
        guard let draft, canSaveProgress else {
            return false
        }

        return saveProgress(draft: draft, surfacesFailureImmediately: false)
    }

    func surfacePendingBackgroundSaveErrorIfNeeded() {
        guard backgroundSaveErrorPending else { return }
        backgroundSaveErrorPending = false
        alert = saveErrorAlert
    }

    @discardableResult
    func completeVisit(
        at completedAt: Date = .now,
        analyticsClient: any AnalyticsClient = NoOpAnalyticsClient()
    ) -> Bool {
        guard !didCompleteVisit, let draft, canComplete else {
            return false
        }

        do {
            let reconciled = try reconciledForSaving(draft)
            let savedDraft = try completing(reconciled, completedAt, context)
            self.draft = savedDraft
            lastSavedDraft = savedDraft
            draftBatchWork = nil
            draftServiceRemoval = nil
            didCompleteVisit = true
            alert = nil
            analyticsClient.track(.visitCompleted)
            return true
        } catch DraftSaveError.changedSinceEditing {
            alert = DraftSaveRules.changedAlert
            return false
        } catch {
            Self.logger.error("Failed to complete visit: \(error, privacy: .public)")
            alert = FeatureAlert(
                title: "Couldn’t Complete Visit",
                message: "Your changes are still in the visit. Try completing it again."
            )
            return false
        }
    }

    @discardableResult
    func saveCorrection() -> Bool {
        guard let draft, canSaveCorrection else {
            return false
        }

        do {
            let reconciled = try reconciledForSaving(draft)
            let savedDraft = try correcting(reconciled, context)
            self.draft = savedDraft
            lastSavedDraft = savedDraft
            draftServiceRemoval = nil
            alert = nil
            return true
        } catch DraftSaveError.changedSinceEditing {
            alert = DraftSaveRules.changedAlert
            return false
        } catch {
            Self.logger.error("Failed to save visit correction: \(error, privacy: .public)")
            alert = FeatureAlert(
                title: "Couldn’t Save Changes",
                message: "Your changes are still in the visit. Try saving again."
            )
            return false
        }
    }

    static func loadDraft(
        visitID: PersistentIdentifier,
        in context: ModelContext
    ) throws -> VisitDraft {
        try VisitSaveUseCase.loadDraft(visitID: visitID, in: context)
    }

    @discardableResult
    private func saveProgress(
        draft: VisitDraft,
        surfacesFailureImmediately: Bool
    ) -> Bool {
        do {
            let reconciled = try reconciledForSaving(draft)
            let savedDraft = try saving(reconciled, context)
            self.draft = savedDraft
            lastSavedDraft = savedDraft
            draftBatchWork = nil
            draftServiceRemoval = nil
            backgroundSaveErrorPending = false
            alert = nil
            return true
        } catch DraftSaveError.changedSinceEditing {
            if surfacesFailureImmediately { alert = DraftSaveRules.changedAlert }
            else { backgroundSaveErrorPending = true }
            return false
        } catch {
            Self.logger.error("Failed to save visit progress: \(error, privacy: .public)")
            if surfacesFailureImmediately {
                alert = saveErrorAlert
            } else {
                backgroundSaveErrorPending = true
            }
            return false
        }
    }

    private func reconciledForSaving(_ proposed: VisitDraft) throws -> VisitDraft {
        guard let original = lastSavedDraft else { throw DraftSaveError.changedSinceEditing }
        let reading = ModelContext(context.container)
        guard let visit = try reading.existingModel(Visit.self, for: visitID),
              (visit.completedAt == nil) == (mode == .inProgress) else {
            throw DraftSaveError.changedSinceEditing
        }
        let current: VisitDraft
        if mode == .inProgress {
            current = try VisitSaveUseCase.loadDraftForMutationReconciliation(
                visitID: visitID,
                in: reading
            )
        } else {
            current = try Self.loadDraft(visitID: visitID, in: reading)
        }
        let merged = try DraftSaveRules.merge(original: original, proposed: proposed, current: current)
        let changedHorses = proposed.horses.compactMap { horse -> PersistentIdentifier? in
            guard let saved = original.horses.first(where: { $0.id == horse.id }) else { return horse.id }
            let changed = horse.outcome != saved.outcome || horse.workItems != saved.workItems
                || horse.workNotes != saved.workNotes || horse.workNoteFormatting != saved.workNoteFormatting
            return changed ? horse.id : nil
        }
        if !changedHorses.isEmpty {
            try Self.validateHorseEdits(
                changedHorses,
                reviewed: VisitHorseRecordingIdentity.choices(in: original, contexts: horseContext),
                current: VisitHorseRecordingIdentity.choices(for: visit)
            )
        }
        context.rollback()
        context = reading
        return merged
    }

    private var unresolvedHorseAlert: FeatureAlert {
        FeatureAlert(
            title: "Matching Horse Records",
            message: "Rename the matching horses in Clients, then reopen the visit to record work."
        )
    }

    private var saveErrorAlert: FeatureAlert {
        FeatureAlert(
            title: "Couldn’t Save Progress",
            message: "Your changes are still in the visit. Try saving again."
        )
    }

    private func batchWorkAlert(
        for violation: VisitBatchWorkViolation
    ) -> FeatureAlert {
        let message: LocalizedStringResource
        switch violation {
        case .targetSelectionRequired:
            message = "Select at least one untouched horse."
        case .sourceHorseUnavailable,
             .sourceMustBeServiced,
             .sourceRequiresRecordedWork,
             .invalidSourceWork,
             .sourceContainsDeletedService,
             .sourceContainsArchivedService:
            message = "The source horse no longer has eligible recorded work."
        case .duplicateTarget,
             .sourceSelectedAsTarget,
             .targetHorseUnavailable,
             .targetMustBePending,
             .targetHasWorkNotes,
             .targetHasRecordedWork:
            message = "One or more selected horses already has an outcome or recorded work."
        case .invalidResult:
            message = "Review the Visit details and try again."
        }
        return FeatureAlert(title: "Couldn’t Apply Work", message: message)
    }
}
