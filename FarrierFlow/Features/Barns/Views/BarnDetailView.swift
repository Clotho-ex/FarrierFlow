import SwiftData
import SwiftUI

struct BarnDetailView: View {
    private enum EditTarget: Hashable, Identifiable {
        case location, address
        var id: Self { self }
    }

    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @State private var model = BarnDetailModel()
    @State private var editTarget: EditTarget?
    @State private var showsHorseEditor = false
    @State private var showsExistingHorsePicker = false
    @State private var showsDeleteConfirmation = false

    let barnID: PersistentIdentifier
    var allowsHorseLinks = true

    var body: some View {
        Group {
            if let barn = model.barn {
                List {
                    if barn.address == nil, subscription.allowsMutations {
                        BarnAddressSuggestion(barn: barn) { editTarget = .address }
                    }

                    if barn.address != nil || barn.contactNotes != nil {
                        Section {
                            if let address = barn.address {
                                ServiceLocationAddress(address: address, title: "Directions")
                            }
                            if let contactNotes = barn.contactNotes {
                                RecordDetailField("Contact Notes") { Text(verbatim: contactNotes) }
                            }
                        }
                        .listRowBackground(ColorTokens.surface)
                    }

                    Section {
                        if barn.horses.isEmpty {
                            Label(
                                "No horses yet",
                                systemImage: "figure.equestrian.sports"
                            )
                            .foregroundStyle(ColorTokens.textSecondary)
                        } else {
                            ForEach(
                                barn.horses.sorted {
                                    $0.name.localizedStandardCompare($1.name) == .orderedAscending
                                },
                                id: \.id
                            ) { horse in
                                let row = HorseRow(horse: horse, context: .serviceLocationDetail)
                                if allowsHorseLinks {
                                    NavigationLink(value: ClientRoute.horse(horse.id)) { row }
                                        .navigationLinkIndicatorVisibility(.visible)
                                } else {
                                    row
                                }
                            }
                        }
                    } header: {
                        horsesSectionHeader
                            .textCase(nil)
                    }
                    .listRowBackground(ColorTokens.surface)
                }
                .listSectionSpacing(
                    .custom(SpacingTokens.recordSection)
                )
                .farrierFlowScrollBackground()
                .navigationTitle(barn.name)
                .toolbarTitleDisplayMode(.inline)
                .toolbar {
                    if subscription.allowsMutations {
                        ToolbarItemGroup(placement: .topBarTrailing) {
                            Button("Edit", systemImage: "pencil") { editTarget = .location }
                                .labelStyle(.iconOnly)
                                .farrierFlowToolbarAction()
                                .accessibilityIdentifier("barn-edit-action")
                            FarrierFlowToolbarDeleteButton(title: "Delete Service Location") {
                                showsDeleteConfirmation = true
                            }
                            .accessibilityIdentifier("barn-delete-action")
                        }
                    }
                }
                .sheet(item: $editTarget, onDismiss: reload) { target in
                    BarnEditorDestination(barnID: barn.id, focusesAddress: target == .address)
                }
                .sheet(isPresented: $showsHorseEditor, onDismiss: reload) {
                    HorseEditorView(preselectedBarnID: barnID)
                }
                .sheet(isPresented: $showsExistingHorsePicker, onDismiss: reload) {
                    ExistingHorsePickerView(destinationBarnID: barnID)
                }
                .recordDeletionConfirmation(
                    .barn(barnID), isPresented: $showsDeleteConfirmation,
                    title: "Delete Service Location?",
                    accessibilityPrefix: "barn-delete", alert: $model.alert
                ) { dismiss() }
            } else {
                ContentUnavailableView(
                    "Service Location Unavailable",
                    systemImage: "exclamationmark.circle"
                )
            }
        }
        .onAppear(perform: reload)
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in reload() }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
    }

    private func reload() {
        model.load(id: barnID, in: ModelContext(context.container))
    }

    @ViewBuilder
    private var horsesSectionHeader: some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                Text("Horses").recordSectionHeading()
                addHorseButton
            }
        } else {
            HStack(spacing: SpacingTokens.compact) {
                Text("Horses").recordSectionHeading()
                Spacer(minLength: SpacingTokens.compact)
                addHorseButton
            }
        }
    }

    @ViewBuilder
    private var addHorseButton: some View {
        if subscription.allowsMutations {
            Menu {
                Button("New Horse", systemImage: "plus") { showsHorseEditor = true }
                Button("Move Horse Here", systemImage: "arrow.right") { showsExistingHorsePicker = true }
            } label: { Label("Add Horse", systemImage: "plus") }
            .font(.subheadline.weight(.semibold))
            .frame(minHeight: SpacingTokens.minimumTouchTarget)
        }
    }
}

private struct BarnAddressSuggestion: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AppStorage private var dismissed: Bool
    let addAddress: () -> Void

    init(barn: BarnDetailSnapshot, addAddress: @escaping () -> Void) {
        let key = barn.syncID?.uuidString ?? String(describing: barn.id)
        _dismissed = AppStorage(wrappedValue: false, "serviceLocation.addressSuggestion.dismissed.\(key)")
        self.addAddress = addAddress
    }

    var body: some View {
        if !dismissed {
            Section {
                VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                    HStack(alignment: .top, spacing: SpacingTokens.compact) {
                        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                            Text("Add a street address")
                                .font(Typography.recordTitle)
                            Text("Open directions to this location from a scheduled stop.")
                                .font(Typography.recordMetadata)
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                        Button {
                            withAnimation(reduceMotion ? nil : .smooth(duration: 0.2)) {
                                dismissed = true
                            }
                        } label: {
                            Image(systemName: "xmark")
                                .font(.footnote.weight(.semibold))
                                .foregroundStyle(ColorTokens.textSecondary)
                                .frame(width: SpacingTokens.minimumTouchTarget, height: SpacingTokens.minimumTouchTarget)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Dismiss address suggestion")
                        .accessibilityIdentifier("barn-address-suggestion-dismiss")
                    }
                    Button(action: addAddress) {
                        Text("Add Address").farrierFlowStandardPrimaryActionLabel()
                    }
                    .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
                    .accessibilityIdentifier("barn-address-suggestion-add")
                }
            }
            .listRowBackground(StatusTone.information.background)
        }
    }
}

private struct BarnEditorDestination: View {
    @Environment(\.modelContext) private var context

    let barnID: PersistentIdentifier
    let focusesAddress: Bool

    var body: some View {
        if let record = try? context.existingModel(Barn.self, for: barnID) {
            BarnEditorView(barn: record, focusesAddress: focusesAddress)
        } else {
            ContentUnavailableView(
                "Service Location Unavailable",
                systemImage: "exclamationmark.circle"
            )
        }
    }
}
