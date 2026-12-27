import SwiftData
import SwiftUI
import UIKit

struct VisitEditorView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.appClock) private var appClock
    @Environment(\.appWorkflowActions) private var workflowActions
    @Environment(\.analyticsClient) private var analyticsClient
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.locale) private var locale
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(PhotographLibrary.self) private var photographLibrary
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model: VisitEditorModel
    @State private var showsDismissConfirmation = false
    @State private var showsDiscardVisitConfirmation = false
    @State private var showsApplyWork = false
    @State private var expandedHorseID: PersistentIdentifier?
    @State private var servicedHorseToReveal: PersistentIdentifier?
    @State private var didChooseInitialHorse = false
    @State private var addPhotosHorse: VisitPhotoHorseChoice?
    @State private var deletion = RecordDeletionController()
    @State private var servicePickerTarget: ServicePickerTarget?
    @State private var workItemEditorTarget: WorkItemEditorTarget?
    @State private var undoServicedHorseID: PersistentIdentifier?
    @State private var expandedWorkNotesID: PersistentIdentifier?
    @State private var workNotesKeyboardWasShown = false
    @State private var workNotesEditing = RichTextEditing()
    @State private var richFocusedWorkNotesID: PersistentIdentifier?
    @FocusState private var focusedWorkNotesID: PersistentIdentifier?
    private let hasInvoicedWork: Bool
    private let onScheduledVisitDeleted: (() -> Void)?
    private let onCompleted: ((PersistentIdentifier) -> Void)?

    init(
        visitID: PersistentIdentifier,
        container: ModelContainer,
        mode: VisitEditorMode = .inProgress,
        hasInvoicedWork: Bool = false,
        onScheduledVisitDeleted: (() -> Void)? = nil,
        onCompleted: ((PersistentIdentifier) -> Void)? = nil
    ) {
        _model = State(
            initialValue: VisitEditorModel(visitID: visitID, in: container, mode: mode)
        )
        self.hasInvoicedWork = hasInvoicedWork
        self.onScheduledVisitDeleted = onScheduledVisitDeleted
        self.onCompleted = onCompleted
    }

    var body: some View {
        visitNavigation
        .sheet(item: $workItemEditorTarget) { target in
            WorkItemEditorView(
                model: model,
                visitHorseID: target.visitHorseID,
                workItem: target.workItem
            )
        }
        .interactiveDismissDisabled(model.isDirty)
        .onAppear {
            if model.loadState != .loaded { model.load() }
            chooseInitialHorse()
        }
        .onChange(of: model.loadState) { _, _ in
            chooseInitialHorse()
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
        .onChange(of: scenePhase) { _, newPhase in
            switch newPhase {
            case .background:
                if subscription.allowsMutations, model.mode == .inProgress, model.isDirty {
                    _ = model.saveProgressForBackground()
                }
            case .active:
                model.surfacePendingBackgroundSaveErrorIfNeeded()
            case .inactive:
                break
            @unknown default:
                break
            }
        }
        .alert(
            "Discard Unsaved Changes?",
            isPresented: $showsDismissConfirmation
        ) {
            Button("Discard", role: .destructive) {
                model.discardUnsavedChanges()
                dismiss()
            }
            Button("Cancel", role: .cancel) {}
        }
        .alert("Undo Serviced?", isPresented: Binding(
            get: { undoServicedHorseID != nil },
            set: { if !$0 { undoServicedHorseID = nil } }
        ), presenting: undoServicedHorseID) { horseID in
            Button("Undo Serviced", role: .destructive) {
                guard subscription.allowsMutations else { return }
                let undone = withAnimation(outcomeAnimation) {
                    model.undoServicedOutcome(for: horseID, confirmsRemovingRecordedWork: true)
                }
                if undone { ActionCompletionFeedback.play() }
            }
            Button("Cancel", role: .cancel) {}
        } message: { horseID in
            if let identity = model.recordingIdentities[horseID], !identity.details.isEmpty {
                let context = identity.details.map { $0.text(locale: locale) }.joined(separator: "\n")
                Text("\(identity.name)\n\(context)\n\nThis removes the recorded services for this horse.")
            } else {
                Text("This removes the recorded services for this horse.")
            }
        }
        .alert("Delete Visit?", isPresented: $showsDiscardVisitConfirmation,
               presenting: deletion.impact) { impact in
            Button("Delete", role: .destructive) {
                guard subscription.allowsMutations else { return }
                Task {
                    if await deletion.delete(impact, using: photographLibrary) {
                        ActionCompletionFeedback.play()
                        onScheduledVisitDeleted?()
                        dismiss()
                    } else {
                        model.alert = deletion.alert
                    }
                }
            }
            .accessibilityIdentifier("visit-delete-confirmation")
            Button("Cancel", role: .cancel) {}
        } message: { impact in
            if model.isDirty {
                Text("Your unsaved visit changes will be lost.")
            } else if let warning = impact.warning {
                Text(warning)
            }
        }
        .tint(.primary)
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
    }

    private var visitNavigation: some View {
        NavigationStack {
            visitContent
                .navigationDestination(item: $addPhotosHorse) { horse in
                    PhotographCollectionView(
                        visitHorseID: horse.id, horseName: horse.name, library: photographLibrary,
                        horseContext: horse.photographContext, recordingIdentity: horse.recordingIdentity
                    )
                }
                .toolbar { visitToolbar }
        }
    }

    private var visitContent: some View {
        VStack(spacing: 0) {
            Group {
                switch model.loadState {
                case .loading:
                    ProgressView("Loading Visit…")
                case .failed:
                    ContentUnavailableView {
                        Label("Visit Unavailable", systemImage: "exclamationmark.circle")
                    } description: {
                        Text("The visit couldn’t be loaded.")
                    } actions: {
                        Button("Retry") {
                            model.retry()
                        }
                    }
                case .loaded:
                    ScrollViewReader { scrollView in
                        editorForm
                            .task(id: model.lastServiceRemovalReceipt?.id) {
                                guard model.lastServiceRemovalReceipt != nil else { return }
                                await Task.yield()
                                guard !Task.isCancelled else { return }
                                withAnimation(outcomeAnimation) {
                                    scrollView.scrollTo("visit-service-removal-receipt", anchor: .top)
                                }
                            }
                            .task(id: model.lastBatchWorkReceipt?.id) {
                                guard model.lastBatchWorkReceipt != nil else { return }
                                await Task.yield()
                                guard !Task.isCancelled else { return }
                                withAnimation(outcomeAnimation) {
                                    scrollView.scrollTo("visit-batch-receipt", anchor: .top)
                                }
                            }
                            .task(id: servicedHorseToReveal) {
                                guard let horseID = servicedHorseToReveal else { return }
                                await Task.yield()
                                guard !Task.isCancelled else { return }
                                withAnimation(outcomeAnimation) { scrollView.scrollTo(horseID) }
                                servicedHorseToReveal = nil
                            }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            if subscription.allowsMutations, model.mode == .inProgress,
               model.loadState == .loaded, expandedWorkNotesID == nil, model.canComplete {
                visitFooter
            }
        }
        .farrierFlowScreenBackground()
        .disabled(deletion.isDeleting)
        .navigationTitle("Visit")
        .navigationBarTitleDisplayMode(.inline)
        .keyboardDoneAccessory(isFocused: showsLegacyWorkNotesToolbar,
                               identifier: "visit-dismiss-keyboard", dismiss: dismissWorkNotes)
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if #available(iOS 26, *), richFocusedWorkNotesID != nil, expandedWorkNotesID != nil,
               subscription.allowsMutations {
                RichTextFormattingToolbar(editing: workNotesEditing, identifierPrefix: "visit-work-notes",
                                          doneIdentifier: "visit-dismiss-keyboard", dismiss: dismissWorkNotes)
                    .transition(reduceMotion ? .identity : .opacity)
            }
        }
        .keepFocusedInputVisible(richFocusedWorkNotesID ?? focusedWorkNotesID)
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidShowNotification)) { _ in
            workNotesKeyboardWasShown = richFocusedWorkNotesID != nil || focusedWorkNotesID != nil
        }
        .onReceive(NotificationCenter.default.publisher(for: UIResponder.keyboardDidHideNotification)) { _ in
            if workNotesKeyboardWasShown { dismissWorkNotes() }
        }
    }

    @ToolbarContentBuilder
    private var visitToolbar: some ToolbarContent {
        let showsSave = model.isDirty
        ToolbarItem(placement: .cancellationAction) {
            Button(model.mode == .inProgress ? "Close" : "Cancel") {
                requestDismissal()
            }
            .tint(ColorTokens.textSecondary)
            .accessibilityIdentifier("visit-close")
        }
        if subscription.allowsMutations, model.loadState == .loaded {
            if model.mode == .inProgress {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    visitActionsMenu
                    if showsSave {
                        visitSaveAction
                    }
                }
            } else if showsSave {
                ToolbarItem(placement: .confirmationAction) {
                    visitSaveAction
                }
            }
        }
    }

    @ViewBuilder
    private var editorForm: some View {
        if let draft = model.draft {
            let sharedClient = model.mode == .inProgress ? model.sharedClientName : nil
            let identities = model.recordingIdentities
            Form {
                serviceRemovalReceiptSection
                if model.mode == .inProgress {
                    batchWorkReceiptSection
                    visitSummary(draft, sharedClientName: sharedClient)
                } else {
                    correctionOverview(sharedClientName: sharedClient)
                }
                ForEach(draft.horses) { horse in
                    if let identity = identities[horse.id] {
                        horseSection(
                            horse, identity: identity, showsClient: sharedClient == nil,
                            showsEmptyPhotos: draft.horses.count == 1
                        )
                    }
                }
                if draft.horses.count > 1, subscription.allowsMutations {
                    Section {
                        VisitAddPhotosRow(horses: draft.horses.map { horse in
                            VisitPhotoHorseChoice(id: horse.id, name: horse.horseName,
                                                  clientName: model.horseContext[horse.id]?.clientName,
                                                  recordedServices: horse.workItems.map(\.serviceNameSnapshot),
                                                  plannedService: model.mode == .inProgress
                                                    ? horse.plannedService?.name : model.horseContext[horse.id]?.scheduledServiceName,
                                                  safetyNotes: model.horseContext[horse.id]?.safetyNotes,
                                                  workNotes: horse.workNotes,
                                                  photographContext: PhotographHorseContext(recordingIdentity: identities[horse.id]),
                                                  isIdentityAmbiguous: identities[horse.id]?.isAmbiguous != false,
                                                  recordingIdentity: identities[horse.id])
                        }) { horse in
                            guard model.authorizeHorseEdit(horse.id) else { return }
                            dismissWorkNotes()
                            addPhotosHorse = horse
                        }
                    }
                    .listRowBackground(Color.clear)
                    .visitCardRowInsets()
                }
            }
            .listSectionSpacing(.custom(SpacingTokens.standard))
            .environment(\.defaultMinListRowHeight, SpacingTokens.minimumTouchTarget)
            .farrierFlowScrollBackground()
            .scrollDismissesKeyboard(.interactively)
            .sheet(item: $servicePickerTarget) { target in
                NavigationStack {
                    AddServicePickerView(
                        model: model,
                        visitHorseID: target.id,
                        onServiceAdded: {
                            if target.marksServiced { didMarkServiced(target.id) }
                            else { ActionCompletionFeedback.play() }
                        }
                    )
                }
            }
            .sheet(isPresented: $showsApplyWork) {
                NavigationStack {
                    ApplyVisitWorkView(model: model)
                }
            }
        } else {
            ContentUnavailableView("Visit Unavailable", systemImage: "exclamationmark.circle")
        }
    }

    @ViewBuilder
    private var serviceRemovalReceiptSection: some View {
        if let receipt = model.lastServiceRemovalReceipt {
            Section {
                let recipient = receipt.recipient.displayName(locale: locale)
                StatusNotice(
                    title: Text("Service Removed"),
                    message: Text("\(receipt.serviceName) · \(recipient)"),
                    tone: .success
                )
                .accessibilityIdentifier("visit-service-removal-message")
                if model.canUndoLastServiceRemoval {
                    Button("Restore Service") {
                        if model.undoServiceRemoval(id: receipt.id) { ActionCompletionFeedback.play() }
                    }
                    .farrierFlowBorderedAction()
                    .farrierFlowCardActionShape()
                    .accessibilityIdentifier("visit-service-removal-undo")
                }
                Button("Dismiss") { model.dismissServiceRemovalReceipt(id: receipt.id) }
                    .frame(minHeight: SpacingTokens.minimumTouchTarget)
                    .accessibilityIdentifier("visit-service-removal-dismiss")
            }
            .listRowBackground(ColorTokens.recordSurface)
            .listRowSeparator(.hidden)
            .id("visit-service-removal-receipt")
        }
    }

    private func chooseInitialHorse() {
        guard !didChooseInitialHorse, let horses = model.draft?.horses else { return }
        let identities = model.recordingIdentities
        let unresolved = horses.first { !$0.hasRecordedOutcome && identities[$0.id]?.isAmbiguous == false }
            ?? horses.first { !$0.hasRecordedOutcome }
        if let unresolved {
            expandedHorseID = unresolved.id
        } else if model.mode == .correction || horses.count == 1 {
            expandedHorseID = horses.first?.id
        }
        didChooseInitialHorse = true
    }

    @ViewBuilder
    private func correctionOverview(sharedClientName: String?) -> some View {
        let blocker = model.correctionBlocker
        if sharedClientName != nil || hasInvoicedWork || model.isDirty || blocker != nil {
            Section {
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    if let sharedClientName {
                        Text("Client · \(sharedClientName)")
                            .font(Typography.recordMetadata)
                            .accessibilityIdentifier("visit-shared-client")
                    }
                    if hasInvoicedWork {
                        Text("Corrections do not change saved invoices.")
                            .font(.footnote)
                            .accessibilityIdentifier("visit-correction-invoice-warning")
                    }
                    if let blocker {
                        Text(completionGuidance(for: blocker))
                            .font(.footnote)
                            .accessibilityIdentifier("visit-correction-requirement")
                    }
                    if model.isDirty { unsavedChangesLabel }
                }
                .foregroundStyle(ColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            }
            .listRowBackground(Color.clear)
            .listRowSeparator(.hidden)
        }
    }

    private func visitSummary(_ draft: VisitDraft, sharedClientName: String?) -> some View {
        Section {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                if let location = model.serviceLocationName {
                    Text(verbatim: location)
                        .font(.title2.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("visit-service-location")
                }
                if let client = sharedClientName {
                    Text("Client · \(client)")
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("visit-shared-client")
                }
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    workOverview(draft)
                }
                if model.pendingOutcomeCount > 0 {
                    Text(model.pendingOutcomeCount == 1 ? "1 horse remaining" : "\(model.pendingOutcomeCount) horses remaining")
                        .rollingStateText(value: model.pendingOutcomeCount)
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("visit-pending-outcomes")
                }
                if let blocker = model.completionBlocker, blocker != .pendingOutcomePreventsCompletion {
                    Text(completionGuidance(for: blocker))
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("visit-completion-requirement")
                }
                if model.isDirty, draft.recordedTotal == .none { unsavedChangesLabel }
                if subscription.allowsMutations, model.canApplyWorkToHorses,
                   model.lastBatchWorkReceipt == nil {
                    Button("Apply Work to Horses") {
                        dismissWorkNotes()
                        showsApplyWork = true
                    }
                    .farrierFlowBorderedAction()
                    .farrierFlowCardActionShape()
                    .accessibilityIdentifier("visit-overview-apply-work")
                }
            }
        }
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    @ViewBuilder
    private var batchWorkReceiptSection: some View {
        if let receipt = model.lastBatchWorkReceipt {
            Section {
                StatusNotice(
                    title: Text("Work Applied"),
                    message: Text(receipt.horseCount == 1
                                  ? "Marked 1 horse Serviced."
                                  : "Marked \(receipt.horseCount) horses Serviced."),
                    tone: .success
                )
                .accessibilityIdentifier("visit-batch-receipt-message")
                if let recipient = receipt.recipients.first, receipt.recipients.count == 1 {
                    Text(verbatim: recipient.displayName(locale: locale))
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("visit-batch-receipt-recipient")
                } else if !receipt.recipients.isEmpty {
                    DisclosureGroup("Horses Marked Serviced") {
                        ForEach(receipt.recipients) { recipient in
                            Text(verbatim: recipient.displayName(locale: locale))
                                .font(Typography.recordMetadata)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .accessibilityIdentifier("visit-batch-receipt-recipients")
                }
                if model.canUndoLastBatchWork {
                    Button("Undo Batch Work") {
                        let undone = withAnimation(outcomeAnimation) { model.undoBatchWork(id: receipt.id) }
                        if undone { ActionCompletionFeedback.play() }
                    }
                    .farrierFlowBorderedAction()
                    .farrierFlowCardActionShape()
                    .accessibilityIdentifier("visit-batch-receipt-undo")
                }
                Button("Dismiss") { model.dismissBatchWorkReceipt(id: receipt.id) }
                    .frame(minHeight: SpacingTokens.minimumTouchTarget)
                    .accessibilityIdentifier("visit-batch-receipt-dismiss")
            }
            .listRowBackground(ColorTokens.recordSurface)
            .listRowSeparator(.hidden)
            .id("visit-batch-receipt")
        }
    }

    @ViewBuilder
    private func workOverview(_ draft: VisitDraft) -> some View {
        Text("\(model.recordedServiceCount) services recorded")
            .font(Typography.recordMetadata)
            .foregroundStyle(ColorTokens.textSecondary)
            .rollingStateText(value: model.recordedServiceCount)
            .accessibilityIdentifier("visit-progress-summary")
        VisitRecordedTotalView(total: draft.recordedTotal, isDraft: model.isDirty)
    }

    private var unsavedChangesLabel: some View {
        Text("Unsaved Changes")
            .font(.footnote)
            .foregroundStyle(ColorTokens.textSecondary)
            .accessibilityIdentifier("visit-unsaved-state")
    }

    private func horseSection(
        _ horse: VisitHorseDraft, identity: VisitHorseRecordingIdentity, showsClient: Bool, showsEmptyPhotos: Bool
    ) -> some View {
        let isExpanded = expandedHorseID == horse.id
        return Section {
            VisitHorseExecutionHeader(
                horse: horse, information: model.mode == .inProgress ? model.horseContext[horse.id] : nil,
                recordingIdentity: identity,
                showsClient: showsClient,
                isExpanded: Binding(
                    get: { expandedHorseID == horse.id },
                    set: { expanded in
                        dismissWorkNotes()
                        expandedHorseID = expanded ? horse.id : nil
                    }
                )
            )
            .id(horse.id)
            .visitCardRowInsets()
            .listRowSeparator(isExpanded && model.mode == .correction ? .visible : .hidden, edges: .bottom)
            if isExpanded {
                if identity.isAmbiguous {
                    StatusNotice(
                        title: Text("Matching Horse Records"),
                        message: model.isDirty
                            ? Text("Save progress with the checkmark. Then rename these horses in Clients and reopen the visit.")
                            : Text("Give these horses distinct names in Clients, then reopen this visit."),
                        tone: .warning
                    )
                    .visitCardRowInsets()
                    .listRowSeparator(.hidden)
                    .accessibilityIdentifier("visit-horse-identity-blocked-\(horse.horseName)")
                }
                horseControls(horse, identity: identity, showsEmptyPhotos: showsEmptyPhotos)
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
        .listRowSeparatorTint(ColorTokens.border)
    }

    @ViewBuilder
    private func horseControls(
        _ horse: VisitHorseDraft, identity: VisitHorseRecordingIdentity, showsEmptyPhotos: Bool
    ) -> some View {
        let workIsLocked = identity.isAmbiguous
        let plan = pendingPlan(for: horse)
        let recordablePlan = plan.flatMap { service in
            !workIsLocked && !horse.plannedServiceIsArchived && model.isRecordablePlan(service) ? service : nil
        }
        let choosesServiceFirst = model.mode == .inProgress && horse.outcome == .pending
            && horse.workItems.isEmpty && recordablePlan == nil
        let prioritizesOutcome = dynamicTypeSize.isAccessibilitySize && model.mode == .inProgress
            && horse.outcome == .pending && !workIsLocked
        if horse.outcome != .notServiced || !horse.workItems.isEmpty {
            visitWorkItems(for: horse, plan: plan, canEditWork: !workIsLocked && subscription.allowsMutations)
                .visitCardRowInsets()
                .listRowSeparator(.hidden)
        }
        if prioritizesOutcome {
            horseOutcomeActions(horse, identityDetails: identity.details,
                                recordablePlan: recordablePlan, choosesServiceFirst: choosesServiceFirst)
        }
        if !workIsLocked, subscription.allowsMutations, horse.outcome != .notServiced, !choosesServiceFirst {
            addServiceAction(for: horse)
                .visitCardRowInsets()
                .listRowSeparator(.hidden)
        }
        VisitPhotographsRow(
            visitHorseID: horse.id,
            horseName: horse.horseName,
            library: photographLibrary,
            identifier: "visit-photographs-\(horse.horseName)",
            showsEmpty: showsEmptyPhotos && !workIsLocked,
            allowsPhotoEditing: !workIsLocked,
            horseContext: PhotographHorseContext(recordingIdentity: identity), recordingIdentity: identity
        ) {
            dismissWorkNotes()
            addPhotosHorse = VisitPhotoHorseChoice(
                id: horse.id, name: horse.horseName, clientName: model.horseContext[horse.id]?.clientName,
                recordingIdentity: identity
            )
        }
        .listRowSeparator(.hidden)
        if workIsLocked {
            if let notes = TextNormalization.optional(horse.workNotes) {
                RecordNoteView(
                    title: horse.outcome == .notServiced ? "Reason" : "Work Notes",
                    note: notes, formatting: horse.workNoteFormatting
                )
                .visitCardRowInsets()
                .listRowSeparator(.hidden)
            }
        } else {
            editableWorkNotes(for: horse)
            if !prioritizesOutcome {
                horseOutcomeActions(horse, identityDetails: identity.details,
                                    recordablePlan: recordablePlan, choosesServiceFirst: choosesServiceFirst)
            }
        }
    }

    private func editableWorkNotes(for horse: VisitHorseDraft) -> some View {
        VisitHorseNotesRow(
            isExpanded: Binding(
                get: { expandedWorkNotesID == horse.id },
                set: { expanded in
                    if expanded {
                        if !subscription.allowsMutations || model.authorizeHorseEdit(horse.id) {
                            expandedWorkNotesID = horse.id
                        }
                    } else {
                        dismissWorkNotes()
                    }
                }
            ),
            note: Binding(
                get: { model.draft?.horses.first(where: { $0.id == horse.id })?.workNotes ?? "" },
                set: {
                    guard subscription.allowsMutations else { return }
                    model.setWorkNotes($0, for: horse.id)
                }
            ),
            richFocusedHorseID: $richFocusedWorkNotesID,
            focusedHorseID: $focusedWorkNotesID,
            horseID: horse.id, horseName: horse.horseName,
            formatting: horse.workNoteFormatting, editing: workNotesEditing,
            updateFormattedNote: { text, formatting in
                guard subscription.allowsMutations else { return }
                model.setWorkNotes(text, formatting: formatting, for: horse.id)
            },
            isNotServiced: horse.outcome == .notServiced
        )
        .visitCardRowInsets()
        .listRowSeparator(.hidden, edges: model.mode == .inProgress ? .all : .top)
    }

    private func horseOutcomeActions(
        _ horse: VisitHorseDraft, identityDetails: [VisitHorseRecordingIdentity.Detail],
        recordablePlan: ServiceChoice?, choosesServiceFirst: Bool
    ) -> some View {
        VisitHorseOutcomeRow(
            horse: horse, identityDetails: identityDetails, plannedService: recordablePlan,
            onMarkServiced: { markServiced(horse, recording: recordablePlan) },
            onChooseService: choosesServiceFirst ? { chooseService(for: horse) } : nil,
            onOutcomeSelected: { outcome in
                guard subscription.allowsMutations else { return }
                dismissWorkNotes()
                let updated = withAnimation(outcomeAnimation) {
                    model.requestOutcomeChange(for: horse.id, to: outcome)
                }
                if updated { ActionCompletionFeedback.play() }
            },
            onUndoServiced: model.mode == .inProgress ? { requestUndoServiced(horse) } : nil
        )
        .visitCardRowInsets(extraBottom: SpacingTokens.compact)
        .listRowSeparator(.hidden, edges: model.mode == .inProgress ? .all : .bottom)
        .disabled(!subscription.allowsMutations)
    }

    private var visitFooter: some View {
        VStack { completeVisitButton }
            .padding(.horizontal, SpacingTokens.standard)
            .padding(.vertical, SpacingTokens.compact)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("visit-footer")
    }

    private var completeVisitButton: some View {
        Button {
            guard subscription.allowsMutations else { return }
            dismissWorkNotes()
            if model.completeVisit(at: appClock.now(), analyticsClient: analyticsClient) {
                ActionCompletionFeedback.play()
                workflowActions?.queueVisitFollowUp(visitID: model.visitID, in: context.container)
                onCompleted?(model.visitID)
                dismiss()
            }
        } label: {
            Group {
                if dynamicTypeSize.isAccessibilitySize { Text("Complete") }
                else { Text("Complete Visit") }
            }
            .visitActionLabel()
            .accessibilityLabel("Complete Visit")
        }
        .farrierFlowStandardPrimaryAction()
        .accessibilityIdentifier("visit-complete")
    }

    private var outcomeAnimation: Animation? {
        reduceMotion ? nil : .smooth(duration: 0.25)
    }

    private var visitActionsMenu: some View {
        Menu {
            if let address = model.serviceLocationAddress,
               let url = ServiceLocationDirections.url(for: address) {
                Link("Directions", destination: url)
            }
            if model.canApplyWorkToHorses {
                Button("Apply Work to Horses", systemImage: "rectangle.on.rectangle") {
                    dismissWorkNotes()
                    showsApplyWork = true
                }
                .accessibilityIdentifier("visit-apply-work-action")
            }
            if model.hasScheduledAppointment {
                Divider()
                Button("Delete Visit", systemImage: "trash", role: .destructive) {
                    requestDeletion()
                }
            }
        } label: {
            Label("Actions", systemImage: "ellipsis")
                .labelStyle(.iconOnly)
        }
        .farrierFlowToolbarAction()
        .accessibilityIdentifier("visit-actions-menu")
    }

    private var visitSaveAction: some View {
        let isCorrection = model.mode == .correction
        return Button {
            guard subscription.allowsMutations else { return }
            dismissWorkNotes()
            if isCorrection {
                if model.saveCorrection() {
                    ActionCompletionFeedback.play()
                    dismiss()
                }
            } else {
                let saved = withAnimation(outcomeAnimation) { model.saveProgress() }
                if saved { ActionCompletionFeedback.play() }
            }
        } label: {
            Label(isCorrection ? "Save Changes" : "Save Progress", systemImage: "checkmark")
                .labelStyle(.iconOnly)
        }
        .farrierFlowToolbarAction()
        .disabled(isCorrection ? !model.canSaveCorrection : !model.canSaveProgress)
        .accessibilityIdentifier(isCorrection ? "visit-save-correction" : "visit-save-progress")
    }

    private func requestUndoServiced(_ horse: VisitHorseDraft) {
        guard subscription.allowsMutations, model.authorizeHorseEdit(horse.id) else { return }
        dismissWorkNotes()
        if model.undoingServicedRequiresConfirmation(for: horse) {
            undoServicedHorseID = horse.id
        } else {
            let undone = withAnimation(outcomeAnimation) {
                model.undoServicedOutcome(for: horse.id)
            }
            if undone { ActionCompletionFeedback.play() }
        }
    }

    private func requestDeletion() {
        deletion.prepare(.scheduledVisit(model.visitID), in: context.container)
        if deletion.impact != nil { showsDiscardVisitConfirmation = true }
        else { model.alert = deletion.alert }
    }

    private var showsLegacyWorkNotesToolbar: Bool {
        if #available(iOS 26, *) { return false }
        return expandedWorkNotesID != nil && subscription.allowsMutations
    }

    private func dismissWorkNotes() {
        workNotesKeyboardWasShown = false
        richFocusedWorkNotesID = nil
        focusedWorkNotesID = nil
        expandedWorkNotesID = nil
    }

    private func requestDismissal() {
        if model.isDirty {
            showsDismissConfirmation = true
        } else {
            dismiss()
        }
    }

    private func pendingPlan(for horse: VisitHorseDraft) -> ServiceChoice? {
        guard model.mode == .inProgress, horse.outcome != .notServiced, let plan = horse.plannedService,
              !horse.workItems.contains(where: { $0.serviceID == plan.id }) else { return nil }
        return plan
    }

    private func markServiced(_ horse: VisitHorseDraft, recording plan: ServiceChoice?) {
        guard subscription.allowsMutations else { return }
        dismissWorkNotes()
        if let plan, model.eligibleServices(for: horse.id).contains(plan) {
            let recorded = withAnimation(outcomeAnimation) {
                guard model.confirmPlannedService(for: horse.id) else { return false }
                didMarkServiced(horse.id)
                return true
            }
            if recorded || model.alert != nil { return }
        }
        guard model.authorizeHorseEdit(horse.id) else { return }
        servicePickerTarget = ServicePickerTarget(id: horse.id, marksServiced: true)
    }

    private func didMarkServiced(_ horseID: PersistentIdentifier) {
        guard model.mode == .inProgress,
              let updated = model.draft?.horses.first(where: { $0.id == horseID }),
              updated.outcome == .serviced, updated.hasRecordedOutcome else { return }
        withAnimation(outcomeAnimation) {
            if expandedHorseID == horseID {
                expandedHorseID = nil
                servicedHorseToReveal = horseID
            }
        }
        ActionCompletionFeedback.play()
    }

    private func chooseService(for horse: VisitHorseDraft) {
        guard subscription.allowsMutations, model.authorizeHorseEdit(horse.id) else { return }
        dismissWorkNotes()
        servicePickerTarget = ServicePickerTarget(id: horse.id, marksServiced: false)
    }

    private func addServiceAction(for horse: VisitHorseDraft) -> some View {
        Button { chooseService(for: horse) } label: {
            Label("Add Service", systemImage: "plus")
                .visitActionLabel()
        }
        .farrierFlowBorderedAction()
        .farrierFlowCardActionShape()
        .accessibilityLabel("Add Service for \(horse.horseName)")
        .accessibilityIdentifier("visit-add-service-\(horse.horseName)")
    }

    private func plannedWork(_ plan: ServiceChoice, for horse: VisitHorseDraft) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            let amount = MoneyFormatter.currency(
                minorUnits: plan.defaultAmountMinorUnits, currencyCode: plan.currencyCode, locale: locale
            ) ?? String(localized: "Unavailable", locale: locale)
            RecordDetailField("Planned Service") {
                serviceAndPrice(name: plan.name, amount: amount)
            }
            if horse.plannedServiceIsArchived {
                Text("Planned service is archived. Choose an active service.")
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
    }

    @ViewBuilder
    private func visitWorkItems(for horse: VisitHorseDraft, plan: ServiceChoice?, canEditWork: Bool) -> some View {
        if let plan { plannedWork(plan, for: horse) }

        if horse.workItems.isEmpty {
            if !canEditWork, plan == nil {
                Text("No Recorded Services")
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityIdentifier("visit-work-items-empty-\(horse.horseName)")
            }
        } else {
            ForEach(horse.workItems) { workItem in
                if canEditWork {
                    Button {
                        guard model.authorizeHorseEdit(horse.id) else { return }
                        dismissWorkNotes()
                        workItemEditorTarget = WorkItemEditorTarget(
                            visitHorseID: horse.id,
                            workItem: workItem
                        )
                    } label: {
                        workItemLabel(for: workItem, horse: horse, isEditable: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(
                        workItemAccessibilityLabel(for: workItem)
                    )
                    .accessibilityHint("Edit Visit Service")
                    .accessibilityIdentifier(
                        "visit-work-item-\(horse.horseName)-\(workItem.serviceNameSnapshot)"
                    )
                } else {
                    workItemLabel(for: workItem, horse: horse, isEditable: false)
                }
            }
        }

        if model.mode == .correction, horse.workItems.count > 1 {
            if let currencyCode = horse.workItems.first?.currencyCode,
               let subtotal = try? WorkItemRules.subtotal(for: horse.workItems),
               let formattedSubtotal = MoneyFormatter.currency(
                   minorUnits: subtotal,
                   currencyCode: currencyCode,
                   locale: locale
               ) {
                LabeledContent("Subtotal") {
                    Text(formattedSubtotal).rollingStateText(value: formattedSubtotal)
                }
                .font(Typography.recordMetadata)
                .monospacedDigit()
                .accessibilityLabel("Subtotal, \(formattedSubtotal)")
                    .accessibilityIdentifier("visit-work-item-subtotal-\(horse.horseName)")
            } else {
                Text("Subtotal Unavailable")
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityIdentifier("visit-work-item-subtotal-\(horse.horseName)")
            }
        }
    }

    private func workItemLabel(for workItem: WorkItemDraft, horse: VisitHorseDraft, isEditable: Bool) -> some View {
        HStack(spacing: SpacingTokens.related) {
            serviceAndPrice(name: workItem.serviceNameSnapshot, amount: formattedAmount(for: workItem),
                            isArchived: workItem.serviceIsArchived,
                            amountIdentifier: "visit-work-item-amount-\(horse.horseName)-\(workItem.serviceNameSnapshot)")
            if isEditable {
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(minHeight: isEditable ? SpacingTokens.minimumTouchTarget : nil)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(
            workItemAccessibilityLabel(for: workItem)
        )
    }

    private func serviceAndPrice(name: String, amount: String, isArchived: Bool = false,
                                 amountIdentifier: String = "") -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.tight))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.related))
        return VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            layout {
                Text(verbatim: name)
                    .fixedSize(horizontal: false, vertical: true)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: 0) }
                Text(verbatim: amount)
                    .rollingStateText(value: amount)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
                    .accessibilityIdentifier(amountIdentifier)
            }
            if isArchived {
                Text("Archived")
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .font(Typography.recordMetadata)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func workItemAccessibilityLabel(for workItem: WorkItemDraft) -> String {
        "\(workItem.serviceNameSnapshot), \(formattedAmount(for: workItem))"
    }

    private func formattedAmount(for workItem: WorkItemDraft) -> String {
        MoneyFormatter.currency(
            minorUnits: workItem.amountMinorUnits,
            currencyCode: workItem.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }

    private func completionGuidance(
        for blocker: VisitDraftViolation
    ) -> LocalizedStringKey {
        switch blocker {
        case .pendingOutcomePreventsCompletion:
            "Record work or mark each horse as not serviced."
        case .servicedHorseRequiresWorkItem:
            "Add a recorded Service for every serviced horse."
        case .notServicedHorseHasWorkItems:
            "Review recorded services for horses marked Not Serviced."
        case .unknownOutcome,
             .duplicateHorse,
             .invalidWorkItem:
            "Review the Visit details before completing it."
        }
    }
}

private struct ServicePickerTarget: Identifiable {
    let id: PersistentIdentifier
    let marksServiced: Bool
}

private struct WorkItemEditorTarget: Identifiable {
    let visitHorseID: PersistentIdentifier
    let workItem: WorkItemDraft

    var id: UUID {
        workItem.id
    }
}

private struct VisitEditorPreview: View {
    private let fixture: PreviewFixtures.VisitPreviewFixture?

    init(state: PreviewFixtures.VisitPreviewState) {
        fixture = try? PreviewFixtures.visitPreview(state: state)
    }

    var body: some View {
        if let fixture {
            VisitEditorView(visitID: fixture.visitID, container: fixture.container)
                .modelContainer(fixture.container)
        } else {
            ModelContainerFailureView()
        }
    }
}

#Preview("Visit — Pending") {
    VisitEditorPreview(state: .pending)
}

#Preview("Visit — Partially Saved, Accessibility") {
    VisitEditorPreview(state: .partiallySaved)
        .dynamicTypeSize(.accessibility3)
        .preferredColorScheme(.dark)
}
