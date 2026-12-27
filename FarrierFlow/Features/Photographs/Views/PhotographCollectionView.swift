import AVFoundation
import PhotosUI
import SwiftData
import SwiftUI
import UIKit

struct PhotographCollectionView: View {
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.locale) private var locale
    @Namespace private var toolbarGlass
    @State private var model: PhotographCollectionModel
    @State private var pickerItem: PhotosPickerItem?
    @State private var showsPhotoPicker = false
    @State private var showsCamera = false
    @State private var selectedPhotograph: PhotographItem?
    @State private var isSelecting = false
    @State private var selectedIDs: Set<UUID> = []
    @State private var pendingDeletion: Set<UUID>?
    private let library: PhotographLibrary
    private let horseContext: PhotographHorseContext?
    private let allowsPhotoEditing: Bool

    init(
        visitHorseID: PersistentIdentifier,
        horseName: String,
        library: PhotographLibrary,
        horseContext: PhotographHorseContext? = nil,
        allowsPhotoEditing: Bool = true,
        recordingIdentity: VisitHorseRecordingIdentity? = nil
    ) {
        self.library = library
        self.horseContext = horseContext
        self.allowsPhotoEditing = allowsPhotoEditing
        _model = State(
            initialValue: PhotographCollectionModel(
                visitHorseID: visitHorseID,
                horseName: horseName,
                library: library, recordingIdentity: recordingIdentity
            )
        )
    }

    private var canEditPhotos: Bool {
        allowsPhotoEditing && subscription.allowsMutations && !model.horseDetailsChanged
    }

    var body: some View {
        content
            .farrierFlowScreenBackground()
            .safeAreaInset(edge: .top, spacing: 0) {
                if let horseContext {
                    VisitPinnedHorseContext {
                        horseContextHeader(horseContext)
                            .padding(.horizontal, SpacingTokens.standard)
                    }
                }
            }
            .overlay {
                if model.isProcessing {
                    ProgressView("Updating Photos…")
                        .padding()
                        .background(.regularMaterial, in: .rect(cornerRadius: 12))
                }
            }
            .navigationTitle("Photos")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                if canEditPhotos {
                    if #available(iOS 26, *) {
                        ToolbarItem(placement: .topBarTrailing) {
                            glassToolbarControls
                        }
                        .sharedBackgroundVisibility(.hidden)
                    } else {
                        ToolbarItem(placement: .topBarTrailing) {
                            HStack(spacing: SpacingTokens.compact) {
                                if isSelecting || !model.items.isEmpty {
                                    selectionModeButton
                                }
                                if !isSelecting {
                                    addMenu.farrierFlowToolbarAction()
                                        .transition(reduceMotion ? .identity : .opacity)
                                }
                            }
                        }
                    }
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if isSelecting, canEditPhotos {
                    selectionControls
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
            .task {
                model.load()
            }
            .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in model.load() }
            .onChange(of: backupSync?.runtime?.photographsVersion) { _, _ in model.load() }
            .onChange(of: model.items) { _, items in
                selectedIDs.formIntersection(items.map(\.id))
                if items.isEmpty { endSelection() }
                if let selectedPhotograph {
                    self.selectedPhotograph = items.first { $0.id == selectedPhotograph.id }
                }
            }
            .onChange(of: canEditPhotos) { _, allowsMutations in
                if !allowsMutations { endSelection() }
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
                        guard canEditPhotos else { return }
                        if await model.add(sourceData: data) { ActionCompletionFeedback.play() }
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
                        guard canEditPhotos else { return }
                        if await model.add(sourceData: data) { ActionCompletionFeedback.play() }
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
                pendingDeletion?.count == 1 ? "Delete Photo?" : "Delete Selected Photos?",
                isPresented: Binding(
                    get: { pendingDeletion != nil },
                    set: { if !$0 { pendingDeletion = nil } }
                ),
                presenting: pendingDeletion
            ) { ids in
                Button("Delete", role: .destructive) {
                    guard canEditPhotos else { return }
                    Task {
                        if await model.delete(ids: ids) {
                            endSelection()
                            ActionCompletionFeedback.play()
                        }
                    }
                }
                Button("Cancel", role: .cancel) {}
            } message: { _ in
                Text("This cannot be undone")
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
                        onOpen: { selectedPhotograph = $0 },
                        selection: isSelecting ? $selectedIDs : nil
                    )

                    if canEditPhotos, !model.canAdd,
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

    private func horseContextHeader(_ horseContext: PhotographHorseContext) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            Text(verbatim: model.horseName)
                .font(Typography.recordTitle)
            ForEach(horseContext.details) { detail in
                let description = detail.accessibilitySummary(locale: locale)
                Text(verbatim: detail.kind == .safetyNotes ? (detail.value ?? description) : description)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityLabel(Text(verbatim: description))
            }
            if let clientName = horseContext.clientName {
                Text(verbatim: clientName)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .font(.footnote)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, SpacingTokens.compact)
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(.isHeader)
        .accessibilityIdentifier("photograph-horse-context")
    }

    @available(iOS 26, *)
    private var glassToolbarControls: some View {
        GlassEffectContainer(spacing: SpacingTokens.compact) {
            HStack(spacing: SpacingTokens.compact) {
                if isSelecting || !model.items.isEmpty {
                    selectionModeButton
                        .buttonStyle(.plain)
                        .glassEffect(.regular.interactive(), in: .capsule)
                        .glassEffectID("select", in: toolbarGlass)
                }
                if !isSelecting {
                    addMenu
                        .buttonStyle(.plain)
                        .farrierFlowToolbarAction()
                        .glassEffect(.regular.interactive(), in: .circle)
                        .glassEffectID("add", in: toolbarGlass)
                        .glassEffectTransition(reduceMotion ? .identity : .matchedGeometry)
                        .transition(reduceMotion ? .identity : .opacity)
                }
            }
        }
    }

    private var selectionModeButton: some View {
        Button {
            if isSelecting {
                endSelection()
            } else {
                withAnimation(selectionAnimation) { isSelecting = true }
            }
        } label: {
            Text(isSelecting ? "Cancel" : "Select")
                .contentTransition(reduceMotion ? .identity : .opacity)
                .padding(.horizontal, SpacingTokens.related)
                .frame(minHeight: SpacingTokens.minimumTouchTarget)
                .contentShape(.capsule)
        }
        .farrierFlowToolbarAction(tint: ColorTokens.textPrimary)
        .disabled(model.isProcessing || (!isSelecting && model.loadState != .loaded))
        .accessibilityIdentifier("photograph-select-action")
    }

    @ViewBuilder
    private var selectionControls: some View {
        if #available(iOS 26, *) {
            GlassEffectContainer(spacing: 0) {
                floatingSelectionControls
            }
        } else {
            floatingSelectionControls
        }
    }

    private var floatingSelectionControls: some View {
        HStack(spacing: SpacingTokens.related) {
            if #available(iOS 26, *) {
                selectionStatus.glassEffect(.regular, in: .capsule)
                Spacer(minLength: 0)
                deleteSelectionButton.glassEffect(.regular.interactive(), in: .circle)
            } else {
                selectionStatus.background(.regularMaterial, in: .capsule)
                Spacer(minLength: 0)
                deleteSelectionButton.background(.regularMaterial, in: .circle)
            }
        }
        .padding(.horizontal, SpacingTokens.standard)
        .padding(.vertical, SpacingTokens.compact)
    }

    private var selectionStatus: some View {
        let isEmpty = selectedIDs.isEmpty
        return ZStack(alignment: .leading) {
            if isEmpty {
                Text("Select photos")
                    .transition(reduceMotion ? .identity : .push(from: .bottom))
            } else {
                Text("\(selectedIDs.count) selected")
                    .rollingStateText(value: selectedIDs.count)
                    .transition(reduceMotion ? .identity : .push(from: .bottom))
            }
        }
        .font(.subheadline)
        .foregroundStyle(ColorTokens.textPrimary)
        .clipped()
        .padding(.horizontal, SpacingTokens.related)
        .padding(.vertical, SpacingTokens.compact)
        .animation(selectionAnimation, value: isEmpty)
        .accessibilityRepresentation {
            Text(isEmpty ? "Select photos" : "\(selectedIDs.count) selected")
        }
        .accessibilityIdentifier("photograph-selection-status")
    }

    private var deleteSelectionButton: some View {
        Button {
            pendingDeletion = selectedIDs
        } label: {
            Image(systemName: "trash")
                .font(.system(size: 20, weight: .medium))
                .frame(width: SpacingTokens.minimumTouchTarget, height: SpacingTokens.minimumTouchTarget)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(selectedIDs.isEmpty || model.isProcessing || model.loadState != .loaded)
        .accessibilityLabel("Delete selected photos")
        .accessibilityIdentifier("photograph-delete-selection")
    }

    private var selectionAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.25)
    }

    private func endSelection() {
        withAnimation(selectionAnimation) {
            isSelecting = false
            selectedIDs.removeAll()
            pendingDeletion = nil
        }
    }

    private var emptyPhotos: some View {
        let canAdd = canEditPhotos && model.canAdd
        let cameraAvailable = canAdd && cameraCanBeOffered

        return List {
            RecordEmptyStateRow("No Photos") {
                if cameraAvailable {
                    Menu {
                        addPhotoOptions
                    } label: {
                        Text("Add Photo")
                            .fixedSize(horizontal: false, vertical: true)
                            .farrierFlowStandardPrimaryActionLabel()
                    }
                    .farrierFlowStandardPrimaryAction()
                    .accessibilityIdentifier("photograph-empty-add-action")
                } else if canAdd {
                    Button { showsPhotoPicker = true } label: {
                        Text("Photo Library")
                            .fixedSize(horizontal: false, vertical: true)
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
            Image(systemName: "plus")
                .font(.system(size: 20, weight: .medium))
                .frame(width: SpacingTokens.minimumTouchTarget, height: SpacingTokens.minimumTouchTarget)
                .contentShape(.circle)
        }
        .disabled(!model.canAdd)
        .accessibilityLabel("Add Photo")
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
        .accessibilityIdentifier("photograph-add-library-option")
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
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    let items: [PhotographItem]
    let library: PhotographLibrary
    let onOpen: (PhotographItem) -> Void
    var selection: Binding<Set<UUID>>?

    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: dynamicTypeSize.isAccessibilitySize ? 250 : 140),
                                    spacing: SpacingTokens.related)],
                  spacing: SpacingTokens.related) {
            ForEach(Array(items.enumerated()), id: \.element.id) { index, item in
                PhotographGridItemView(
                    item: item,
                    url: library.canonicalURL(for: item.id),
                    position: index + 1,
                    total: items.count,
                    isSelecting: selection != nil,
                    isSelected: selection?.wrappedValue.contains(item.id) == true
                ) {
                    if let selection {
                        if selection.wrappedValue.remove(item.id) == nil {
                            selection.wrappedValue.insert(item.id)
                        }
                    } else {
                        onOpen(item)
                    }
                }
            }
        }
        .padding(SpacingTokens.standard)
    }
}

