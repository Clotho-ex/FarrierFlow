import SwiftData
import SwiftUI

nonisolated struct VisitPhotoHorseChoice: Hashable, Identifiable {
    let id: PersistentIdentifier
    let name: String
    let clientName: String?
}

struct VisitAddPhotosRow: View {
    let horses: [VisitPhotoHorseChoice]
    let selectHorse: (VisitPhotoHorseChoice) -> Void

    var body: some View {
        Menu {
            ForEach(horses) { horse in
                Button {
                    selectHorse(horse)
                } label: {
                    if let clientName = horse.clientName {
                        Text("\(horse.name) · \(clientName)")
                    } else {
                        Text(verbatim: horse.name)
                    }
                }
                .accessibilityIdentifier("visit-add-photos-horse-\(horse.name)")
            }
        } label: {
            Label("Add Photos", systemImage: "plus")
                .farrierFlowStandardPrimaryActionLabel()
        }
        .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
        .accessibilityHint("Choose the horse for these photos.")
        .accessibilityIdentifier("visit-add-photos")
    }
}
