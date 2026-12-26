import Foundation
import Observation
import Supabase
import SwiftData

nonisolated struct FarrierSharingAccess: Sendable {
    let journal: SyncJournal
    let transport: any ClientSharingTransport
}

@MainActor @Observable
final class ClientSharingModel {
    enum Readiness {
        case checking, backupUnavailable, setupRequired, syncing, backupAttention
        case serviceUnavailable, clientUnavailable, retry, ready
    }
    enum Operation { case inviting, revoking, removingSummary }
    private(set) var readiness = Readiness.checking
    struct HorseChoice: Identifiable { let id: UUID; let name: String }
    private(set) var clientName = ""
    private(set) var horses: [HorseChoice] = []
    private(set) var connections: [FarrierClientConnection] = []
    private(set) var publications: [SharedPublicationListing] = []
    private(set) var available = false
    private(set) var operation: Operation?
    var busy: Bool { operation != nil }
    var selection = Set<UUID>()
    var invitation: FarrierInvitation?
    var message: String?
    private var clientSyncID: UUID?
    private var epoch = UUID()
    var current: FarrierClientConnection? { connections.first { $0.status == "connected" || $0.status == "pending" } }
    var statusTitle: LocalizedStringResource {
        switch readiness {
        case .checking: "Private Sharing"
        case .backupUnavailable, .serviceUnavailable: "Sharing unavailable"
        case .clientUnavailable: "Client Unavailable"
        case .setupRequired: "Backup & Sync is off"
        case .syncing: "Syncing records…"
        case .backupAttention: "Backup & Sync needs attention"
        case .retry: "Couldn’t check sharing"
        case .ready:
            current?.status == "connected" ? "Sharing on" : current?.status == "pending" ? "Invitation Pending" : "Sharing off"
        }
    }

    func load(_ id: PersistentIdentifier, in container: ModelContainer, backup: BackupSyncModel?) async {
        guard !busy else { return }
        let generation = UUID()
        epoch = generation
        do {
            try readHorseChoices(id, in: container)
            guard let sync = clientSyncID else { throw ClientSharingError.changed }
            guard let backup else { throw ClientSharingError.syncRequired }
            let access = try backup.sharingAccess(requireProtected: false)
            guard try await access.transport.capabilities().isSupported else { throw ClientSharingError.unavailable }
            let result = try await access.transport.connections(workspace: access.journal.workspaceID, client: sync)
            try Task.checkCancellation()
            guard epoch == generation else { return }
            let nextPublications: [SharedPublicationListing]
            if let connected = result.first(where: { $0.status == "connected" }) {
                nextPublications = try await access.transport.publications(connected.id)
            } else {
                nextPublications = []
            }
            try Task.checkCancellation()
            guard epoch == generation else { return }
            let currentAccess = try backup.sharingAccess(requireProtected: false)
            guard currentAccess.journal.workspaceID == access.journal.workspaceID,
                  currentAccess.journal.accountID == access.journal.accountID else { throw ClientSharingError.syncRequired }
            connections = result
            publications = nextPublications
            available = true
            readiness = .ready
            message = nil
        } catch {
            guard epoch == generation, !Task.isCancelled else { return }
            available = false
            connections = []
            publications = []
            (readiness, message) = Self.loadFailure(error, backup: backup)
        }
    }

    func updateHorseChoices(_ id: PersistentIdentifier, in container: ModelContainer) {
        do { try readHorseChoices(id, in: container) }
        catch {
            stop()
            available = false
            connections = []
            publications = []
            (readiness, message) = Self.loadFailure(error, backup: nil)
        }
    }

    private func readHorseChoices(_ id: PersistentIdentifier, in container: ModelContainer) throws {
        let context = ModelContext(container)
        guard let client = try context.existingModel(Client.self, for: id), let sync = client.syncID else {
            throw ClientSharingError.changed
        }
        clientName = client.name
        horses = client.horses.compactMap { horse in
            horse.syncID.map { HorseChoice(id: $0, name: horse.name) }
        }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        selection.formIntersection(Set(horses.map(\.id)))
        clientSyncID = sync
    }

