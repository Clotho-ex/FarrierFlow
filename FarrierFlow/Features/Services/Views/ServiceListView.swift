import SwiftData
import SwiftUI

struct ServiceListView: View {
    @Environment(\.locale) private var locale
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @State private var model = ServiceListModel()
    @State private var showsEditor = false

    var body: some View {
        Group {
            switch model.loadState {
            case .loading where model.services.isEmpty:
                ProgressView("Loading Services…")
            case .failed where model.services.isEmpty:
                unavailableContent
            default:
                catalogContent
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Services")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            if subscription.allowsMutations {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Add Service", systemImage: "plus") {
                    showsEditor = true
                }
                .farrierFlowToolbarAction()
                .accessibilityIdentifier("service-add-action")
            }
            }
        }
        .sheet(isPresented: $showsEditor, onDismiss: reload) {
            ServiceEditorView()
        }
        .onAppear(perform: reload)
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in reload() }
    }

    @ViewBuilder
    private var catalogContent: some View {
        if model.services.isEmpty {
            List {
                RecordEmptyStateRow("No Services", description: subscription.allowsMutations ? Text("Add the work you charge for, such as a trim or full set.") : nil) {
                    if subscription.allowsMutations { addServiceAction }
                }
            }
            .farrierFlowScrollBackground()
        } else {
            List {
                if model.loadState == .failed {
                    Section {
                        HStack(alignment: .firstTextBaseline) {
                            Text("Services Unavailable")
                                .font(.subheadline.weight(.semibold))
                            Spacer()
                            Button("Retry", action: reload)
                        }
                        Text("Some services may not be current. Try loading again.")
                            .font(.footnote)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                    .listRowBackground(ColorTokens.surface)
                }

                if model.activeServices.isEmpty {
                    Section {
                        RecordEmptyStateRow("No Active Services", description: subscription.allowsMutations ? Text("Reactivate an archived service or add a new one.") : nil) {
                            if subscription.allowsMutations { addServiceAction }
                        }
                    }
                } else {
                    RecordSection(Text("Active")) {
                        serviceRows(model.activeServices)
                    }
                    .listRowBackground(ColorTokens.surface)
                }

                if !model.archivedServices.isEmpty {
                    RecordSection(Text("Archived")) {
                        serviceRows(model.archivedServices)
                    }
                    .listRowBackground(ColorTokens.surface)
                }
            }
            .farrierFlowScrollBackground()
        }
    }

    private var addServiceAction: some View {
        Button { showsEditor = true } label: {
            Label("New Service", systemImage: "plus")
                .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget)
        }
        .farrierFlowPrimaryAction()
        .controlSize(.large)
        .accessibilityIdentifier("service-empty-add-action")
    }

    private var unavailableContent: some View {
        ContentUnavailableView {
            Label("Services Unavailable", systemImage: "exclamationmark.circle")
        } description: {
            Text("FarrierFlow couldn’t load services.")
        } actions: {
            Button("Retry", action: reload)
        }
    }

    @ViewBuilder
    private func serviceRows(_ services: [ServiceDetailSnapshot]) -> some View {
        ForEach(services, id: \.id) { service in
            NavigationLink(value: ServiceRoute.detail(service.id)) {
                ServiceRow(service: service)
            }
            .navigationLinkIndicatorVisibility(.visible)
        }
    }

    private func reload() {
        model.load(in: ModelContext(context.container), locale: locale)
    }
}
