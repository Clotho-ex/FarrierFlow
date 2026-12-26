import SwiftData
import SwiftUI
import UIKit

nonisolated enum PreviousBusinessRoute: Hashable {
    case business, clients, horses, locations, appointments, visits, services, invoices
    case client(PersistentIdentifier), horse(PersistentIdentifier), location(PersistentIdentifier)
    case appointment(PersistentIdentifier), visit(PersistentIdentifier), invoice(PersistentIdentifier)
    case photos(PersistentIdentifier, horseName: String)
}

nonisolated struct PreviousBusinessDestination: Hashable {
    let archiveID: String
    let archive: RetainedBusinessArchive
    let route: PreviousBusinessRoute

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.archiveID == rhs.archiveID && lhs.route == rhs.route
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(archiveID)
        hasher.combine(route)
    }
}

struct PreviousBusinessView: View {
    @Environment(\.backupSync) private var activeBackup
    @Environment(\.recordDates) private var dates
    @Environment(\.locale) private var locale
    @State private var confirmsImport = false
    @State private var operation: Operation?
    @State private var export: ArchiveShare?
    @State private var exportTask: Task<Void, Never>?
    @State private var didImport = false
    @State private var importAllowed = false
    @State private var alert: FeatureAlert?
    @State private var showsInvoiceHistory = false
    @State private var hasInvoiceHistory = false

    let archive: RetainedBusinessArchive
    let workspace: BusinessWorkspaceManager
    let route: PreviousBusinessRoute

    private enum Operation {
        case export, importCopy
    }

    private struct ArchiveShare: Identifiable {
        let url: URL
        var id: URL { url }

        func remove() { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
    }

    var body: some View { destination(for: route) }

    private var dashboard: some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                    Text(verbatim: archive.name)
                        .font(.title2.weight(.semibold))
                        .accessibilityAddTraits(.isHeader)
                    Text("Archived \(dates.date(archive.archivedAt))")
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                    Text("This read-only copy stays on this iPhone and is kept out of Backup & Sync.")
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .listRowBackground(ColorTokens.recordSurface)

