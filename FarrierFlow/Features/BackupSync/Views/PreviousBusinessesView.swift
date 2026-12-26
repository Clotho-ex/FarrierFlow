import SwiftUI

struct PreviousBusinessesSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.recordDates) private var dates
    @State private var path: [PreviousBusinessDestination] = []
    @State private var failedToOpen = false
    let workspace: BusinessWorkspaceManager

    var body: some View {
        NavigationStack(path: $path) {
            archiveList
                .navigationDestination(for: PreviousBusinessDestination.self) { destination in
                    PreviousBusinessView(archive: destination.archive, workspace: workspace, route: destination.route)
                }
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                    }
                }
                .alert("Couldn’t Open Previous Business", isPresented: $failedToOpen) {
                    Button("OK", role: .cancel) { }
                } message: {
                    Text("Make sure this iPhone is unlocked, then try again.")
                }
        }
        .farrierFlowNavigationBackground()
    }

    private var archiveList: some View {
        List {
            Section {
                ForEach(workspace.archives) { descriptor in
                    Button {
                        open(descriptor)
                    } label: {
                        LabeledContent {
                            Image(systemName: "chevron.right")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ColorTokens.textSecondary)
                                .accessibilityHidden(true)
                        } label: {
                            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                                if let name = descriptor.name { Text(name) }
                                else { Text("Previous Business") }
                                Text(verbatim: dates.date(descriptor.archivedAt))
                                    .font(.subheadline)
                                    .foregroundStyle(ColorTokens.textSecondary)
                            }
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .accessibilityIdentifier("previous-business-\(descriptor.id)")
                }
            } footer: {
                Text("These businesses are stored on this iPhone. Open one to browse or export its records and photos.")
            }
            .listRowBackground(ColorTokens.surface)
        }
        .scrollContentBackground(.hidden)
        .background(ColorTokens.background.ignoresSafeArea())
        .navigationTitle("Previous Businesses")
        .toolbarTitleDisplayMode(.inline)
    }

    private func open(_ descriptor: RetainedBusinessDescriptor) {
        do {
            let archive = try workspace.openArchive(descriptor)
            path.append(.init(archiveID: archive.id, archive: archive, route: .business))
        } catch {
            failedToOpen = true
        }
    }
}