    private static func loadFailure(_ error: Error, backup: BackupSyncModel?) -> (Readiness, String?) {
        switch error as? ClientSharingError {
        case .syncRequired:
            guard let backup, backup.isAvailable else {
                return (.backupUnavailable, String(localized: "Backup & Sync is unavailable. Your records remain on this iPhone."))
            }
            switch backup.accountState {
            case .localOnly:
                return (.setupRequired, String(localized: "Set up free Backup & Sync to share records privately with this client."))
            case .working:
                return (.checking, nil)
            case .waitingForConnection, .needsMatchingAccount, .failed, .signedOutWithUnconfirmedRevocation:
                break
            case .connected:
                if (backup.protectionStatus?.conflictCount ?? 0) == 0,
                   let state = backup.runtime?.state, [.pending, .syncingRecords, .syncingPhotos].contains(state) {
                    return (.syncing, String(localized: "Wait for Backup & Sync to finish before sharing."))
                }
            }
            return (.backupAttention, String(localized: "Review the sync status before sharing records."))
        case .changed:
            return (.clientUnavailable, String(localized: "Return to Clients and check this client’s record."))
        default:
            let code = (error as? PostgrestError)?.code
            if error as? ClientSharingError == .unavailable || code == "PGRST202" || code == "42883" {
                return (.serviceUnavailable, String(localized: "Try again later. Your local records are still available."))
            }
            return (.retry, String(localized: "Check your connection and try again."))
        }
    }

    func invite(backup: BackupSyncModel?) async {
        guard !busy, !selection.isEmpty, let clientSyncID, let backup else { return }
        operation = .inviting
        epoch = UUID()
        defer { operation = nil }
        let generation = epoch
        do {
            let access = try backup.sharingAccess()
            let result = try await access.transport.invite(workspace: access.journal.workspaceID, client: clientSyncID, horses: Array(selection))
            try Task.checkCancellation()
            guard epoch == generation else { return }
            _ = try backup.sharingAccess()
            ActionCompletionFeedback.play()
            invitation = result
            available = false // Reload the authoritative pending state after the once-only share flow.
            message = nil
        } catch {
            message = Self.actionFailure(error, fallback: "Couldn’t create an invitation. Refresh before trying again.")
        }
    }
    func revoke(backup: BackupSyncModel?) async {
        guard !busy, let current, let backup else { return }
        operation = .revoking
        epoch = UUID()
        defer { operation = nil }
        do {
            let access = try backup.sharingAccess()
            try await access.transport.revoke(current.id)
            if !Task.isCancelled { ActionCompletionFeedback.play() }
            connections = []; publications = []; invitation = nil
            do { try await access.transport.cleanup(access.journal.workspaceID) }
            catch { message = String(localized: "Access was removed. Unused photo cleanup will be retried."); return }
            message = String(localized: "Client access removed.")
        } catch {
            message = Self.actionFailure(error, fallback: "Couldn’t remove access. Refresh and try again.")
        }
    }
    func unpublish(_ publication: SharedPublicationListing, backup: BackupSyncModel?) async {
        guard !busy, let current, let backup else { return }
        operation = .removingSummary
        epoch = UUID()
        defer { operation = nil }
        do {
            let access = try backup.sharingAccess()
            try await access.transport.unpublish(publication, connection: current.id)
            if !Task.isCancelled { ActionCompletionFeedback.play() }
            publications.removeAll { $0.id == publication.id }
            do { try await access.transport.cleanup(access.journal.workspaceID) }
            catch { message = String(localized: "Summary removed. Unused photo cleanup will be retried.") }
        } catch {
            message = Self.actionFailure(error, fallback: "Couldn’t remove the summary. Refresh and try again.")
        }
    }

    private static func actionFailure(_ error: Error, fallback: LocalizedStringResource) -> String {
        if error as? ClientSharingError == .syncRequired {
            return String(localized: "Open Backup & Sync and finish syncing before changing sharing settings.")
        }
        return String(localized: fallback)
    }

    func stop() { epoch = UUID(); invitation = nil }
}