            recordLinks
            archiveActions
        }
        .scrollContentBackground(.hidden)
        .background(ColorTokens.background.ignoresSafeArea())
        .navigationTitle("Previous Business")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: archive.id) {
            refreshImportAvailability()
            do { hasInvoiceHistory = try InvoiceHistoryArchiveReader(container: archive.container).invoiceCount() > 0 }
            catch { hasInvoiceHistory = true } // The history view can explain and retry a failed read.
        }
        .onChange(of: activeBackup?.runtime?.recordsVersion) { _, _ in refreshImportAvailability() }
        .sheet(isPresented: $showsInvoiceHistory) {
            InvoiceHistorySheet(container: archive.container)
        }
        .sheet(item: Binding(get: { export }, set: { if $0 == nil { finishExport() } }), onDismiss: finishExport) { share in
            InvoiceShareSheet(url: share.url) { _ in finishExport() }
        }
        .onDisappear {
            exportTask?.cancel()
            finishExport()
        }
        .alert("Import a Copy?", isPresented: $confirmsImport) {
            Button("Import a Copy", action: importCopy)
            Button("Cancel", role: .cancel) {}
        } message: {
            if hasInvoiceHistory {
                Text("Records and photos are copied into your current business and may be backed up. Invoice History stays in this archive, which you can still open and export.")
            } else {
                Text("Records and photos are copied into your current business and may be backed up. The archive stays on this iPhone.")
            }
        }
        .alert(item: $alert) { alert in
            Alert(title: Text(alert.title), message: Text(alert.message))
        }
    }

    private var recordLinks: some View {
        RecordSection(Text("Records")) {
            NavigationLink("Clients", value: link(.clients))
                .accessibilityIdentifier("previous-business-clients")
            NavigationLink("Horses", value: link(.horses))
            NavigationLink("Service Locations", value: link(.locations))
            NavigationLink("Appointments", value: link(.appointments))
            NavigationLink("Visits", value: link(.visits))
            NavigationLink("Services", value: link(.services))
            NavigationLink("Invoices", value: link(.invoices))
            if hasInvoiceHistory {
                Button("Invoice History") { showsInvoiceHistory = true }
                    .accessibilityIdentifier("previous-business-invoice-history")
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    private func link(_ route: PreviousBusinessRoute) -> PreviousBusinessDestination {
        .init(archiveID: archive.id, archive: archive, route: route)
    }

    @ViewBuilder
    private func destination(for route: PreviousBusinessRoute) -> some View {
        switch route {
        case .business:
            dashboard
        case .clients:
            PreviousBusinessRecords(archive: archive, title: "Clients", sortBy: [SortDescriptor(\Client.name)]) { client in
                NavigationLink(client.name, value: link(.client(client.persistentModelID)))
                    .accessibilityIdentifier("previous-business-client")
            }
        case .horses:
            PreviousBusinessRecords(archive: archive, title: "Horses", sortBy: [SortDescriptor(\Horse.name)]) { horse in
                NavigationLink(horse.name, value: link(.horse(horse.persistentModelID)))
            }
        case .locations:
            PreviousBusinessRecords(archive: archive, title: "Service Locations", sortBy: [SortDescriptor(\Barn.name)]) { barn in
                NavigationLink(barn.name, value: link(.location(barn.persistentModelID)))
            }
        case .appointments:
            PreviousBusinessRecords(archive: archive, title: "Appointments",
                                    sortBy: [SortDescriptor(\Appointment.startDate, order: .reverse)]) { appointment in
                NavigationLink(value: link(.appointment(appointment.persistentModelID))) {
                    recordLabel(appointment.barn?.name, detail: appointmentDate(appointment))
                }
            }
        case .visits:
            PreviousBusinessRecords(archive: archive, title: "Visits",
                                    sortBy: [SortDescriptor(\Visit.startedAt, order: .reverse)]) { visit in
                NavigationLink(value: link(.visit(visit.persistentModelID))) {
                    recordLabel(visit.serviceLocationNameSnapshot, detail: visitDate(visit))
                }
            }
        case .services:
            PreviousBusinessRecords(archive: archive, title: "Services", sortBy: [SortDescriptor(\Service.name)]) { service in
                VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                    Text(service.name).font(Typography.recordTitle)
                    Text(verbatim: amount(service.defaultAmountMinorUnits, currency: service.currencyCode))
                    if service.isArchived { Text("Archived").foregroundStyle(ColorTokens.textSecondary) }
                }
            }
        case .invoices:
            PreviousBusinessRecords(archive: archive, title: "Invoices",
                                    sortBy: [SortDescriptor(\Invoice.number, order: .reverse)]) { invoice in
                NavigationLink(value: link(.invoice(invoice.persistentModelID))) {
                    if let summary = try? InvoiceProjection.summary(from: invoice, locale: locale) {
                        InvoiceRow(summary: summary)
                    } else {
                        recordLabel(invoice.clientNameSnapshot, detail: dates.date(invoice.invoiceDate))
                    }
                }
            }
        case .client(let id):
            recordDetail(Client.self, id: id, content: clientDetail)
        case .horse(let id):
            recordDetail(Horse.self, id: id, content: horseDetail)
        case .location(let id):
            recordDetail(Barn.self, id: id, content: locationDetail)
        case .appointment(let id):
            recordDetail(Appointment.self, id: id, content: appointmentDetail)
        case .visit(let id):
            recordDetail(Visit.self, id: id, content: visitDetail)
        case .invoice(let id):
            recordDetail(Invoice.self, id: id, content: invoiceDetail)
        case .photos(let id, let horseName):
            PreviousBusinessPhotos(archive: archive, visitHorseID: id, horseName: horseName)
        }
    }

    @ViewBuilder
    private func recordDetail<Record: PersistentModel, Content: View>(
        _ type: Record.Type, id: PersistentIdentifier, @ViewBuilder content: (Record) -> Content
    ) -> some View {
        if let record = try? archive.container.mainContext.existingModel(type, for: id) {
            content(record)
        } else {
            ContentUnavailableView("Record Unavailable", systemImage: "archivebox")
                .background(ColorTokens.background.ignoresSafeArea())
        }
    }

    private var archiveActions: some View {
        RecordSection(Text("Archive Actions")) {
            if operation == .export {
                ProgressView("Preparing Archive…")
            } else {
                Button("Export Archive", systemImage: "square.and.arrow.up", action: prepareExport)
                    .disabled(operation != nil)
                    .accessibilityIdentifier("previous-business-export")
            }
            Text("An export includes private business information.")
                .font(.footnote)
                .foregroundStyle(ColorTokens.textSecondary)

            if operation == .importCopy {
                ProgressView("Importing Records…")
            } else if didImport {
                Label("Copy Imported", systemImage: "checkmark.circle")
                    .foregroundStyle(ColorTokens.success)
            } else {
                Button("Import a Copy", systemImage: "tray.and.arrow.down") { confirmsImport = true }
                    .disabled(!importAllowed || operation != nil)
                    .accessibilityIdentifier("previous-business-import")
                if !importAllowed {
                    Text("Finish setting up your current business, then import before adding records or services.")
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    private func prepareExport() {
        guard operation == nil else { return }
        operation = .export
        exportTask = Task {
            defer { operation = nil }
            do {
                let prepared = ArchiveShare(url: try await workspace.exportArchive(archive))
                if Task.isCancelled { prepared.remove() }
                else { export = prepared }
            } catch where !Task.isCancelled {
                reportError(error, title: "Couldn’t Prepare Export",
                            fallback: "The archive is still on this iPhone. Try exporting again.")
            } catch { }
        }
    }

    private func finishExport() {
        if let share = export {
            share.remove()
            export = nil
        }
    }

    private func refreshImportAvailability() {
        importAllowed = workspace.canImport(archive)
    }

    private func importCopy() {
        guard operation == nil, workspace.canImport(archive) else {
            alert = FeatureAlert(title: "Import Unavailable", message: "Finish setting up your current business, then import before adding records or services.")
            return
        }
        operation = .importCopy
        Task {
            defer {
                operation = nil
                refreshImportAvailability()
            }
            do {
                try await workspace.importArchive(archive)
                ActionCompletionFeedback.play()
                didImport = true
            } catch {
                reportError(error, title: "Couldn’t Import Records",
                            fallback: "The archive is still on this iPhone. Try again or prepare an export.")
            }
        }
    }

    private func reportError(_ error: Error, title: LocalizedStringResource, fallback: LocalizedStringResource) {
        if let message = (error as? BusinessWorkspaceError)?.errorDescription {
            alert = FeatureAlert(title: title, message: "\(message)")
        } else {
            alert = FeatureAlert(title: title, message: fallback)
        }
    }

    private func clientDetail(_ client: Client) -> some View {
        PreviousBusinessDetail(title: client.name) {
            Section {
                if [client.phone, client.email, client.notes].allSatisfy({ $0?.isEmpty ?? true }) {
                    Text("No Contact Details").foregroundStyle(ColorTokens.textSecondary)
                } else {
                    field("Phone", client.phone)
                    field("Email", client.email)
                    field("Notes", client.notes)
                }
            }
            if !client.horses.isEmpty {
                RecordSection(Text("Horses")) {
                    ForEach(client.horses.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { horse in
                        NavigationLink(horse.name, value: link(.horse(horse.persistentModelID)))
                    }
                }
            }
        }
    }

    private func horseDetail(_ horse: Horse) -> some View {
        PreviousBusinessDetail(title: horse.name) {
            Section {
                field("Client", horse.client?.name)
                field("Service Location", horse.currentBarn?.name)
                field("Default Service", horse.defaultService?.name)
                field("Safety Notes", horse.safetyNotes)
            }
            let visits = horse.visitHorses.compactMap(\.visit).sorted { $0.startedAt > $1.startedAt }
            if !visits.isEmpty {
                RecordSection(Text("Visits")) {
                    ForEach(visits) { visit in
                        NavigationLink(value: link(.visit(visit.persistentModelID))) {
                            recordLabel(visit.serviceLocationNameSnapshot, detail: visitDate(visit))
                        }
                    }
                }
            }
        }
    }

    private func locationDetail(_ barn: Barn) -> some View {
        PreviousBusinessDetail(title: barn.name) {
            Section {
                field("Address", barn.address)
                field("Contact Notes", barn.contactNotes)
            }
            if !barn.horses.isEmpty {
                RecordSection(Text("Horses")) {
                    ForEach(barn.horses.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }) { horse in
                        NavigationLink(horse.name, value: link(.horse(horse.persistentModelID)))
                    }
                }
            }
        }
    }

    private func appointmentDetail(_ appointment: Appointment) -> some View {
        PreviousBusinessDetail(title: String(localized: "Appointment", locale: locale)) {
            Section {
                field("Date", appointmentDate(appointment))
                field("Service Location", appointment.barn?.name)
                field("Address", appointment.barn?.address)
                field("Duration", appointment.expectedDurationMinutes.map { AppointmentDurationFormatter.string(minutes: $0, locale: locale) })
                field("Appointment Notes", appointment.notes)
                if let visit = appointment.visit {
                    NavigationLink("Visit", value: link(.visit(visit.persistentModelID)))
                }
            }
            RecordSection(Text("Horses")) {
                ForEach(appointment.appointmentHorses) { member in
                    recordLabel(member.horse?.name, detail: member.plannedService?.name)
                }
            }
        }
    }

    private func visitDetail(_ visit: Visit) -> some View {
        PreviousBusinessDetail(title: String(localized: "Visit", locale: locale)) {
            Section {
                field("Service Location", visit.serviceLocationNameSnapshot)
                field("Address", visit.serviceLocationAddressSnapshot)
                field("Started", visitDate(visit))
                if let completedAt = visit.completedAt {
                    field("Finished", savedDate(completedAt, timeZone: visit.appointment?.timeZoneIdentifier))
                } else {
                    Text("In Progress").foregroundStyle(ColorTokens.textSecondary)
                }
            }
            ForEach(visit.visitHorses) { member in
                let name = member.horse?.name ?? String(localized: "Horse", locale: locale)
                RecordSection(Text(verbatim: name)) {
                    if let outcome = VisitOutcome(rawValue: member.outcomeRawValue) {
                        Text(outcome.localizedTitle)
                    }
                    ForEach(member.workItems) { item in
                        RecordDetailField(Text(verbatim: item.serviceNameSnapshot), content: {
                            Text(verbatim: amount(item.amountMinorUnits, currency: item.currencyCode))
                        })
                    }
                    field("Work Notes", member.workNotes)
                    if !member.photographs.isEmpty {
                        NavigationLink("Photos", value: link(.photos(member.persistentModelID, horseName: name)))
                        .accessibilityIdentifier("previous-business-visit-photos")
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func invoiceDetail(_ invoice: Invoice) -> some View {
        if let detail = try? InvoiceProjection.detail(from: invoice, locale: locale) {
            PreviousBusinessDetail(title: String(localized: "Invoice \(detail.number)", locale: locale)) {
                Section {
                    field("Bill To", detail.clientName)
                    field("Email", detail.clientEmail)
                    field("Phone", detail.clientPhone)
                    field("Invoice Date", dates.date(detail.invoiceDate))
                    field("Due Date", detail.dueDate.map { dates.date($0) })
                    field("Status", detail.status.displayName)
                    if case .available(let total) = detail.total {
                        field("Invoice Total", amount(total, currency: detail.currencyCode))
                    }
                    field("Note", detail.note)
                }
                ForEach(detail.visits) { visit in
                    RecordSection(Text(verbatim: visit.serviceLocationName)) {
                        field("Date", dates.date(visit.visitDate))
                        field("Address", visit.serviceLocationAddress)
                        ForEach(visit.lineItems) { InvoiceLineItemRow(lineItem: $0) }
                    }
                }
                if let payment = detail.payment {
                    RecordSection(Text("Payment")) {
                        field("Paid Amount", amount(payment.amountMinorUnits, currency: payment.currencyCode))
                        field("Payment Date", dates.date(payment.receivedAt))
                        field("Method", payment.method.displayName)
                        field("Details", payment.otherDescription)
                        field("Reference", payment.reference)
                        field("Internal Note", payment.note)
                    }
                }
                RecordSection(Text("From")) {
                    Text(verbatim: detail.businessName)
                    field("Email", detail.businessEmail)
                    field("Phone", detail.businessPhone)
                    field("Address", detail.businessAddress)
                }
            }
        } else {
            ContentUnavailableView("Invoice Unavailable", systemImage: "doc")
                .background(ColorTokens.background.ignoresSafeArea())
        }
    }

    @ViewBuilder
    private func field(_ title: LocalizedStringKey, _ value: String?) -> some View {
        if let value, !value.isEmpty { RecordDetailField(title, value: value) }
    }

    private func recordLabel(_ title: String?, detail: String?) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
            if let title { Text(verbatim: title).font(Typography.recordTitle) }
            else { Text("Unavailable").font(Typography.recordTitle) }
            if let detail { Text(verbatim: detail).font(.subheadline).foregroundStyle(ColorTokens.textSecondary) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func amount(_ minorUnits: Int64, currency: String) -> String {
        MoneyFormatter.currency(minorUnits: minorUnits, currencyCode: currency, locale: locale)
            ?? String(localized: "Unavailable", locale: locale)
    }

    private func appointmentDate(_ appointment: Appointment) -> String {
        savedDate(appointment.startDate, timeZone: appointment.timeZoneIdentifier)
    }

    private func visitDate(_ visit: Visit) -> String {
        savedDate(visit.startedAt, timeZone: visit.appointment?.timeZoneIdentifier)
    }

    private func savedDate(_ date: Date, timeZone: String?) -> String {
        AppointmentDateDisplay(start: date, now: dates.now, savedTimeZone: timeZone,
                               calendar: dates.calendar, locale: locale).dateTimeWithZone
    }
}

private struct PreviousBusinessRecords<Record: PersistentModel, Row: View>: View {
    @State private var context: ModelContext?
    @State private var records: [Record]?
    @State private var failed = false
    let archive: RetainedBusinessArchive
    let title: LocalizedStringResource
    let sortBy: [SortDescriptor<Record>]
    @ViewBuilder let row: (Record) -> Row

    var body: some View {
        Group {
            if failed {
                ContentUnavailableView {
                    Label("Records Unavailable", systemImage: "exclamationmark.circle")
                } actions: {
                    Button("Retry", action: load)
                }
            } else if let records {
                if records.isEmpty {
                    ContentUnavailableView("No Archived Records", systemImage: "archivebox")
                } else {
                    List(records, id: \.persistentModelID, rowContent: row)
                }
            } else {
                ProgressView("Loading Records…")
            }
        }
        .scrollContentBackground(.hidden)
        .background(ColorTokens.background.ignoresSafeArea())
        .navigationTitle(Text(title))
        .navigationBarTitleDisplayMode(.inline)
        .task(id: archive.id) { load() }
    }

    private func load() {
        do {
            let context = ModelContext(archive.container)
            context.autosaveEnabled = false
            records = try context.fetch(FetchDescriptor<Record>(sortBy: sortBy))
            self.context = context
            failed = false
        } catch {
            failed = true
        }
    }
}

private struct PreviousBusinessDetail<Content: View>: View {
    let title: String
    @ViewBuilder let content: () -> Content

    var body: some View {
        List { content().listRowBackground(ColorTokens.recordSurface) }
            .scrollContentBackground(.hidden)
        .background(ColorTokens.background.ignoresSafeArea())
            .navigationTitle(Text(verbatim: title))
            .navigationBarTitleDisplayMode(.inline)
    }
}

private struct PreviousBusinessPhotos: View {
    @State private var library: PhotographLibrary
    @State private var items: [PhotographItem]?
    @State private var selected: PhotographItem?
    @State private var failed = false
    let visitHorseID: PersistentIdentifier
    let horseName: String

    init(archive: RetainedBusinessArchive, visitHorseID: PersistentIdentifier, horseName: String) {
        _library = State(initialValue: PhotographLibrary(container: archive.container, fileStore: archive.photoStore))
        self.visitHorseID = visitHorseID
        self.horseName = horseName
    }

    var body: some View {
        Group {
            if failed {
                ContentUnavailableView {
                    Label("Photos Unavailable", systemImage: "photo.badge.exclamationmark")
                } actions: {
                    Button("Retry", action: load)
                }
            } else if let items {
                if items.isEmpty {
                    ContentUnavailableView("No Photos", systemImage: "photo.on.rectangle")
                } else {
                    ScrollView {
                        PhotographGrid(items: items, library: library, onOpen: { selected = $0 })
                    }
                }
            } else {
                ProgressView("Loading Photos…")
            }
        }
        .background(ColorTokens.background.ignoresSafeArea())
        .navigationTitle("Photos")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: visitHorseID) { load() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            selected = nil
            items = nil
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in load() }
        .sheet(item: $selected) { photo in
            if let items, let index = items.firstIndex(where: { $0.id == photo.id }) {
                PhotographFullImageView(item: photo, url: library.canonicalURL(for: photo.id), horseName: horseName,
                                        position: index + 1, total: items.count)
                    .environment(\.backupSync, nil)
            }
        }
    }

    private func load() {
        do {
            items = try library.items(for: visitHorseID)
            failed = false
        } catch {
            failed = true
        }
    }
}
