import SwiftData
import SwiftUI

struct VisitSummaryPhotoRoute: Hashable {
    let horseID: PersistentIdentifier
}

struct VisitSummaryPhotoGalleryView: View {
    @Environment(PhotographLibrary.self) private var library
    let model: ClientVisitSummaryModel
    let horseID: PersistentIdentifier
    @State private var selectedPhotograph: PhotographItem?

    private var horse: ClientVisitSummarySource.Horse? {
        model.availableHorses.first { $0.id == horseID && model.selection.visitHorseIDs.contains($0.id) }
    }

    var body: some View {
        Group {
            if let horse, !horse.photographs.isEmpty {
                ScrollView {
                    PhotographGrid(
                        items: horse.photographs.map(\.item),
                        library: library,
                        horseName: horse.name,
                        onOpen: { selectedPhotograph = $0 }
                    )
                }
            } else {
                ContentUnavailableView("Photos Unavailable", systemImage: "photo.badge.exclamationmark")
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Photos")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .sheet(item: $selectedPhotograph) { item in
            if let horse, let index = horse.photographs.firstIndex(where: { $0.id == item.id }) {
                PhotographFullImageView(
                    item: horse.photographs[index].item,
                    url: library.canonicalURL(for: item.id),
                    horseName: horse.name,
                    position: index + 1,
                    total: horse.photographs.count,
                    includesInSummary: Binding(
                        get: { model.selection.photographIDs.contains(item.id) },
                        set: { model.includePhoto(item.id, for: horseID, included: $0) }
                    )
                )
            }
        }
        .onChange(of: horse?.photographs.map(\.id)) { _, ids in
            if let selectedPhotograph, ids?.contains(selectedPhotograph.id) != true {
                self.selectedPhotograph = nil
            }
        }
    }
}