private struct PhotographGridItemView: View {
    @Environment(\.recordDates) private var recordDates
    let item: PhotographItem
    let url: URL
    let position: Int
    let total: Int
    let isSelecting: Bool
    let isSelected: Bool
    let onTap: () -> Void

    var body: some View {
        Button(action: onTap) {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                PhotographThumbnailView(item: item, url: url, position: position, total: total)
                    .accessibilityHidden(true)
                    .overlay(alignment: .topTrailing) {
                        if isSelecting {
                            Image(systemName: isSelected ? "checkmark" : "circle")
                                .font(.system(size: 12, weight: .semibold))
                                .foregroundStyle(isSelected ? ColorTokens.onBrand : .white)
                                .frame(width: 26, height: 26)
                                .background(isSelected ? ColorTokens.brandPrimary : .black.opacity(0.6), in: .circle)
                                .padding(SpacingTokens.compact)
                                .accessibilityHidden(true)
                        }
                    }
                Text(verbatim: recordDates.date(item.createdAt))
                    .font(.caption)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(SpacingTokens.compact)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(ColorTokens.recordSurface, in: .rect(cornerRadius: SpacingTokens.related))
            .overlay {
                if isSelected {
                    RoundedRectangle(cornerRadius: SpacingTokens.related)
                        .strokeBorder(ColorTokens.brandActionText, lineWidth: 2)
                }
            }
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Photo \(position) of \(total)")
        .accessibilityValue(accessibilityValue)
    }

    private var accessibilityValue: Text {
        if isSelecting {
            return Text(isSelected ? "Selected" : "Not selected")
        }
        if item.availability == .unavailable {
            return Text("Unavailable")
        }
        return Text("Created \(recordDates.dateTime(item.createdAt))")
    }
}
