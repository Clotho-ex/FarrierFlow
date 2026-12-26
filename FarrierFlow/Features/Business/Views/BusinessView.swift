import SwiftData
import SwiftUI

struct BusinessView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(\.businessWorkspace) private var workspace
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @State private var path = NavigationPath()
    @State private var overview = BusinessOverviewModel()
    @State private var showsPreviousBusinesses = false

    var body: some View {
        NavigationStack(path: $path) {
            Group {
                if dynamicTypeSize.isAccessibilitySize {
                    directory.labelStyle(.titleOnly)
                } else {
                    directory
                }
            }
            .navigationTitle("Business")
            .toolbarTitleDisplayMode(
                dynamicTypeSize.isAccessibilitySize ? .inline : .inlineLarge
            )
            .recordNavigationDestinations(path: $path)
            .sheet(isPresented: $showsPreviousBusinesses) {
                if let workspace { PreviousBusinessesSheet(workspace: workspace).dynamicTypeSize(dynamicTypeSize) }
            }
            .navigationDestination(for: BusinessOverviewRoute.self) { route in
                switch route {
                case .outstandingInvoices:
                    InvoiceListView(path: $path, filter: .unpaid)
                case .completedVisits(let period):
                    CompletedVisitListView(period: period)
                case .recordedWork:
                    CompletedVisitListView()
                }
            }
        }
        .onChange(of: calendar) { _, _ in reload() }
        .onChange(of: locale) { _, _ in reload() }
        .onReturnFromBackground(reload)
        .onReceive(
            ModelSaveChanges.publisher(in: context.container, entities: [
                "BusinessProfile", "Invoice", "InvoiceVisit", "InvoiceLineItem", "Payment",
                "Visit", "VisitHorse", "Horse"
            ])
        ) {
            reload()
        }
        .task(id: overview.summary?.month.end) {
            guard let end = overview.summary?.month.end else { return }
            let delay = end.timeIntervalSince(appClock.now())
            guard delay > 0 else { reload(); return }
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            guard !Task.isCancelled else { return }
            reload()
        }
    }

    private var directory: some View {
        List {
            BusinessOverviewSection(model: overview, retry: reload) { path.append($0) }

            RecordSection(Text("Operations")) {
                NavigationLink(value: InvoiceRoute.list) {
                    Label("Invoices", systemImage: "doc.text")
                }
                NavigationLink(value: BusinessOverviewRoute.recordedWork) {
                    Label("Recorded Work", systemImage: "checkmark.circle")
                }
                .accessibilityIdentifier("business-recorded-work")
                NavigationLink(value: ServiceRoute.list) {
                    Label("Services", systemImage: "wrench.and.screwdriver")
                }
                NavigationLink(value: BarnRoute.list) {
                    Label("Service Locations", systemImage: "mappin.and.ellipse")
                }
            }
            .listRowBackground(ColorTokens.surface)

            RecordSection(Text("Settings")) {
                NavigationLink(value: BackupSyncRoute.account) {
                    Label {
                        Text(BackupSyncCopy.title)
                    } icon: {
                        Image(systemName: "icloud")
                    }
                }
                .accessibilityIdentifier("backup-sync-open")
                NavigationLink { AppExperienceSettingsView() } label: { Label("App Mode", systemImage: "arrow.triangle.2.circlepath") }
                    .accessibilityIdentifier("business-app-mode")
                if workspace?.archives.isEmpty == false {
                    Button { showsPreviousBusinesses = true } label: {
                        Label("Previous Businesses", systemImage: "archivebox")
                    }
                    .accessibilityIdentifier("business-previous-businesses")
                }
                NavigationLink(value: BusinessProfileRoute.editor) {
                    Label("Business Profile", systemImage: "person.text.rectangle")
                }
                NavigationLink(value: SubscriptionRoute.store) {
                    Label("Subscription", systemImage: "creditcard")
                }
            }
            .listRowBackground(ColorTokens.surface)

            Section {
                NavigationLink {
                    HelpAndSupportView()
                } label: {
                    Label("Help & Support", systemImage: "questionmark.circle")
                }
                NavigationLink {
                    AboutFarrierFlowView()
                } label: {
                    Label("About FarrierFlow", systemImage: "info.circle")
                }
            } header: {
                Text("Support").recordSectionHeading()
            }
            .listRowBackground(ColorTokens.surface)
        }
        .listSectionSpacing(.custom(SpacingTokens.section))
        .navigationLinkIndicatorVisibility(.visible)
        .farrierFlowScrollBackground()
        .onAppear(perform: reload)
        .farrierFlowRefreshable { reload() }
    }

    private func reload() {
        overview.load(in: context, now: appClock.now(), calendar: calendar, locale: locale)
    }
}
