import SwiftData
import SwiftUI

struct ClientSharingRoute: Hashable { let clientID: PersistentIdentifier }
struct ClientSharingView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.backupSync) private var backup
    let clientID: PersistentIdentifier
    @State private var model = ClientSharingModel()
    @State private var revokes = false
    @State private var removing: SharedPublicationListing?
    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                if !model.clientName.isEmpty { Text(model.clientName).font(.headline) }
                Text(model.statusTitle)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .accessibilityIdentifier("client-sharing-status")
            }
            if let current = model.current {
                Section {
                    Label(current.status == "connected" ? "Connected" : "Invitation Pending", systemImage: current.status == "connected" ? "checkmark.shield" : "envelope")
                    ForEach(model.horses.filter { current.horseIDs.contains($0.id) }) { Text($0.name) }
                    if let expires = current.expiresAt, current.status == "pending" {
                        RecordDetailField("Expires") {
                            Text(Date(timeIntervalSince1970: expires), format: .dateTime.month(.abbreviated).day().year())
                        }
                    }
                    Button("Revoke Access", role: .destructive) { revokes = true }
                        .disabled(model.busy).confirmationDialog("End sharing?", isPresented: $revokes) {
                            Button("Remove Access", role: .destructive) { Task { await model.revoke(backup: backup) } }
                        } message: { Text("The invitation and shared records will no longer open. Your business records stay here.") }
                }
            } else if model.available {
                Section {
                    ForEach(model.horses) { horse in
                        Toggle(horse.name, isOn: Binding(get: { model.selection.contains(horse.id) }, set: {
                            if $0 { model.selection.insert(horse.id) } else { model.selection.remove(horse.id) }
                        }))
                    }
                    Button("Create Private Invitation", systemImage: "person.badge.plus") { Task { await model.invite(backup: backup) } }
                        .disabled(model.selection.isEmpty || model.busy).accessibilityIdentifier("sharing-create-invitation")
                } header: { Text("Horses to Share") } footer: { Text("The code works once and expires after seven days.") }
            }
            if !model.publications.isEmpty {
                Section("Published Summaries") {
                    ForEach(model.publications) { publication in
                        VStack(alignment: .leading, spacing: 6) {
                            Text(Date(timeIntervalSince1970: publication.startedAt), format: .dateTime.day().month().year())
                                .font(Typography.recordTitle)
                            Text(publication.horseNames.joined(separator: ", "))
                                .font(Typography.recordMetadata)
                                .foregroundStyle(ColorTokens.textSecondary)
                            Button("Remove Summary", role: .destructive) { removing = publication }
                                .confirmationDialog("Remove this shared summary?", isPresented: Binding(get: { removing?.id == publication.id }, set: { if !$0 { removing = nil } })) {
                                    Button("Remove Summary", role: .destructive) { Task { await model.unpublish(publication, backup: backup) }; removing = nil }
                                }
                        }.fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            if let message = model.message {
                Section {
                    Text(message).fixedSize(horizontal: false, vertical: true)
                    if model.readiness == .retry {
                        Button("Try Again") { Task { await reload() } }.disabled(model.busy)
                    }
                    if model.readiness != .backupUnavailable {
                        NavigationLink { BackupSyncView() } label: {
                            Label(model.readiness == .setupRequired ? "Set Up Backup & Sync" : "Backup & Sync", systemImage: "icloud")
                        }
                        .navigationLinkIndicatorVisibility(.visible)
                    }
                }
            }
            if model.busy { ProgressView("Checking Sharing…") }
        }.farrierFlowScrollBackground().navigationTitle("Client Sharing").navigationBarTitleDisplayMode(.inline)
        .task { await reload() }.farrierFlowRefreshable { await reload() }
        .onChange(of: backup?.accountState) { _, _ in Task { await reload() } }
        .onChange(of: backup?.runtime?.state) { _, _ in Task { await reload() } }
        .onChange(of: backup?.runtime?.recordsVersion) { _, _ in Task { await reload() } }
        .sheet(item: $model.invitation, onDismiss: { Task { await reload() } }) { invitation in
            ClientInvitationShareSheet(invitation: invitation)
        }
        .onDisappear { model.stop() }
    }
    private func reload() async { await model.load(clientID, in: context.container, backup: backup) }
}

private struct ClientInvitationShareSheet: UIViewControllerRepresentable {
    let invitation: FarrierInvitation
    func makeUIViewController(context: Context) -> UIActivityViewController {
        let text = String(localized: "Join my private horse library in FarrierFlow. Choose Horse Owner mode, sign in with Apple, then tap Join Farrier and paste this code:") + "\n\n" + invitation.code + "\n\n" +
            String(localized: "This invitation is private, can be used once and expires in seven days.")
        return UIActivityViewController(activityItems: [text], applicationActivities: nil)
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
