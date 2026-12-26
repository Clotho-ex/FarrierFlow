import CryptoKit
import Foundation
import ImageIO
import Observation
import SwiftData
import Supabase
import UniformTypeIdentifiers

nonisolated struct SharedPhotoDerivative: Sendable {
    let manifest: SharedPublicationInput.Photo
    let data: Data
    static func make(id: UUID, data: Data, record: SyncRecord) throws -> Self {
        _ = try SyncPhotoPayload.validate(data: data, record: record)
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 2048,
                kCGImageSourceShouldCacheImmediately: true
              ] as CFDictionary) else { throw ClientSharingError.invalidResponse }
        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(output, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw ClientSharingError.invalidResponse
        }
        // Only decoded pixels enter the derivative. Original EXIF/GPS and source metadata are never copied.
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.85] as CFDictionary)
        guard CGImageDestinationFinalize(destination), output.length > 0, output.length <= 8_388_608 else {
            throw ClientSharingError.invalidResponse
        }
        let bytes = output as Data
        return Self(manifest: .init(photoID: id, digest: SHA256.hash(data: bytes).map { String(format: "%02x", $0) }.joined(),
            byteCount: bytes.count, pixelWidth: image.width, pixelHeight: image.height), data: bytes)
    }
}

@MainActor enum SharedVisitPublicationProjection {
    static func make(_ request: VisitSummaryRequest, connection: UUID, expectedPublicationVersion: Int64, journal: SyncJournal,
                     derivatives: [UUID: SharedPhotoDerivative], in container: ModelContainer,
                     operationID: UUID) throws -> SharedPublicationInput {
        guard case .client(let clientID) = request.selection.recipient else { throw ClientSharingError.invalidResponse }
        let context = ModelContext(container)
        guard let client = try context.existingModel(Client.self, for: clientID), let clientSync = client.syncID,
              let visit = try context.existingModel(Visit.self, for: request.source.visitID), let visitSync = visit.syncID else {
            throw ClientSharingError.changed
        }
        let selected = try request.selectedHorses()
        var ids: Set<UUID> = [clientSync, visitSync]
        ids.formUnion(journal.baseline.filter { $0.kind == .businessProfile }.map(\.id))
        let choices = try selected.map { chosen in
            guard let member = try context.existingModel(VisitHorse.self, for: chosen.id), member.visit === visit,
                  let memberID = member.syncID, let horse = member.horse, let horseID = horse.syncID,
                  horse.client?.persistentModelID == clientID else { throw ClientSharingError.changed }
            ids.formUnion([memberID, horseID])
            for work in member.workItems {
                guard let id = work.syncID else { throw ClientSharingError.syncRequired }
                ids.insert(id)
            }
            let photos = try chosen.photographs.filter { request.selection.photographIDs.contains($0.id) }.map { photo in
                guard let derivative = derivatives[photo.id] else { throw ClientSharingError.invalidResponse }
                ids.insert(photo.id)
                return derivative.manifest
            }
            var nextID: UUID?
            if request.selection.includesNextAppointment, let next = chosen.nextAppointment {
                guard let appointment = try context.existingModel(Appointment.self, for: next.id), let id = appointment.syncID,
                      let barnID = appointment.barn?.syncID,
                      let relation = appointment.appointmentHorses.first(where: { $0.horse === horse }), let relationID = relation.syncID else {
                    throw ClientSharingError.changed
                }
                ids.formUnion([id, barnID, relationID]); nextID = id
            }
            let note = request.selection.noteIDs.contains(chosen.id) ? TextNormalization.optional(request.noteText(for: chosen)) : nil
            return SharedPublicationInput.Horse(horseID: horseID, note: note, photos: photos, nextAppointmentID: nextID)
        }
        guard expectedPublicationVersion >= 0, !choices.isEmpty, choices.count <= 50, derivatives.count <= 100, ids.count <= 5000 else { throw ClientSharingError.invalidResponse }
        var revisions: [String: Int64] = [:]
        for id in ids {
            guard let revision = journal.revisions[id], revision > 0 else { throw ClientSharingError.syncRequired }
            revisions[id.uuidString.lowercased()] = revision
        }
        return .init(connectionID: connection, visitID: visitSync, operationID: operationID,
            expectedRevisions: revisions, expectedPublicationVersion: expectedPublicationVersion, includesNextAppointment: request.selection.includesNextAppointment, horses: choices)
    }
}

struct SharingCheck: Equatable {
    let scope: BackupSyncModel.SharingScope?
    let revision: Int
}

@MainActor @Observable
final class SharedVisitPublicationModel {
    enum Availability: Equatable {
        case checking, backupUnavailable, setupRequired, syncing, backupAttention, serviceUnavailable
        case clientDisconnected, invitationPending, horsesNotShared, connectionNeedsReview, reviewChoices, retry, ready
    }

