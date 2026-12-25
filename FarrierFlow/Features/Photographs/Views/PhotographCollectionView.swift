import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct PhotographCollectionView: View {
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @State private var model: PhotographCollectionModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var showsPhotoPicker = false
    @State private var showsPhotoSources = false
    @State private var showsCamera = false
    @State private var selectedPhotograph: PhotographItem?
    @State private var pendingDeletion: PhotographItem?
    private let library: PhotographLibrary

    init(
        visitHorseID: PersistentIdentifier,
        horseName: String,
        library: PhotographLibrary
    ) {
        self.library = library
        _model = State(
            initialValue: PhotographCollectionModel(
                visitHorseID: visitHorseID,
                horseName: horseName,
                library: library
            )
        )
    }

    var body: some View {
        content
            .farrierFlowScreenBackground()
            .overlay {
                if model.isProcessing {
                    ProgressView("Processing Photo…")
                        .padding()
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
            }
            .navigationTitle("Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if subscription.allowsMutations {
                ToolbarItem(placement: .topBarTrailing) {
                    addMenu
                        .farrierFlowToolbarAction()
                }
                }
            }
            .task {
                model.load()
            }
            .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in model.load() }
            .onChange(of: backupSync?.runtime?.photographsVersion) { _, _ in
                model.load()
                if let selectedPhotograph {
                    self.selectedPhotograph = model.items.first { $0.id == selectedPhotograph.id }
                }
            }
            .onReceive(
                NotificationCenter.default.publisher(
                    for: UIApplication.protectedDataDidBecomeAvailableNotification
                )
            ) { _ in
                model.load()
            }
            .onChange(of: pickerItem) { _, item in
                guard let item else { return }
                Task {
                    defer { pickerItem = nil }
                    if let data = try? await item.loadTransferable(type: Data.self) {
                        guard subscription.allowsMutations else { return }
                        await model.add(sourceData: data)
                    } else {
                        model.alert = FeatureAlert(
                            title: "Couldn’t Import Photo",
                            message: "The selected image couldn’t be read. Choose another image."
                        )
                    }
                }
            }
            .sheet(isPresented: $showsCamera) {
                CameraCaptureView { data in
                    Task {
                        guard subscription.allowsMutations else { return }
                        await model.add(sourceData: data)
                    }
                } onFailure: {
                    model.alert = FeatureAlert(
                        title: "Couldn’t Capture Photo",
                        message: "The captured image couldn’t be read. Try taking another photo."
                    )
                }
                .ignoresSafeArea()
            }
            .photosPicker(
                isPresented: $showsPhotoPicker,
                selection: $pickerItem,
                matching: .images
            )
            .sheet(item: $selectedPhotograph) { item in
                PhotographFullImageView(
                    item: item,
                    url: library.canonicalURL(for: item.id),
                    horseName: model.horseName,
                    position: model.items.firstIndex(where: { $0.id == item.id })
                        .map { $0 + 1 } ?? 1,
                    total: model.items.count
                )
            }
            .alert(
                "Delete Photo?",
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                presenting: pendingDeletion
            ) { item in
                Button("Delete", role: .destructive) {
                    guard subscription.allowsMutations else { return }
                    Task {
                        await model.delete(id: item.id)
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { item in
                if item.availability == .available { Text("You can’t recover this photo after deleting it.") }
            }
            .tint(.primary)
            .alert(item: $model.alert) {
                Alert(title: Text($0.title), message: Text($0.message))
            }
    }

    @ViewBuilder
    private var content: some View {
        if model.isLoading, model.items.isEmpty {
            ProgressView("Loading Photos…")
        } else if model.hasInitialLoadFailure {
            unavailableContent
        } else if model.items.isEmpty {
            emptyPhotos
        } else {
            VStack(spacing: 0) {
                if model.loadState == .failed {
                    refreshFailure
                }

                ScrollView {
                    PhotographGrid(
                        items: model.items,
                        library: library,
                        horseName: model.horseName,
                        onOpen: { selectedPhotograph = $0 },
                        onDelete: subscription.allowsMutations ? { pendingDeletion = $0 } : nil
                    )

                    if !model.canAdd,
                       model.availableCount >= PhotographConstants.maximumPhotographsPerVisitHorse {
                        Text("This horse has 16 photos. Delete one before adding another.")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                            .padding(.horizontal)
                            .accessibilityIdentifier("photograph-limit-message")
                    }
                }
            }
        }
    }

    private var emptyPhotos: some View {
        let canAdd = subscription.allowsMutations && model.canAdd
        let cameraAvailable = canAdd && cameraCanBeOffered
        let description: Text? = canAdd
            ? (cameraAvailable ? Text("Add a photo with the camera or photo library.") : Text("Add a photo from your photo library."))
            : nil

        return List {
            RecordEmptyStateRow("No Photos", description: description) {
                if cameraAvailable {
                    Button { showsPhotoSources = true } label: {
                        Label("Add Photo", systemImage: "plus")
                            .farrierFlowStandardPrimaryActionLabel()
                    }
                    .farrierFlowStandardPrimaryAction()
                    .accessibilityIdentifier("photograph-empty-add-action")
                    .confirmationDialog("Add Photo", isPresented: $showsPhotoSources) {
                        addPhotoOptions
                    }
                } else if canAdd {
                    Button { showsPhotoPicker = true } label: {
                        Label("Photo Library", systemImage: "photo.on.rectangle")
                            .farrierFlowStandardPrimaryActionLabel()
                    }
                    .farrierFlowStandardPrimaryAction()
                    .accessibilityIdentifier("photograph-empty-add-action")
                }
            }
        }
        .farrierFlowScrollBackground()
    }

    private var unavailableContent: some View {
        List {
            RecordEmptyStateRow("Photos Unavailable", description: loadFailureMessage) {
                Button { model.load() } label: {
                    Label("Retry", systemImage: "arrow.clockwise")
                        .farrierFlowStandardPrimaryActionLabel()
                }
                .farrierFlowStandardPrimaryAction()
            }
        }
        .farrierFlowScrollBackground()
    }

    private var refreshFailure: some View {
        HStack(alignment: .firstTextBaseline) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Photos Unavailable")
                    .font(.subheadline.weight(.semibold))
                loadFailureMessage
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            Spacer()
            Button("Retry") {
                model.load()
            }
        }
        .padding()
        .background(.bar)
    }

    private var loadFailureMessage: Text {
        if let loadFailure = model.loadFailure {
            Text(loadFailure.message)
        } else {
            Text("The photos couldn’t be loaded. Try again.")
        }
    }

    private var addMenu: some View {
        Menu {
            addPhotoOptions
        } label: {
            Label("Add Photo", systemImage: "plus")
        }
        .disabled(!model.canAdd)
        .accessibilityIdentifier("photograph-add-menu")
        .accessibilityValue(addMenuAccessibilityValue)
    }

    @ViewBuilder
    private var addPhotoOptions: some View {
        Button {
            requestCamera()
        } label: {
            Label("Camera", systemImage: "camera")
        }

        Button {
            showsPhotoPicker = true
        } label: {
            Label("Photo Library", systemImage: "photo.on.rectangle")
        }
    }

    private var addMenuAccessibilityValue: String {
        switch model.loadState {
        case .loading:
            "Loading photos"
        case .loaded:
            "\(model.availableCount) of \(PhotographConstants.maximumPhotographsPerVisitHorse)"
        case .failed:
            "Photos unavailable"
        }
    }

    private func requestCamera() {
        guard cameraIsAvailable else {
            model.alert = FeatureAlert(
                title: "Camera Unavailable",
                message: "Use the photo library to add a photo on this device."
            )
            return
        }

        Task {
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                showsCamera = true
            case .notDetermined:
                if await AVCaptureDevice.requestAccess(for: .video) {
                    showsCamera = true
                } else {
                    showCameraPermissionError()
                }
            case .denied, .restricted:
                showCameraPermissionError()
            @unknown default:
                showCameraPermissionError()
            }
        }
    }

    private var cameraIsAvailable: Bool {
        #if DEBUG
        if UITestLaunchConfiguration().forcesCameraUnavailable {
            return false
        }
        #endif
        return UIImagePickerController.isSourceTypeAvailable(.camera)
    }

    private var cameraCanBeOffered: Bool {
        cameraIsAvailable && [.authorized, .notDetermined].contains(AVCaptureDevice.authorizationStatus(for: .video))
    }

    private func showCameraPermissionError() {
        model.alert = FeatureAlert(
            title: "Camera Access Needed",
            message: "Allow camera access in Settings, or use the photo library."
        )
    }
}

