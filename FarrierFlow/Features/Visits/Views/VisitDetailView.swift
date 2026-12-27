import SwiftData
import SwiftUI

struct VisitDetailView: View {
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appWorkflowActions) private var workflowActions
    @Environment(\.selectedAppTab) private var selectedAppTab
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.locale) private var locale
    @Environment(PhotographLibrary.self) private var photographLibrary
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @State private var model: VisitDetailModel
    @State private var nextAppointmentModel: NextAppointmentAssistantModel
    @State private var addPhotosHorse: VisitPhotoHorseChoice?
    @State private var showsEditor = false
    @State private var didCompleteVisit = false
    @State private var showsDeleteConfirmation = false
    @State private var isDeleting = false
    @State private var didDelete = false
    @State private var showsVisitSummary = false
    @State private var showsInvoiceClientPicker = false
    @State private var showsMatchingInvoiceClients = false
    @State private var invoiceClient: InvoiceRecipient?
    @State private var issuedInvoiceID: PersistentIdentifier?
    @State private var presentedInvoiceID: PersistentIdentifier?
    private let showsDismissAction: Bool
    private let allowsDeletingRecordedWork: Bool

    init(
        visitID: PersistentIdentifier,
        container: ModelContainer,
        showsDismissAction: Bool = false,
        allowsDeletingRecordedWork: Bool = false
    ) {
        self.showsDismissAction = showsDismissAction
        self.allowsDeletingRecordedWork = allowsDeletingRecordedWork
        _model = State(
            initialValue: VisitDetailModel(visitID: visitID, in: container)
        )
        _nextAppointmentModel = State(
            initialValue: NextAppointmentAssistantModel(visitID: visitID)
        )
    }

    var body: some View {
        if showsDismissAction {
            NavigationStack {
                detailContent
            }
        } else {
            detailContent
        }
    }

    @ViewBuilder
    private var detailContent: some View {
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
                        loadVisitDetail()
                    }
                }
            case .loaded:
                detailList
            }
        }
        .navigationTitle("Visit")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsVisitSummary) {
            ClientVisitSummaryView(visitID: model.visitID)
        }
        .navigationDestination(item: $addPhotosHorse) { horse in
            PhotographCollectionView(
                visitHorseID: horse.id, horseName: horse.name, library: photographLibrary,
                horseContext: horse.photographContext, recordingIdentity: horse.recordingIdentity
            )
        }
        .navigationDestination(item: $presentedInvoiceID) { invoiceID in
            InvoiceDetailView(invoiceID: invoiceID)
        }
        .toolbar {
            if subscription.allowsMutations, model.loadState == .loaded {
                ToolbarItemGroup(placement: .topBarTrailing) {
                    if model.editorMode == .correction {
                        Button("Edit", systemImage: "pencil") { showsEditor = true }
                            .labelStyle(.iconOnly)
                            .farrierFlowToolbarAction()
                            .accessibilityIdentifier("visit-edit-action")
                    }
                    if allowsDeletingRecordedWork || model.hasScheduledAppointment {
                        deleteButton
                    }
                    if model.editorMode != .correction {
                        Button("Resume Visit") { showsEditor = true }
                            .farrierFlowToolbarAction()
                            .accessibilityIdentifier("visit-resume-action")
                    }
                }
            }
            if showsDismissAction {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .accessibilityIdentifier("visit-detail-done")
                }
            }
        }
        .recordDeletionConfirmation(
            allowsDeletingRecordedWork ? .visit(model.visitID) : .scheduledVisit(model.visitID),
            isPresented: $showsDeleteConfirmation,
            title: allowsDeletingRecordedWork ? "Delete Recorded Work?" : "Delete Visit?",
            accessibilityPrefix: "visit-delete", alert: $model.alert,
            isDeleting: $isDeleting
        ) {
            didDelete = true
            model.alert = nil
            dismiss()
        }
        .onAppear {
            loadVisitDetail()
        }
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in loadVisitDetail() }
        .sheet(isPresented: $showsEditor, onDismiss: {
            loadVisitDetail()
            if didCompleteVisit {
                didCompleteVisit = false
                if showsDismissAction { dismiss() }
                if workflowActions?.selectedTab != .today { workflowActions?.openCompletedSchedule() }
            }
        }) {
            VisitEditorView(
                visitID: model.visitID,
                container: modelContainer,
                mode: model.editorMode,
                hasInvoicedWork: model.isCorrectionLocked,
                onCompleted: { _ in didCompleteVisit = true }
            )
        }
        .sheet(item: $invoiceClient, onDismiss: finishInvoicePresentation) { client in
            NavigationStack {
                InvoiceCreationView(clientID: client.id, initiallySelectedVisitID: model.visitID,
                    usesVisitRecipientContext: true, showsCancelAction: true) { invoiceID in
                    issuedInvoiceID = invoiceID
                    invoiceClient = nil
                }
            }
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
        .alert("Matching Client Names", isPresented: $showsMatchingInvoiceClients) {
            if let selectedAppTab {
                Button("Open Clients") {
                    if showsDismissAction { dismiss() }
                    selectedAppTab.wrappedValue = .clients
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Add a distinct phone number or email to tell these clients apart before invoicing.")
        }
    }

    private var deleteButton: some View {
        FarrierFlowToolbarDeleteButton(title: allowsDeletingRecordedWork ? "Delete Recorded Work" : "Delete Visit") {
            showsDeleteConfirmation = true
        }
        .accessibilityIdentifier("visit-delete-action")
    }

    @Environment(\.modelContext) private var context

    private var modelContainer: ModelContainer {
        context.container
    }

    @ViewBuilder
    private var detailList: some View {
        if let detail = model.detail {
            let identities = VisitHorseRecordingIdentity.choices(for: detail.horses.map { horse in
                .init(id: horse.id, horseID: horse.horseID, name: horse.horseName,
                      clientID: nil, clientName: horse.clientName, plannedService: horse.scheduledServiceName,
                      safetyNotes: horse.safetyNotes)
            })
            List {
                visitOverview(detail)
                if detail.horses.count > 1, subscription.allowsMutations {
                    Section {
                        VisitAddPhotosRow(horses: detail.horses.map { horse in
                            VisitPhotoHorseChoice(id: horse.id, name: horse.horseName, clientName: horse.clientName,
                                                  recordedServices: horse.workItems.map(\.serviceNameSnapshot),
                                                  plannedService: horse.scheduledServiceName,
                                                  safetyNotes: horse.safetyNotes, workNotes: horse.workNotes,
                                                  photographContext: PhotographHorseContext(recordingIdentity: identities[horse.id]),
                                                  isIdentityAmbiguous: identities[horse.id]?.isAmbiguous != false,
                                                  recordingIdentity: identities[horse.id])
                        }) { horse in
                            addPhotosHorse = horse
                        }
                    }
                    .listRowBackground(Color.clear)
                    .visitCardRowInsets()
                }
                ForEach(detail.horses) { horse in
                    Section {
                        VisitHorseResultRow(horse: horse)
                            .accessibilityIdentifier("visit-result-\(horse.horseName)")
                        recordedServices(for: horse)
                        VisitPhotographsRow(
                            visitHorseID: horse.id,
                            horseName: horse.horseName,
                            library: photographLibrary,
                            identifier: "visit-result-photographs-\(horse.horseName)",
                            hidesEmptyWhenReadOnly: true,
                            showsEmpty: detail.horses.count == 1,
                            allowsPhotoEditing: identities[horse.id]?.isAmbiguous == false,
                            horseContext: PhotographHorseContext(recordingIdentity: identities[horse.id]),
                            recordingIdentity: identities[horse.id]
                        ) {
                            addPhotosHorse = VisitPhotoHorseChoice(
                                id: horse.id, name: horse.horseName, clientName: horse.clientName,
                                recordingIdentity: identities[horse.id]
                            )
                        }
                        if let notes = horse.workNotes {
                            RecordNoteView(
                                title: horse.outcome == .notServiced ? "Reason" : "Work Notes",
                                note: notes,
                                formatting: horse.workNoteFormatting
                            )
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("visit-result-notes-\(horse.horseName)")
                        }
                    }
                    .listRowBackground(ColorTokens.recordSurface)
                    .listRowSeparator(.hidden)
                }
                if detail.completedAt != nil, detail.horses.contains(where: { !$0.workItems.isEmpty }) {
                    Section {
                        RecordDetailField("Total recorded work") {
                            Text(totalText(for: detail.total))
                                .rollingStateText(value: totalText(for: detail.total))
                                .monospacedDigit()
                        }
                        .accessibilityIdentifier("visit-detail-total")
                    }
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
                    .visitCardRowInsets()
                }
                invoiceSection(detail)
                if detail.completedAt != nil {
                    let invoiceClients = subscription.allowsMutations ? detail.invoiceClients : []
                    bookedNextAppointmentSection
                    visitActions(invoiceClients)
                }
            }
            .listSectionSpacing(.custom(SpacingTokens.standard))
            .environment(\.defaultMinListRowHeight, SpacingTokens.minimumTouchTarget)
            .farrierFlowScrollBackground()
        } else {
            ContentUnavailableView("Visit Unavailable", systemImage: "exclamationmark.circle")
        }
    }

    @ViewBuilder
    private func invoiceSection(_ detail: VisitDetail) -> some View {
        if !detail.invoices.isEmpty {
            RecordSection(Text("Invoices")) {
                ForEach(detail.invoices) { invoice in
                    RecordNavigationLink {
                        InvoiceDetailView(invoiceID: invoice.id)
                    } label: {
                        InvoiceRow(summary: invoice)
                    }
                    .accessibilityIdentifier("visit-invoice-\(invoice.number)")
                }
            }
            .listRowBackground(ColorTokens.recordSurface)
        }
    }

    private func visitOverview(_ detail: VisitDetail) -> some View {
        Section {
            locationAndStatus(detail)
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                VisitWorkOverview(
                    startedAt: detail.startedAt,
                    completedAt: detail.completedAt,
                    timeZoneIdentifier: detail.timeZoneIdentifier
                )
                if detail.isCorrectionLocked {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        Text("This visit has invoiced work.")
                            .font(Typography.recordMetadata.weight(.semibold))
                        Text("Corrections do not change saved invoices.")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityElement(children: .combine)
                    .accessibilityIdentifier("visit-invoice-warning")
                }
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
        .listRowSeparator(.hidden)
        .visitCardRowInsets()
    }

    private func visitActions(_ invoiceClients: [InvoiceRecipient]) -> some View {
        Section {
            VStack(spacing: SpacingTokens.related) {
                if !invoiceClients.isEmpty {
                    createInvoiceAction(invoiceClients)
                }
                if !invoiceClients.isEmpty {
                    visitSummaryButton.farrierFlowBorderedAction()
                } else {
                    visitSummaryButton.farrierFlowStandardPrimaryAction()
                }
            }
        }
        .listRowBackground(Color.clear)
    }

    private func createInvoiceAction(_ clients: [InvoiceRecipient]) -> some View {
        let selectableClients = clients.filter { !$0.isAmbiguous }
        return Button {
            if selectableClients.isEmpty {
                showsMatchingInvoiceClients = true
            } else if clients.count == 1 {
                invoiceClient = clients.first
            } else {
                showsInvoiceClientPicker = true
            }
        } label: {
            Text("Create Invoice")
                .visitActionLabel()
        }
        .farrierFlowStandardPrimaryAction()
        .accessibilityIdentifier("visit-create-invoice")
        .confirmationDialog("Select Client", isPresented: $showsInvoiceClientPicker, titleVisibility: .visible) {
            ForEach(selectableClients) { client in
                Button { invoiceClient = client } label: { Text(verbatim: client.label(locale: locale)) }
            }
            if selectableClients.count != clients.count {
                Button("Resolve Matching Clients") { showsMatchingInvoiceClients = true }
            }
        }
    }

    private var visitSummaryButton: some View {
        Button { showsVisitSummary = true } label: {
            Text("Visit Summary")
                .visitActionLabel()
        }
        .accessibilityIdentifier("visit-summary-action")
    }

    private func locationAndStatus(_ detail: VisitDetail) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.compact))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.related))
        return layout {
            Group {
                if let barnID = detail.barnID {
                    RecordNavigationLink {
                        BarnDetailView(barnID: barnID, allowsHorseLinks: false)
                    } label: {
                        locationSnapshot(detail, isLink: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .contentShape(Rectangle())
                    }
                    .accessibilityHint("Opens the service location details")
                } else {
                    locationSnapshot(detail)
                }
            }
            .accessibilityIdentifier("visit-detail-service-location-snapshot")
            .frame(maxWidth: .infinity, alignment: .leading)
            if detail.completedAt != nil {
                CompletedStatusPill()
                    .fixedSize(horizontal: !dynamicTypeSize.isAccessibilitySize, vertical: true)
                    .accessibilityIdentifier("visit-detail-status")
            }
        }
    }

    @ViewBuilder
    private var bookedNextAppointmentSection: some View {
        let booked = nextAppointmentModel.projection?.options.filter {
            $0.scheduledAppointmentStart != nil
        } ?? []
        if !booked.isEmpty {
            RecordSection(Text("Next Appointment")) {
                ForEach(booked) { option in
                    if let start = option.scheduledAppointmentStart {
                        LabeledContent {
                            Text(verbatim: bookedAppointmentDetails(start: start, location: option.scheduledServiceLocationName))
                        } label: {
                            Text(verbatim: option.horseName)
                        }
                        .accessibilityIdentifier("visit-booked-follow-up-\(option.horseName)")
                    }
                }
            }
            .listRowBackground(ColorTokens.recordSurface)
        }
    }

    private func finishInvoicePresentation() {
        loadVisitDetail()
        if let issuedInvoiceID {
            presentedInvoiceID = issuedInvoiceID
            self.issuedInvoiceID = nil
        }
    }

    private func loadVisitDetail() {
        guard !isDeleting, !didDelete else { return }
        model.load(locale: locale)
        if model.detail?.completedAt != nil {
            reloadNextAppointmentProjection()
        }
    }

    private func reloadNextAppointmentProjection() {
        let projectionNow = appClock.now()
        nextAppointmentModel.load(
            in: context,
            now: projectionNow,
            calendar: calendar,
            locale: locale
        )
    }

    private func bookedAppointmentDetails(start: Date, location: String?) -> String {
        let formatter = RecordDateFormatter(
            now: appClock.now(), calendar: calendar, locale: locale, timeZone: calendar.timeZone
        )
        return [formatter.dateTime(start), location]
            .compactMap { $0 }
            .formatted(.list(type: .and).locale(locale))
    }

    @ViewBuilder
    private func locationSnapshot(_ detail: VisitDetail, isLink: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.compact) {
                Text(verbatim: detail.serviceLocationNameSnapshot)
                    .font(.title2.weight(.semibold))
                    .fixedSize(horizontal: false, vertical: true)
                if isLink {
                    Image(systemName: "chevron.forward")
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            if let address = detail.serviceLocationAddressSnapshot {
                Text(address)
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func recordedServices(for horse: VisitHorseResult) -> some View {
        ForEach(horse.workItems) { workItem in
            if let serviceID = workItem.serviceID {
                NavigationLink {
                    ServiceDetailView(serviceID: serviceID, isCatalogPresentation: false)
                } label: {
                    workItemRow(workItem)
                        .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
                }
                .navigationLinkIndicatorVisibility(.visible)
                .accessibilityHint("Opens the service details")
                .accessibilityIdentifier("visit-detail-work-item-\(horse.id)-\(workItem.id)")
            } else {
                workItemRow(workItem)
                    .accessibilityIdentifier("visit-detail-work-item-\(horse.id)-\(workItem.id)")
            }
        }
    }

    private func workItemRow(_ workItem: VisitWorkItemResult) -> some View {
        let layout = dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: SpacingTokens.rowContent))
            : AnyLayout(HStackLayout(alignment: .firstTextBaseline, spacing: SpacingTokens.rowContent))
        return VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            layout {
                Text(workItem.serviceNameSnapshot)
                    .font(Typography.recordMetadata)
                    .fixedSize(horizontal: false, vertical: true)
                if !dynamicTypeSize.isAccessibilitySize { Spacer(minLength: SpacingTokens.rowContent) }
                Text(formattedAmount(
                    workItem.amountMinorUnits,
                    currencyCode: workItem.currencyCode
                ))
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .monospacedDigit()
                    .fixedSize(horizontal: false, vertical: true)
            }
            if workItem.serviceIsArchived == true {
                Text("Archived")
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(workItem.serviceNameSnapshot)
        .accessibilityValue(workItemAccessibilityValue(workItem))
    }

    private func totalText(for total: MoneyAvailability) -> String {
        switch total {
        case let .available(minorUnits):
            return formattedAmount(minorUnits, currencyCode: detailCurrencyCode)
        case .unavailable:
            return String(localized: "Total Unavailable", locale: locale)
        }
    }

    private var detailCurrencyCode: String {
        model.detail?.currencyCode ?? BusinessCurrency.unitedStatesDollar.rawValue
    }

    private func formattedAmount(
        _ minorUnits: Int64,
        currencyCode: String
    ) -> String {
        MoneyFormatter.currency(
            minorUnits: minorUnits,
            currencyCode: currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }

    private func workItemAccessibilityValue(_ workItem: VisitWorkItemResult) -> String {
        [
            formattedAmount(
                workItem.amountMinorUnits,
                currencyCode: workItem.currencyCode
            ),
            workItem.serviceIsArchived == true ? String(localized: "Archived", locale: locale) : nil,
        ]
        .compactMap { $0 }
        .formatted(.list(type: .and).locale(locale))
    }
}

extension View {
    func visitActionLabel() -> some View {
        font(.headline)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }

    @ViewBuilder
    func visitCardRowInsets(extraBottom: CGFloat = 0) -> some View {
        if #available(iOS 26, *) {
            listRowInsets(.top, SpacingTokens.tight)
                .listRowInsets(.bottom, SpacingTokens.tight + extraBottom)
        } else {
            listRowInsets(EdgeInsets(
                top: SpacingTokens.tight, leading: SpacingTokens.standard,
                bottom: SpacingTokens.tight + extraBottom, trailing: SpacingTokens.standard
            ))
        }
    }
}

private struct VisitWorkOverview: View {
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    let startedAt: Date
    let completedAt: Date?
    let timeZoneIdentifier: String?

    var body: some View {
        Group {
            if let completedAt {
                Text(verbatim: dateFormatter.dateTimeInterval(from: startedAt, to: completedAt))
                    .accessibilityLabel("Started \(dateFormatter.dateTime(startedAt)). Finished \(dateFormatter.dateTime(completedAt)).")
            } else {
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text("Started \(dateFormatter.dateTime(startedAt))")
                    Text("In Progress")
                        .foregroundStyle(ColorTokens.brandActionText)
                        .accessibilityIdentifier("visit-detail-status")
                }
                .accessibilityElement(children: .combine)
            }
        }
        .font(Typography.recordMetadata)
        .foregroundStyle(ColorTokens.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityIdentifier("visit-detail-work-dates")
    }

    private var dateFormatter: RecordDateFormatter {
        RecordDateFormatter(
            now: appClock.now(), calendar: calendar, locale: locale,
            timeZone: timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? timeZone
        )
    }
}

private struct VisitDetailPreview: View {
    private let fixture: PreviewFixtures.VisitPreviewFixture?

    init(state: PreviewFixtures.VisitPreviewState) {
        fixture = try? PreviewFixtures.visitPreview(state: state)
    }

    var body: some View {
        if let fixture {
            VisitDetailView(visitID: fixture.visitID, container: fixture.container)
                .modelContainer(fixture.container)
        } else {
            ModelContainerFailureView()
        }
    }
}

#Preview("Visit — Completed") {
    VisitDetailPreview(state: .completed)
}

#Preview("Visit — Missing Service Location") {
    VisitDetailPreview(state: .missingBarn)
        .dynamicTypeSize(.accessibility3)
        .preferredColorScheme(.dark)
}
