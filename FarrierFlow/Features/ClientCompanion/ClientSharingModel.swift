import Foundation
import Observation
import SwiftData

nonisolated struct FarrierSharingAccess: Sendable {
    let journal: SyncJournal
    let transport: any ClientSharingTransport
}

@MainActor @Observable
final class ClientSharingModel {
    enum Readiness { case checking, backupUnavailable, setupRequired, syncing, retry, ready }
    private(set) var readiness = Readiness.checking
    struct HorseChoice: Identifiable { let id: UUID; let name: String }
    private(set) var clientName = ""
    private(set) var horses: [HorseChoice] = []
    private(set) var connections: [FarrierClientConnection] = []
    private(set) var publications: [SharedPublicationListing] = []
    private(set) var available = false
    private(set) var busy = false
    var selection = Set<UUID>()
    var invitation: FarrierInvitation?
    var message: String?
    private var clientSyncID: UUID?
    private var epoch = UUID()
    var current: FarrierClientConnection? { connections.first { $0.status == "connected" || $0.status == "pending" } }
    var statusTitle: LocalizedStringResource {
        switch readiness {
        case .checking: "Checking Sharing…"
        case .backupUnavailable, .retry: "Sharing unavailable"
        case .setupRequired: "Sharing off"
        case .syncing: "Syncing records…"
        case .ready:
            current?.status == "connected" ? "Sharing on" : current?.status == "pending" ? "Invitation Pending" : "Sharing off"
        }
    }

    func load(_ id: PersistentIdentifier, in container: ModelContainer, backup: BackupSyncModel?) async {
        guard !busy else { return }
        busy = true
        defer { busy = false }
        let generation = epoch
        do {
            let context = ModelContext(container)
            guard let client = try context.existingModel(Client.self, for: id), let sync = client.syncID else { throw ClientSharingError.changed }
            clientName = client.name
            horses = try client.horses.map { horse in
                guard let id = horse.syncID else { throw ClientSharingError.syncRequired }
                return HorseChoice(id: id, name: horse.name)
            }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            selection.formIntersection(Set(horses.map(\.id)))
            clientSyncID = sync
            guard let backup else { throw ClientSharingError.syncRequired }
            let access = try backup.sharingAccess()
            guard try await access.transport.capabilities().isSupported else { throw ClientSharingError.unavailable }
            let result = try await access.transport.connections(workspace: access.journal.workspaceID, client: sync)
            try Task.checkCancellation()
            guard epoch == generation else { return }
            _ = try backup.sharingAccess()
            connections = result
            if let current, current.status == "connected" { publications = try await access.transport.publications(current.id) }
            else { publications = [] }
            guard epoch == generation else { return }
            available = true
            readiness = .ready
            message = nil
        } catch {
            guard epoch == generation else { return }
            available = false
            connections = []
            publications = []
            if backup?.isAvailable != true {
                readiness = .backupUnavailable
                message = String(localized: "Backup & Sync is unavailable. Your records remain on this iPhone.")
            } else if error as? ClientSharingError == .syncRequired, backup?.accountState != .connected {
                readiness = .setupRequired
                message = String(localized: "Set up free Backup & Sync to share records privately with this client.")
            } else if error as? ClientSharingError == .syncRequired,
                      let state = backup?.runtime?.state,
                      [.pending, .syncingRecords, .syncingPhotos].contains(state) {
                readiness = .syncing
                message = String(localized: "Your records are syncing. Sharing will update automatically when they’re ready.")
            } else {
                readiness = .retry
                message = error as? ClientSharingError == .syncRequired
                    ? String(localized: "Review Backup & Sync before sharing records.")
                    : String(localized: "Client sharing is unavailable. Try again later.")
            }
        }
    }
    func invite(backup: BackupSyncModel?) async {
        guard !busy, !selection.isEmpty, let clientSyncID, let backup else { return }
        busy = true
        defer { busy = false }
        let generation = epoch
        do {
            let access = try backup.sharingAccess()
            let result = try await access.transport.invite(workspace: access.journal.workspaceID, client: clientSyncID, horses: Array(selection))
            try Task.checkCancellation()
            guard epoch == generation else { return }
            _ = try backup.sharingAccess()
            invitation = result
            available = false // Reload the authoritative pending state after the once-only share flow.
            message = nil
        } catch { message = String(localized: "Couldn’t create an invitation. Refresh before trying again.") }
    }
    func revoke(backup: BackupSyncModel?) async {
        guard !busy, let current, let backup else { return }
        busy = true
        defer { busy = false }
        do {
            let access = try backup.sharingAccess()
            try await access.transport.revoke(current.id)
            connections = []; publications = []; invitation = nil
            do { try await access.transport.cleanup(access.journal.workspaceID) }
            catch { message = String(localized: "Access was removed. Unused photo cleanup will be retried."); return }
            message = String(localized: "Client access removed.")
        } catch { message = String(localized: "Couldn’t remove access. Refresh and try again.") }
    }
    func unpublish(_ publication: SharedPublicationListing, backup: BackupSyncModel?) async {
        guard !busy, let current, let backup else { return }
        busy = true
        defer { busy = false }
        do {
            let access = try backup.sharingAccess()
            try await access.transport.unpublish(publication, connection: current.id)
            publications.removeAll { $0.id == publication.id }
            do { try await access.transport.cleanup(access.journal.workspaceID) }
            catch { message = String(localized: "Summary removed. Unused photo cleanup will be retried.") }
        } catch { message = String(localized: "Couldn’t remove the summary. Refresh and try again.") }
    }
    func stop() { epoch = UUID(); invitation = nil }
}
