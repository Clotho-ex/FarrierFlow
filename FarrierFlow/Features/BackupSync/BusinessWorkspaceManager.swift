import Foundation
import Observation
import SwiftData
import SwiftUI

struct BusinessWorkspace {
    let id: String
    let container: ModelContainer
    let photoStore: PhotographFileStore
    let preferences: UserDefaults

    var isOriginal: Bool { id == BusinessWorkspaceManifest.originalID }
}

nonisolated struct RetainedBusinessDescriptor: Codable, Hashable, Identifiable, Sendable {
    let id: String
    let name: String?
    let archivedAt: Date
}

struct RetainedBusinessArchive {
    let descriptor: RetainedBusinessDescriptor
    let container: ModelContainer
    let photoStore: PhotographFileStore

    var id: String { descriptor.id }
    var name: String { descriptor.name ?? String(localized: "Previous Business") }
    var archivedAt: Date { descriptor.archivedAt }
}

private nonisolated struct BusinessWorkspaceManifest: Codable {
    static let originalID = "original"
    var activeID = originalID
    var archives: [RetainedBusinessDescriptor] = []

    var isValid: Bool {
        let ids = archives.map(\.id) + [activeID]
        return Set(ids).count == ids.count &&
            ids.allSatisfy { $0 == Self.originalID || UUID(uuidString: $0)?.uuidString == $0 } &&
            ids.contains(Self.originalID)
    }
}

nonisolated enum BusinessWorkspaceError: LocalizedError, Equatable {
    case archiveUnavailable, workspaceUnavailable, importRequiresEmptyBusiness, differentCurrency, importInProgress, photoUnavailable

    var errorDescription: String? {
        switch self {
        case .archiveUnavailable:
            String(localized: "FarrierFlow couldn’t open this previous business. Try again after unlocking your iPhone.")
        case .workspaceUnavailable:
            String(localized: "FarrierFlow couldn’t open the new business. Your current business is still on this iPhone.")
        case .importRequiresEmptyBusiness:
            String(localized: "Set up the new business before importing, then import before adding records or services. You can still browse and export this archive.")
        case .differentCurrency:
            String(localized: "Set the new business to the archive’s currency before importing. Existing invoice amounts keep their original currency.")
        case .importInProgress:
            String(localized: "An import is already in progress.")
        case .photoUnavailable:
            String(localized: "A photo file is unavailable on this iPhone. You can still export the archive with the records and photos available here.")
        }
    }
}

@MainActor
@Observable
final class BusinessWorkspaceManager {
    private let directory: URL
    private let originalStoreURL: URL
    private let originalPhotos: PhotographFileStore
    private let manifestURL: URL
    private var manifest: BusinessWorkspaceManifest
    private(set) var active: BusinessWorkspace
    private(set) var isImporting = false

    var archives: [RetainedBusinessDescriptor] { manifest.archives }

    init(directory: URL, originalStoreURL: URL, originalPhotos: PhotographFileStore,
         originalPreferences: UserDefaults, openOriginal: () throws -> ModelContainer) throws {
        self.directory = directory
        self.originalStoreURL = originalStoreURL
        self.originalPhotos = originalPhotos
        let manifestURL = directory.appending(path: "businesses.json")
        self.manifestURL = manifestURL
        let manifest: BusinessWorkspaceManifest
        do {
            manifest = try JSONDecoder().decode(BusinessWorkspaceManifest.self, from: Data(contentsOf: manifestURL))
        } catch let error as CocoaError where error.code == .fileReadNoSuchFile {
            manifest = BusinessWorkspaceManifest()
        }
        guard manifest.isValid else { throw BusinessWorkspaceError.workspaceUnavailable }
        self.manifest = manifest
        if manifest.activeID == BusinessWorkspaceManifest.originalID {
            active = BusinessWorkspace(id: manifest.activeID, container: try openOriginal(),
                                       photoStore: originalPhotos, preferences: originalPreferences)
        } else {
            active = try Self.openWorkspace(id: manifest.activeID, in: directory, create: false)
        }
    }

    func startSeparateBusiness(backup: BackupSyncModel) throws {
        guard !isImporting, !backup.isBusy, backup.deletion?.canStartSeparateBusiness == true,
              try SyncJournalStore(container: active.container).retainedDeletion()?.completed == true,
              !active.container.mainContext.hasChanges else {
            throw BusinessWorkspaceError.workspaceUnavailable
        }
        let profile = try active.container.mainContext.fetch(FetchDescriptor<BusinessProfile>()).first
        let archive = RetainedBusinessDescriptor(id: active.id, name: profile?.name, archivedAt: .now)
        let nextID = UUID().uuidString
        let next = try Self.openWorkspace(id: nextID, in: directory, create: true)
        var nextManifest = manifest
        nextManifest.archives.insert(archive, at: 0)
        nextManifest.activeID = nextID
        // Publish the switch only after the new store and the archive reference are durable.
        // The original store (including its cloud deletion fence) and JPEGs stay in place.
        try JSONEncoder().encode(nextManifest).write(to: manifestURL,
            options: [.atomic, .completeFileProtectionUntilFirstUserAuthentication])
        backup.setBusinessActive(false)
        manifest = nextManifest
        active = next
    }

