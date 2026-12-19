import SwiftData
import SwiftUI
import UIKit

struct PhotographCountLabel: View {
    @State private var model: PhotographPreviewModel

    init(visitHorseID: PersistentIdentifier, library: PhotographLibrary) {
        _model = State(
            initialValue: PhotographPreviewModel(
                visitHorseID: visitHorseID,
                library: library
            )
        )
    }

    var body: some View {
        Group {
            switch model.state {
            case .loading:
                ProgressView()
            case .loaded(let items):
                Text(items.count, format: .number)
                    .rollingStateText(value: items.count)
            case .unavailable:
                Text("Unavailable")
            }
        }
        .task {
            model.load()
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )
        ) { _ in
            model.load()
        }
        .accessibilityLabel(accessibilityValue)
    }

    private var accessibilityValue: String {
        switch model.state {
        case .loading:
            "Loading photos"
        case .loaded(let items):
            "\(items.count) photos"
        case .unavailable:
            "Photos unavailable"
        }
    }
}
