import SwiftUI
import SwiftData

struct BarnListView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(SubscriptionAccessModel.self) private var subscription
    @Environment(\.backupSync) private var backupSync
    @State private var model = BarnListModel()
    @State private var showsEditor = false

    var body: some View {
        Group {
            if model.barns.isEmpty, model.loadState == .loading {
                ProgressView("Loading service locations…")
            } else if model.barns.isEmpty, model.loadState == .failed {
                ContentUnavailableView {
                    Label("Couldn’t Load Service Locations", systemImage: "exclamationmark.circle")
                } description: {
                    Text("FarrierFlow couldn’t load your service locations.")
                } actions: {
                    Button("Retry", action: reload)
                }
            } else if model.barns.isEmpty {
                List {
                    RecordEmptyStateRow("No Service Locations", description: subscription.allowsMutations ? Text("Add a barn, stable, or customer stop before assigning horses.") : nil) {
                        if subscription.allowsMutations {
                            Button { showsEditor = true } label: {
                                Label("New Service Location", systemImage: "plus")
                                    .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget)
                            }
                            .farrierFlowPrimaryAction()
                            .controlSize(.large)
                            .accessibilityIdentifier("service-location-empty-add-action")
                        }
                    }
                }
                .farrierFlowScrollBackground()
            } else {
                List {
                    Section {
                        ForEach(
                            model.barns,
                            id: \.id
                        ) { barn in
                            NavigationLink(
                                value: BarnRoute.detail(
                                    barn.id
                                )
                            ) {
                                BarnRow(barn: barn)
                            }
                            .navigationLinkIndicatorVisibility(.visible)
                            .listRowBackground(ColorTokens.surface)
                        }
                    } header: {
                        Text(serviceLocationCountLabel).recordSectionHeading()
                            .rollingStateText(value: model.barns.count)
                            .textCase(nil)
                    }
                }
                .listSectionSpacing(.custom(SpacingTokens.related))
                .farrierFlowScrollBackground()
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Service Locations")
        .toolbarTitleDisplayMode(.inline)
        .toolbar {
            if subscription.allowsMutations {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Add Service Location", systemImage: "plus") {
                        showsEditor = true
                    }
                    .farrierFlowToolbarAction()
                    .disabled(model.loadState != .loaded && model.barns.isEmpty)
                }
            }
        }
        .sheet(isPresented: $showsEditor, onDismiss: reload) {
            BarnEditorView()
        }
        .onAppear(perform: reload)
        .onChange(of: backupSync?.runtime?.recordsVersion) { _, _ in reload() }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message),
                primaryButton: .default(Text("Retry"), action: reload), secondaryButton: .cancel())
        }
    }

    private func reload() {
        model.load(in: ModelContext(context.container))
    }

    private var serviceLocationCountLabel: LocalizedStringKey {
        model.barns.count == 1
            ? "1 service location"
            : "\(model.barns.count) service locations"
    }
}