    func openArchive(_ descriptor: RetainedBusinessDescriptor) throws -> RetainedBusinessArchive {
        guard archives.contains(descriptor) else { throw BusinessWorkspaceError.archiveUnavailable }
        let folder = Self.workspaceDirectory(id: descriptor.id, in: directory)
        let isOriginal = descriptor.id == BusinessWorkspaceManifest.originalID
        let url = isOriginal ? originalStoreURL : folder.appending(path: "Business.store")
        guard FileManager.default.fileExists(atPath: url.path) else { throw BusinessWorkspaceError.archiveUnavailable }
        let container = try ModelContainerFactory.businessStore(at: url, allowsSave: false)
        container.mainContext.autosaveEnabled = false
        guard try SyncJournalStore(container: container).retainedDeletion()?.completed == true else {
            throw BusinessWorkspaceError.archiveUnavailable
        }
        return RetainedBusinessArchive(descriptor: descriptor, container: container,
            photoStore: isOriginal ? originalPhotos : Self.photoStore(in: folder))
    }

    func canImport(_ archive: RetainedBusinessArchive) -> Bool {
        guard !active.isOriginal, !isImporting, archives.contains(archive.descriptor),
              !active.container.mainContext.hasChanges,
              let records = try? importDestinationRecords() else { return false }
        return records.count == 1 && records.first?.kind == .businessProfile
    }

    func importArchive(_ archive: RetainedBusinessArchive) async throws {
        guard !isImporting else { throw BusinessWorkspaceError.importInProgress }
        guard canImport(archive) else { throw BusinessWorkspaceError.importRequiresEmptyBusiness }
        isImporting = true
        defer { isImporting = false }

        let current = try importDestinationRecords()
        let source = try SyncGraphCodec.capture(in: archive.container.mainContext)
        let transfer = try BusinessArchiveTransfer.importPlan(source: source, destination: current)
        let sourcePhotos = archive.photoStore
        let destinationPhotos = active.photoStore
        let staged = try await Task.detached(priority: .userInitiated) {
            try transfer.stagePhotos(from: sourcePhotos)
        }.value
        defer { staged.remove() }
        let context = active.container.mainContext
        var installed: [URL] = []
        do {
            try Task.checkCancellation()
            // A cloud restore or an editor may save while the files are being copied.
            guard !context.hasChanges, try importDestinationRecords() == current else {
                throw BusinessWorkspaceError.importRequiresEmptyBusiness
            }
            try staged.install(in: destinationPhotos, tracking: &installed)
            try SyncGraphCodec.apply(transfer.records, in: context)
        } catch {
            for file in installed { try? destinationPhotos.removeManagedFile(at: file) }
            throw error
        }
    }

    private func importDestinationRecords() throws -> [SyncRecord] {
        guard try SyncJournalStore(container: active.container).retainedDeletion() == nil else {
            throw BusinessWorkspaceError.importRequiresEmptyBusiness
        }
        return try SyncGraphCodec.capture(in: ModelContext(active.container))
    }

    func exportArchive(_ archive: RetainedBusinessArchive) async throws -> URL {
        guard archives.contains(archive.descriptor) else { throw BusinessWorkspaceError.archiveUnavailable }
        let records = try SyncGraphCodec.capture(in: archive.container.mainContext)
        let history = try InvoiceHistoryArchiveReader(container: archive.container).archives()
        let photos = archive.photoStore
        return try await Task.detached(priority: .userInitiated) {
            try BusinessArchiveTransfer.export(records: records, history: history, photos: photos)
        }.value
    }

    private static func openWorkspace(id: String, in directory: URL, create: Bool) throws -> BusinessWorkspace {
        let folder = workspaceDirectory(id: id, in: directory)
        let url = folder.appending(path: "Business.store")
        guard let preferences = UserDefaults(suiteName: "FarrierFlow.Business.\(id)") else {
            throw BusinessWorkspaceError.workspaceUnavailable
        }
        if create {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
            CloudAccountSession.chooseLocalOnly(in: preferences)
            preferences.set(true, forKey: "clientCompanion.explicitlySignedOut")
            preferences.set(AppExperience.farrier.rawValue, forKey: "app.experience")
        } else if !FileManager.default.fileExists(atPath: url.path) {
            throw BusinessWorkspaceError.workspaceUnavailable
        }
        return BusinessWorkspace(id: id, container: try ModelContainerFactory.businessStore(at: url),
                                 photoStore: photoStore(in: folder), preferences: preferences)
    }

    private static func workspaceDirectory(id: String, in directory: URL) -> URL {
        directory.appending(path: id, directoryHint: .isDirectory)
    }

    private static func photoStore(in folder: URL) -> PhotographFileStore {
        PhotographFileStore(applicationSupportURL: folder)
    }
}

extension EnvironmentValues {
    @Entry var businessWorkspace: BusinessWorkspaceManager? = nil
}