struct PhotographGrid: View {
    let items: [PhotographItem]
    let library: PhotographLibrary
    let horseName: String
    let onOpen: (PhotographItem) -> Void
    var onDelete: ((PhotographItem) -> Void)? = nil

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 12)], spacing: 12) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                PhotographGridItemView(
                    item: item,
                    url: library.canonicalURL(for: item.id),
                    horseName: horseName,
                    position: index + 1,
                    total: items.count,
                    onOpen: { onOpen(item) },
                    onDelete: onDelete.map { delete in { delete(item) } }
                )
            }
        }
        .padding()
    }
}

private struct PhotographGridItemView: View {
    @Environment(\.recordDates) private var recordDates
    let item: PhotographItem
    let url: URL
    let horseName: String
    let position: Int
    let total: Int
    let onOpen: () -> Void
    let onDelete: (() -> Void)?

    var body: some View {
        VStack(spacing: SpacingTokens.rowContent) {
            Button(action: onOpen) {
                PhotographThumbnailView(
                    item: item,
                    url: url,
                    position: position,
                    total: total
                )
            }
            .buttonStyle(.plain)

            HStack {
                Text(verbatim: recordDates.date(item.createdAt))
                    .font(.caption)
                    .foregroundStyle(ColorTokens.textSecondary)
                Spacer()
                if let onDelete {
                    Button(role: .destructive, action: onDelete) {
                        Image(systemName: "trash")
                            .foregroundStyle(ColorTokens.destructive)
                            .frame(minWidth: SpacingTokens.minimumTouchTarget,
                                   minHeight: SpacingTokens.minimumTouchTarget)
                            .background(ColorTokens.destructiveTint, in: .circle)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.borderless)
                    .accessibilityLabel("Delete photo \(position) of \(total) for \(horseName)")
                    .accessibilityIdentifier("photograph-delete-\(position)")
                }
            }
        }
    }
}
