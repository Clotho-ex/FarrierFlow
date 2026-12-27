import Foundation
import Observation
import OSLog
import SwiftData

@MainActor
@Observable
final class PhotographCollectionModel {
    private static let logger = Logger(
        subsystem: "com.farrierflow.yusufcan.FarrierFlow",
        category: "PhotographCollection"
    )

    @ObservationIgnored private let library: PhotographLibrary
    @ObservationIgnored private let recordingIdentity: VisitHorseRecordingIdentity?
    let visitHorseID: PersistentIdentifier
    let horseName: String

    @ObservationIgnored private let itemsLoader: @MainActor (PersistentIdentifier) throws -> [PhotographItem]
    private(set) var items: [PhotographItem] = []
    private(set) var loadState: PhotographCollectionLoadState = .loading
    private(set) var isProcessing = false
    private(set) var loadFailure: FeatureAlert?
    private(set) var horseDetailsChanged = false
    var alert: FeatureAlert?

    var isLoading: Bool {
        loadState == .loading
    }

    var hasInitialLoadFailure: Bool {
        loadState == .failed && items.isEmpty
    }

    var availableCount: Int {
        items.count { $0.availability == .available }
    }

    var canAdd: Bool {
        loadState == .loaded
            && !isProcessing
            && availableCount < PhotographConstants.maximumPhotographsPerVisitHorse
    }

    init(
        visitHorseID: PersistentIdentifier,
        horseName: String,
        library: PhotographLibrary,
        recordingIdentity: VisitHorseRecordingIdentity? = nil,
        itemsLoader: (@MainActor (PersistentIdentifier) throws -> [PhotographItem])? = nil
    ) {
        self.visitHorseID = visitHorseID
        self.horseName = horseName
        self.library = library
        self.recordingIdentity = recordingIdentity
        self.itemsLoader = itemsLoader ?? { try library.items(for: $0) }
    }

    func load() {
        if items.isEmpty {
            loadState = .loading
        }
        do {
            items = try itemsLoader(visitHorseID)
            loadState = .loaded
            loadFailure = nil
        } catch {
            Self.logger.error("Failed to load photographs: \(error, privacy: .public)")
            loadState = .failed
            loadFailure = loadErrorAlert(for: error)
        }
    }

    func add(sourceData: Data) async -> Bool {
        guard canAdd, !horseDetailsChanged else {
            if availableCount >= PhotographConstants.maximumPhotographsPerVisitHorse {
                alert = FeatureAlert(
                    title: "Photo Limit Reached",
                    message: "This horse already has 16 photos. Delete one before adding another."
                )
            }
            return false
        }
        isProcessing = true
        defer { isProcessing = false }

        do {
            _ = try await library.add(sourceData: sourceData, to: visitHorseID, recordingIdentity: recordingIdentity)
            load()
            return true
        } catch PhotographLibraryError.horseDetailsChanged {
            showHorseDetailsChanged()
            return false
        } catch {
            Self.logger.error("Failed to add photograph: \(error, privacy: .public)")
            alert = addErrorAlert(for: error)
            return false
        }
    }

    func delete(ids: Set<UUID>) async -> Bool {
        guard !isProcessing, loadState == .loaded, !ids.isEmpty, !horseDetailsChanged else { return false }
        isProcessing = true
        defer { isProcessing = false }

        do {
            try await library.delete(ids: ids, from: visitHorseID, recordingIdentity: recordingIdentity)
            load()
            return true
        } catch PhotographLibraryError.horseDetailsChanged {
            showHorseDetailsChanged()
            return false
        } catch {
            Self.logger.error("Failed to delete photographs: \(error, privacy: .public)")
            load()
            alert = ids.count == 1
                ? FeatureAlert(title: "Couldn’t Delete Photo", message: "Try again.")
                : FeatureAlert(title: "Couldn’t Delete Photos", message: "Try again.")
            return false
        }
    }

    private func showHorseDetailsChanged() {
        horseDetailsChanged = true
        alert = FeatureAlert(
            title: "Horse Details Changed",
            message: "Reopen Photos from the visit to verify the horse before changing photos."
        )
    }

    private func addErrorAlert(for error: any Error) -> FeatureAlert {
        if error as? PhotographLibraryError == .photographLimitReached {
            return FeatureAlert(
                title: "Photo Limit Reached",
                message: "This horse already has 16 photos. Delete one before adding another."
            )
        }
        if error as? PhotographLibraryError == .insufficientStorage {
            return FeatureAlert(
                title: "Not Enough Storage",
                message: "Free some device storage, then try adding the photo again."
            )
        }
        return FeatureAlert(
            title: "Couldn’t Add Photo",
            message: "The image couldn’t be processed or saved. Try again."
        )
    }

    private func loadErrorAlert(for error: any Error) -> FeatureAlert {
        if error as? PhotographLibraryError == .protectedDataUnavailable {
            return FeatureAlert(
                title: "Photos Unavailable",
                message: "Unlock your device, then try again."
            )
        }
        return FeatureAlert(
            title: "Photos Unavailable",
            message: "The photos couldn’t be loaded. Try again."
        )
    }
}
