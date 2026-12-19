import Observation
import SwiftData

nonisolated enum PhotographPreviewState: Equatable, Sendable {
    case loading
    case loaded([PhotographItem])
    case unavailable
}

@MainActor
@Observable
final class PhotographPreviewModel {
    @ObservationIgnored private let loader: @MainActor (PersistentIdentifier) throws -> [PhotographItem]
    let visitHorseID: PersistentIdentifier
    private(set) var state: PhotographPreviewState = .loading

    init(
        visitHorseID: PersistentIdentifier,
        library: PhotographLibrary,
        loader: (@MainActor (PersistentIdentifier) throws -> [PhotographItem])? = nil
    ) {
        self.visitHorseID = visitHorseID
        self.loader = loader ?? { try library.items(for: $0) }
    }

    func load() {
        state = .loading
        do {
            state = .loaded(try loader(visitHorseID))
        } catch {
            state = .unavailable
        }
    }
}
