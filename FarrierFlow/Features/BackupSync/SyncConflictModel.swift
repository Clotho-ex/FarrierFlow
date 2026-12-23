import Foundation
import Observation
import SwiftData

nonisolated enum SyncConflictChoice: String, Hashable, Sendable {
    case keepIPhone, useCloud
}

nonisolated enum SyncConflictResolutionError: Error, Equatable {
    case changedSinceReview, incompleteChoices, deletedIdentity
}

@MainActor
@Observable
final class SyncConflictModel {
    private let container: ModelContainer
    private let store: SyncJournalStore
    @ObservationIgnored private var reviewedGraph: [SyncRecord] = []
    @ObservationIgnored private var reviewedJournal: SyncJournal?
    @ObservationIgnored private var reviewedCloudGraph: [SyncRecord] = []
    private(set) var conflicts: [SyncConflict] = []
    private(set) var deferredRemote: SyncRemoteTransaction?
    private(set) var confirmedRejection: SyncConfirmedRejection?
    private(set) var relatedChanges: [SyncConflict] = []
    private(set) var needsInvoiceRecovery = false
    private(set) var hasPendingReview = false

    init(container: ModelContainer) {
        self.container = container
        store = SyncJournalStore(container: container)
    }

    func load(accountID: UUID) throws {
        guard let journal = try store.journal() else { throw SyncJournalStoreError.unbound }
        try journal.verifyBinding(accountID: accountID, workspaceID: journal.workspaceID)
        let current = try SyncGraphCodec.capture(in: ModelContext(container))
        reviewedGraph = current
        reviewedJournal = journal
        deferredRemote = journal.deferredRemote
        confirmedRejection = journal.confirmedRejection
        hasPendingReview = !journal.conflicts.isEmpty || deferredRemote != nil
        needsInvoiceRecovery = confirmedRejection != nil
        var tentative = journal
        var comparisonGraph = current
        var dependencyChoices: [SyncConflict] = []
        relatedChanges = []
        if !journal.deferredTransactions.isEmpty {
            let merged = try tentative.receive(journal.deferredTransactions, current: current)
            comparisonGraph = merged
            let graph = try SyncJournal.index(current)
            if let localProfile = current.first(where: { $0.kind == .businessProfile }),
               let cloudProfile = tentative.baseline.first(where: { $0.kind == .businessProfile }),
               localProfile.id != cloudProfile.id { needsInvoiceRecovery = true }
            let numbers = merged.filter { $0.kind == .invoice }.compactMap { record -> Int64? in
                guard case .integer(let number) = record.fields["number"] else { return nil }
                return number
            }
            if Set(numbers).count != numbers.count { needsInvoiceRecovery = true }
            let cloud = try SyncJournal.index(tentative.baseline)
            var changedKinds: [UUID: SyncRecordKind] = [:]
            for transaction in journal.deferredTransactions {
                for mutation in transaction.mutations {
                    if transaction.revision > (journal.revisions[mutation.id] ?? 0) {
                        changedKinds[mutation.id] = mutation.kind
                    }
                }
            }
            let changedRecords = changedKinds.keys.sorted { $0.uuidString < $1.uuidString }.compactMap { id -> SyncConflict? in
                guard let kind = changedKinds[id], graph[id] != cloud[id] else { return nil }
                return .init(id: id, kind: kind, local: graph[id], remote: cloud[id])
            }
            if tentative.conflicts.isEmpty && !needsInvoiceRecovery {
                // The tentative merge can contain a cloud move that breaks a
                // phone-only appointment. Compare against the saved phone graph.
                dependencyChoices = changedRecords
            } else {
                let conflictedIDs = Set(tentative.conflicts.map(\.id))
                relatedChanges = changedRecords.filter { !conflictedIDs.contains($0.id) }
            }
        }
        let candidateByID = try SyncJournal.index(comparisonGraph)
        let conflictingEdits = tentative.conflicts.compactMap { conflict -> SyncConflict? in
            let local = candidateByID[conflict.id]
            guard local != conflict.remote else { return nil }
            return .init(id: conflict.id, kind: conflict.kind, local: local, remote: conflict.remote,
                         unresolvedFields: conflict.unresolvedFields)
        }
        conflicts = conflictingEdits + dependencyChoices
        reviewedCloudGraph = tentative.baseline
    }