    private(set) var availability = Availability.checking
    private(set) var destination: FarrierClientConnection?
    private(set) var clientName = ""
    private(set) var busy = false
    private(set) var published = false
    private(set) var needsReview = false
    private(set) var message: String?
    var replacesEarlierVersion: Bool { (reviewedVersion ?? 0) > 0 }
    @ObservationIgnored private var input: SharedPublicationInput?
    @ObservationIgnored private var derivatives: [UUID: SharedPhotoDerivative] = [:]
    @ObservationIgnored private var stage: SharedPublicationStage?
    @ObservationIgnored private var operationID = UUID()
    @ObservationIgnored private var reviewedVersion: Int64?
    @ObservationIgnored private var loadID = UUID()
    private(set) var isPublishing = false

    func load(_ request: VisitSummaryRequest, in container: ModelContainer, backup: BackupSyncModel?) async {
        guard !isPublishing, !published, !needsReview, input == nil else { return }
        let generation = UUID()
        loadID = generation
        busy = true
        clientName = request.source.clients.first { request.selection.recipient == .client($0.id) }?.name ?? ""
        defer { if loadID == generation { busy = false } }
        do {
            let context = ModelContext(container)
            guard case .client(let id) = request.selection.recipient,
                  let client = try context.existingModel(Client.self, for: id) else { throw ClientSharingError.changed }
            clientName = client.name
            guard let backup else { throw ClientSharingError.syncRequired }
            let access = try backup.sharingAccess(requireProtected: false)
            guard let syncID = client.syncID else { throw ClientSharingError.syncRequired }
            guard try await access.transport.capabilities().isSupported else { throw ClientSharingError.unavailable }
            try Task.checkCancellation()
            guard loadID == generation else { return }
            let connections = try await access.transport.connections(workspace: access.journal.workspaceID, client: syncID)
            try Task.checkCancellation()
            guard loadID == generation else { return }
            let current = try backup.sharingAccess(requireProtected: false)
            guard current.journal.workspaceID == access.journal.workspaceID,
                  current.journal.accountID == access.journal.accountID else { throw ClientSharingError.syncRequired }
            let connected = connections.filter { $0.status == "connected" }
            guard !connected.isEmpty else {
                resolve(connections.contains { $0.status == "pending" } ? .invitationPending : .clientDisconnected)
                return
            }
            let selected = try request.selectedHorses().map { choice -> UUID in
                guard let horse = try context.existingModel(Horse.self, for: choice.horseID) else {
                    throw ClientSharingError.changed
                }
                guard let id = horse.syncID else { throw ClientSharingError.syncRequired }
                return id
            }
            let selectedIDs = Set(selected)
            let matches = connected.filter { selectedIDs.isSubset(of: Set($0.horseIDs)) }
            guard matches.count == 1 else {
                resolve(matches.isEmpty ? .horsesNotShared : .connectionNeedsReview)
                return
            }
            guard let matched = matches.first,
                  let visit = try context.existingModel(Visit.self, for: request.source.visitID) else {
                throw ClientSharingError.changed
            }
            guard let visitID = visit.syncID else { throw ClientSharingError.syncRequired }
            let state = try await access.transport.publicationState(connection: matched.id, visit: visitID)
            try Task.checkCancellation()
            guard loadID == generation else { return }
            let latest = try backup.sharingAccess(requireProtected: false)
            guard latest.journal.workspaceID == access.journal.workspaceID,
                  latest.journal.accountID == access.journal.accountID else { throw ClientSharingError.syncRequired }
            resolve(.ready, destination: matched, version: state.version)
        } catch {
            guard loadID == generation, !Task.isCancelled, !(error is CancellationError) else { return }
            resolve(Self.availability(for: error, backup: backup))
        }
    }

    private func resolve(_ result: Availability, destination: FarrierClientConnection? = nil, version: Int64? = nil) {
        availability = result
        self.destination = destination
        reviewedVersion = version
        message = nil
    }

    func visibleAvailability(backup: BackupSyncModel?) -> Availability {
        guard availability == .ready, !published, !isPublishing, !needsReview,
              backup?.canCreateSharedRecords != true else { return availability }
        return Self.availability(for: ClientSharingError.syncRequired, backup: backup)
    }

