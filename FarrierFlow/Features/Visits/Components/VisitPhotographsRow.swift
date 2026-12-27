import SwiftData
import SwiftUI
import UIKit

struct VisitPhotographsRow: View {
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.modelContext) private var context
    @Environment(\.backupSync) private var backupSync
    @State private var model: PhotographPreviewModel
    let horseName: String
    let library: PhotographLibrary
    let identifier: String
    let hidesEmptyWhenReadOnly: Bool
    let showsEmpty: Bool
    let allowsPhotoEditing: Bool
    let horseContext: PhotographHorseContext?
    let recordingIdentity: VisitHorseRecordingIdentity?
    let onAdd: () -> Void

    init(
        visitHorseID: PersistentIdentifier,
        horseName: String,
        library: PhotographLibrary,
        identifier: String,
        hidesEmptyWhenReadOnly: Bool = false,
        showsEmpty: Bool = true,
        allowsPhotoEditing: Bool = true,
        horseContext: PhotographHorseContext? = nil,
        recordingIdentity: VisitHorseRecordingIdentity? = nil,
        onAdd: @escaping () -> Void
    ) {
        self.horseName = horseName
        self.library = library
        self.identifier = identifier
        self.hidesEmptyWhenReadOnly = hidesEmptyWhenReadOnly
        self.showsEmpty = showsEmpty
        self.allowsPhotoEditing = allowsPhotoEditing
        self.horseContext = horseContext
        self.recordingIdentity = recordingIdentity
        self.onAdd = onAdd
        _model = State(initialValue: PhotographPreviewModel(visitHorseID: visitHorseID, library: library))
    }

    var body: some View {
        Group {
            if showsAddAction {
                VStack {
                    Button(action: onAdd) {
                        Label("Add Photos", systemImage: "plus")
                            .visitActionLabel()
                            .accessibilityIdentifier("visit-photographs-label-\(horseName)")
                    }
                    .farrierFlowBorderedAction()
                    .farrierFlowCardActionShape()
                    .accessibilityHint("View or add photos for this horse")
                    .accessibilityIdentifier(identifier)
                }
            } else if model.state != .loaded([]) || (showsEmpty && !hidesEmptyWhenReadOnly) {
                NavigationLink { destination } label: { photoLabel }
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityLabel(photosAccessibilityLabel)
                    .accessibilityHint(Text("View or add photos for this horse"), isEnabled: canEditPhotos)
                    .accessibilityIdentifier(identifier)
            }
        }
        .task { model.load() }
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in model.load() }
        .onChange(of: backupSync?.runtime?.photographsVersion) { _, _ in model.load() }
        .onReceive(ModelSaveChanges.publisher(in: context.container, entities: ["Photograph"])) { model.load() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            model.load()
        }
    }

    private var destination: some View {
        PhotographCollectionView(
            visitHorseID: model.visitHorseID, horseName: horseName, library: library,
            horseContext: horseContext, allowsPhotoEditing: allowsPhotoEditing, recordingIdentity: recordingIdentity
        )
    }

    private var photoLabel: some View {
        VisitPhotoRowLabel(
            items: items,
            library: library,
            titleIdentifier: "visit-photographs-label-\(horseName)"
        ) {
            switch model.state {
            case .loading:
                ProgressView().controlSize(.small)
            case .loaded:
                photosAccessibilityLabel
            case .unavailable:
                Text("Unavailable")
            }
        }
    }

    private var items: [PhotographItem] {
        guard case .loaded(let items) = model.state else { return [] }
        return items
    }

    private var showsAddAction: Bool {
        showsEmpty && canEditPhotos && model.state == .loaded([])
    }

    private var canEditPhotos: Bool {
        allowsPhotoEditing && subscription.allowsMutations
    }

    private var photosAccessibilityLabel: Text {
        switch model.state {
        case .loading: Text("Loading photos")
        case .loaded(let items): items.count == 1 ? Text("1 photo") : Text("\(items.count) photos")
        case .unavailable: Text("Photos unavailable")
        }
    }
}

struct VisitPhotoRowLabel<Detail: View>: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let items: [PhotographItem]
    let library: PhotographLibrary
    var titleIdentifier = "visit-photos-title"
    @ViewBuilder var detail: () -> Detail

    var body: some View {
        let layout = dynamicTypeSize.isAccessibilitySize && !items.isEmpty
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.compact))
            : AnyLayout(HStackLayout(spacing: SpacingTokens.related))
        layout {
            if items.isEmpty {
                Image(systemName: "photo.on.rectangle")
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityHidden(true)
            } else {
                thumbnails
            }

            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text("Photos")
                    .accessibilityIdentifier(titleIdentifier)
                detail()
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(.rect)
    }

    private var thumbnails: some View {
        ZStack {
            ForEach(Array(items.prefix(3).enumerated()).reversed(), id: \.element.id) { index, item in
                PhotographThumbnailView(
                    item: item,
                    url: library.canonicalURL(for: item.id),
                    position: index + 1,
                    total: items.count
                )
                .frame(width: 48, height: 48)
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.background, lineWidth: 2))
                .rotationEffect(.degrees(Double(index) * 4))
                .offset(x: CGFloat(index) * 3, y: -CGFloat(index) * 3)
            }
        }
        .frame(width: 62, height: 62, alignment: .leading)
        .accessibilityHidden(true)
    }
}