    func resolve(_ choices: [UUID: SyncConflictChoice], accountID: UUID) throws {
        guard var journal = try store.journal() else { throw SyncJournalStoreError.unbound }
        try journal.verifyBinding(accountID: accountID, workspaceID: journal.workspaceID)
        guard !container.mainContext.hasChanges else { throw SyncGraphError.unsavedChanges }
        let current = try SyncGraphCodec.capture(in: ModelContext(container))
        guard let reviewedJournal, reviewedJournal.accountID == accountID,
              reviewedJournal == journal, current == reviewedGraph else {
            throw SyncConflictResolutionError.changedSinceReview
        }
        guard !needsInvoiceRecovery else { throw SyncJournalError.unresolvedConflicts }
        guard Set(choices.keys) == Set(conflicts.map(\.id)) else {
            throw SyncConflictResolutionError.incompleteChoices
        }
        let merged = try journal.receive(journal.deferredTransactions, current: current)
        let resolved: [SyncRecord]
        if journal.conflicts.isEmpty && deferredRemote != nil {
            var records = try SyncJournal.index(merged)
            for conflict in conflicts {
                if choices[conflict.id] == .useCloud { records[conflict.id] = conflict.remote }
                else {
                    guard conflict.remote != nil else { throw SyncConflictResolutionError.deletedIdentity }
                    records[conflict.id] = conflict.local
                }
            }
            resolved = records.values.sorted { $0.id.uuidString < $1.id.uuidString }
        } else {
            // Identical records require no user choice, but the journal must
            // still acknowledge those conflict entries when the review is applied.
            let journalChoices = journal.conflicts.reduce(into: choices) { decisions, conflict in
                if decisions[conflict.id] == nil { decisions[conflict.id] = .useCloud }
            }
            resolved = try journal.resolveConflicts(journalChoices, current: merged)
        }
        // Graph validation and journal save are one transaction. A dependency
        // conflict cannot clear the review queue while leaving a broken graph.
        let applied: [SyncRecord]
        do {
            try SyncGraphCodec.apply(resolved, in: container.mainContext, journal: journal)
            applied = resolved
        } catch DomainGraphViolation.horseOutsideAppointmentBarn {
            let connected = try keepingPhoneLocations(in: resolved, current: current, choices: choices)
            guard connected != resolved else { throw DomainGraphViolation.horseOutsideAppointmentBarn }
            try SyncGraphCodec.apply(connected, in: container.mainContext, journal: journal)
            applied = connected
        }
        reviewedGraph = applied
        self.reviewedJournal = journal
        conflicts = journal.conflicts
        deferredRemote = journal.deferredRemote
        hasPendingReview = !conflicts.isEmpty || deferredRemote != nil
        relatedChanges = []
    }

    private func keepingPhoneLocations(in proposed: [SyncRecord], current: [SyncRecord],
                                       choices: [UUID: SyncConflictChoice]) throws -> [SyncRecord] {
        let saved = try SyncJournal.index(current)
        let incoming = try SyncJournal.index(proposed)
        var updated = incoming
        // A horse and its appointment can have changes in the same cloud batch.
        // Keep their saved locations together without undoing unrelated edits or
        // removing an appointment that only exists in the cloud.
        for membership in proposed where membership.kind == .appointmentHorse {
            guard let phoneMembership = saved[membership.id],
                  membership.fields["appointment"] == phoneMembership.fields["appointment"],
                  membership.fields["horse"] == phoneMembership.fields["horse"],
                  case .string(let appointmentKey) = membership.fields["appointment"],
                  case .string(let horseKey) = membership.fields["horse"],
                  let appointmentID = UUID(uuidString: appointmentKey), let horseID = UUID(uuidString: horseKey),
                  [membership.id, appointmentID, horseID].contains(where: { choices[$0] == .keepIPhone }),
                  let appointment = incoming[appointmentID], let horse = incoming[horseID],
                  appointment.fields["barn"] != horse.fields["currentBarn"],
                  let location = saved[appointmentID]?.fields["barn"],
                  location == saved[horseID]?.fields["currentBarn"],
                  case .string(let barnKey) = location, let barnID = UUID(uuidString: barnKey),
                  incoming[barnID]?.kind == .barn,
                  choices[appointmentID] != .useCloud || appointment.fields["barn"] == location,
                  choices[horseID] != .useCloud || horse.fields["currentBarn"] == location else { continue }
            for (record, field) in [(appointment, "barn"), (horse, "currentBarn")] {
                var fields = record.fields
                fields[field] = location
                updated[record.id] = .init(id: record.id, kind: record.kind, fields: fields)
            }
        }
        return updated.values.sorted { $0.id.uuidString < $1.id.uuidString }
    }

    func changedFields(in conflict: SyncConflict) -> [String] {
        Set(conflict.local?.fields.keys.map { $0 } ?? [])
            .union(conflict.remote?.fields.keys.map { $0 } ?? [])
            .filter { conflict.local?.fields[$0] != conflict.remote?.fields[$0] }.sorted()
    }

    func identity(in conflict: SyncConflict, locale: Locale) -> String {
        guard let record = conflict.local ?? conflict.remote else { return conflict.id.uuidString }
        let (source, other) = conflict.local == nil
            ? (reviewedCloudGraph, reviewedGraph) : (reviewedGraph, reviewedCloudGraph)
        let title = SyncConflictPresentation.identity(record, graph: source, locale: locale)
        if title != record.id.uuidString { return title }
        return SyncConflictPresentation.identity(record, graph: other, locale: locale)
    }

    func value(in conflict: SyncConflict, field: String, cloud: Bool, locale: Locale) -> String {
        let record = cloud ? conflict.remote : conflict.local
        return SyncConflictPresentation.value(record?.fields[field], key: field, record: record,
            graph: cloud ? reviewedCloudGraph : reviewedGraph, locale: locale)
    }
}