    private static func availability(for error: Error, backup: BackupSyncModel?) -> Availability {
        if error as? ClientSharingError == .syncRequired {
            guard let backup, backup.isAvailable else { return .backupUnavailable }
            switch backup.accountState {
            case .localOnly: return .setupRequired
            case .working: return .checking
            case .waitingForConnection, .needsMatchingAccount, .failed, .signedOutWithUnconfirmedRevocation:
                return .backupAttention
            case .connected: break
            }
            if (backup.protectionStatus?.conflictCount ?? 0) == 0, backup.sharingScope.isFenced == false,
               let state = backup.runtime?.state, [.pending, .syncingRecords, .syncingPhotos, .upToDate].contains(state) {
                return .syncing
            }
            return .backupAttention
        }
        if error as? ClientSharingError == .changed || error is VisitSummaryError { return .reviewChoices }
        let code = (error as? PostgrestError)?.code
        if error as? ClientSharingError == .unavailable || code == "PGRST202" || code == "42883" {
            return .serviceUnavailable
        }
        return .retry
    }
    func publish(_ request: VisitSummaryRequest, in container: ModelContainer, library: PhotographLibrary,
                 backup: BackupSyncModel?, now: Date, locale: Locale) async {
        guard !busy, !published, !needsReview, let reviewedVersion, let destination, let backup else { return }
        busy = true
        isPublishing = true
        defer { busy = false; isPublishing = false }
        do {
            try request.checkCurrent(in: container, library: library, now: now, locale: locale)
            let access = try backup.sharingAccess()
            if input == nil {
                let records = try SyncJournal.index(access.journal.baseline)
                let fileStore = library.fileStore
                let ids = request.selection.photographIDs
                let worker = Task.detached(priority: .userInitiated) {
                    var results: [UUID: SharedPhotoDerivative] = [:]
                    for id in ids {
                        try Task.checkCancellation()
                        guard let record = records[id] else { throw ClientSharingError.changed }
                        let bytes = try Data(contentsOf: fileStore.canonicalURL(for: id))
                        results[id] = try SharedPhotoDerivative.make(id: id, data: bytes, record: record)
                    }
                    return results
                }
                derivatives = try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
                try Task.checkCancellation()
                input = try SharedVisitPublicationProjection.make(request, connection: destination.id, expectedPublicationVersion: reviewedVersion, journal: access.journal,
                    derivatives: derivatives, in: container, operationID: operationID)
            }
            guard let input else { throw ClientSharingError.invalidResponse }
            // Re-stage with the same operation on retry: an ambiguous upload/finalize never duplicates a publication.
            let prepared = try await access.transport.stage(input)
            stage = prepared
            guard prepared.expectedVersion == reviewedVersion, Set(prepared.assets.map(\.photoID)) == Set(derivatives.keys),
                  Set(prepared.assets.map(\.id)).count == prepared.assets.count else { throw ClientSharingError.invalidResponse }
            for asset in prepared.assets {
                try Task.checkCancellation()
                guard let derivative = derivatives[asset.photoID], derivative.manifest.digest == asset.digest,
                      derivative.data.count == asset.byteCount else { throw ClientSharingError.invalidResponse }
                if !asset.uploaded { try await access.transport.upload(asset, data: derivative.data) }
                try await access.transport.verify(asset, manifest: derivative.manifest)
            }
            try Task.checkCancellation()
            try request.checkCurrent(in: container, library: library, now: now, locale: locale)
            _ = try backup.sharingAccess()
            let receipt = try await access.transport.finalize(prepared.revisionID)
            guard receipt.revisionID == prepared.revisionID, receipt.version == prepared.expectedVersion + 1, receipt.publishedAt.isFinite else {
                throw ClientSharingError.invalidResponse
            }
            published = true
            if !Task.isCancelled { ActionCompletionFeedback.play() }
            message = nil
            derivatives = [:]
            do { try await access.transport.cleanup(access.journal.workspaceID) }
            catch { message = String(localized: "Unused photo cleanup will be retried.") }
        } catch is CancellationError {
            message = String(localized: "Publication was interrupted. Check Client Sharing before retrying.")
        } catch {
            if (error as? PostgrestError)?.code == "40001" || error as? VisitSummaryError == .changed || error as? ClientSharingError == .changed {
                needsReview = true
                message = String(localized: "The visit or shared version changed. Review your choices before publishing again.")
            } else {
                message = String(localized: "Publication could not be confirmed. Your preview is still here. Retry to check the same publication.")
            }
        }
    }
    func discard(backup: BackupSyncModel?) async {
        guard !published, let stage, let backup else { derivatives = [:]; return }
        do {
            let access = try backup.sharingAccess()
            try await access.transport.abandon(stage.revisionID)
            try await access.transport.cleanup(access.journal.workspaceID)
            self.stage = nil; input = nil; derivatives = [:]; operationID = UUID()
        } catch { message = String(localized: "Unused publication cleanup could not be confirmed. Check Client Sharing before retrying.") }
    }
}
