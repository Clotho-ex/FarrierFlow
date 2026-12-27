import SwiftData
import SwiftUI

struct ClientSharingRoute: Hashable { let clientID: PersistentIdentifier }
struct ClientSharingView: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.modelContext) private var context
    @Environment(\.backupSync) private var backup
    let clientID: PersistentIdentifier
    @State private var model = ClientSharingModel()
    @State private var revokes = false
    @State private var showsBackupSync = false
    @State private var removing: SharedPublicationListing?
    private var hasInvitationActions: Bool { model.available && model.current == nil }
    private var canCreateInvitation: Bool { backup?.canCreateSharedRecords == true }

    var body: some View {
        @Bindable var model = model
        Form {
            sharingStatus
            if let current = model.current {
                Section {
                    ForEach(model.horses.filter { current.horseIDs.contains($0.id) }) { Text($0.name) }
                    if let expires = current.expiresAt, current.status == "pending" {
                        RecordDetailField("Expires") {
                            Text(verbatim: recordDates.date(Date(timeIntervalSince1970: expires)))
                        }
                    }
                    Button(model.operation == .revoking ? "Revoking Access…" : "Revoke Access", role: .destructive) { revokes = true }
                        .disabled(model.busy)
                        .actionConfirmation(
                            "End sharing?", isPresented: $revokes, actionTitle: "Revoke", role: .destructive,
                            message: Text("The invitation and shared records will no longer open.")
                        ) {
                            Task { await model.revoke(backup: backup) }
                        }
                }
                .listRowBackground(ColorTokens.recordSurface)
            } else if model.available {
                Section {
                    ForEach(model.horses) { horse in
                        Toggle(horse.name, isOn: Binding(get: { model.selection.contains(horse.id) }, set: {
                            if $0 { model.selection.insert(horse.id) } else { model.selection.remove(horse.id) }
                        }))
                    }
                } header: { Text("Horses to Share") } footer: { Text("The code works once and expires after seven days.") }
                .listRowBackground(ColorTokens.recordSurface)
            }
            if !model.publications.isEmpty {
                publishedSummaries
            }
        }
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground()
        .navigationTitle("Client Sharing")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if hasInvitationActions && canCreateInvitation {
                ToolbarItem(placement: .topBarTrailing) {
                    invitationQRCodeAction
                }
            }
        }
        .navigationDestination(isPresented: $showsBackupSync) { BackupSyncView() }
        .alert(
            "Remove this shared summary?",
            isPresented: Binding(get: { removing != nil }, set: { if !$0 { removing = nil } }),
            presenting: removing
        ) { publication in
            Button("Remove", role: .destructive) {
                Task { await model.unpublish(publication, backup: backup) }
            }
            Button("Cancel", role: .cancel) {}
        }
        .task(id: backup?.sharingScope) { await reload() }
        .onChange(of: backup?.runtime?.recordsVersion) { _, _ in
            model.updateHorseChoices(clientID, in: context.container)
        }
        .farrierFlowRefreshable { await reload() }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if hasInvitationActions && !canCreateInvitation { invitationBackupAction }
        }
        .sheet(item: $model.invitation, onDismiss: { Task { await reload() } }) { invitation in
            ClientInvitationSheet(invitation: invitation)
        }
        .onDisappear { model.stop() }
    }

    private var invitationQRCodeAction: some View {
        Button {
            Task { await model.invite(backup: backup) }
        } label: {
            if model.operation == .inviting {
                ProgressView().controlSize(.small)
            } else {
                Image(systemName: "qrcode")
            }
        }
        .farrierFlowToolbarAction()
        .disabled(model.selection.isEmpty || model.busy)
        .accessibilityLabel(model.operation == .inviting ? Text("Creating Invitation…") : Text("Create Invitation QR Code"))
        .accessibilityIdentifier("sharing-create-invitation")
    }

    private var invitationBackupAction: some View {
        Button { showsBackupSync = true } label: {
            primaryLabel(Text("Open Backup & Sync"))
        }
        .farrierFlowBorderedAction()
        .accessibilityIdentifier("client-sharing-invitation-open-backup")
        .padding(.horizontal, SpacingTokens.standard)
        .padding(.vertical, SpacingTokens.compact)
        .background(ColorTokens.background)
    }

    private var sharingStatus: some View {
        Section {
            VStack(alignment: .leading, spacing: SpacingTokens.related) {
                if !model.clientName.isEmpty {
                    Text(verbatim: model.clientName)
                        .font(.headline)
                        .accessibilityAddTraits(.isHeader)
                }
                Text(model.statusTitle)
                    .font(.subheadline.weight(.semibold))
                    .accessibilityIdentifier("client-sharing-status")
                if let message = model.message {
                    Text(verbatim: message)
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if hasInvitationActions, !canCreateInvitation {
                    Text("Invitations are available when Backup & Sync is up to date.")
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("client-sharing-invitation-sync-note")
                }
                recoveryAction
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    @ViewBuilder
    private var recoveryAction: some View {
        switch model.readiness {
        case .setupRequired, .backupAttention:
            Button { showsBackupSync = true } label: {
                primaryLabel(Text(model.readiness == .setupRequired ? "Set Up Backup & Sync" : "Open Backup & Sync"))
            }
            .farrierFlowStandardPrimaryAction()
            .accessibilityIdentifier("client-sharing-open-backup")
        case .retry:
            Button { Task { await reload() } } label: { primaryLabel(Text("Try Again")) }
                .farrierFlowStandardPrimaryAction()
                .disabled(model.busy)
                .accessibilityIdentifier("client-sharing-retry")
        case .checking, .syncing, .backupUnavailable, .serviceUnavailable, .clientUnavailable, .ready:
            EmptyView()
        }
    }

    private func primaryLabel(_ title: Text) -> some View {
        title
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }

    private var publishedSummaries: some View {
        Section("Published Summaries") {
            ForEach(model.publications) { publication in
                VStack(alignment: .leading, spacing: 6) {
                    Text(verbatim: recordDates.date(Date(timeIntervalSince1970: publication.startedAt)))
                        .font(Typography.recordTitle)
                    Text(publication.horseNames.joined(separator: ", "))
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                    Button("Remove Summary", role: .destructive) { removing = publication }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    private func reload() async { await model.load(clientID, in: context.container, backup: backup) }

}

private struct ClientInvitationSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var qrImage: UIImage?
    @State private var preparedQR = false
    @State private var showsShare = false
    let invitation: FarrierInvitation

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(spacing: SpacingTokens.standard) {
                    if let qrImage {
                        Text("On the other iPhone, open Join Farrier in Horse Owner mode and tap Scan QR Code.")
                        Image(uiImage: qrImage)
                            .renderingMode(.original)
                            .resizable()
                            .interpolation(.none)
                            .scaledToFit()
                            .frame(maxWidth: 288)
                            .accessibilityLabel("Invitation QR code")
                            .accessibilityIdentifier("client-invitation-qr-code")
                            .opacity(scenePhase == .background ? 0 : 1)
                            .accessibilityHidden(scenePhase == .background)
                            .privacySensitive()
                    } else if preparedQR {
                        Text("QR code unavailable. You can still share the invitation.")
                    } else {
                        ProgressView("Preparing QR Code…")
                    }

                    Text("This invitation is private, can be used once and expires in seven days.")
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity)
                .padding(SpacingTokens.standard)
            }
            .farrierFlowScrollBackground()
            .navigationTitle("Scan to Join")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close", role: .cancel) { dismiss() }
                        .farrierFlowToolbarAction()
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                Button { showsShare = true } label: {
                    Label("Share Invitation", systemImage: "square.and.arrow.up")
                        .fixedSize(horizontal: false, vertical: true)
                        .farrierFlowStandardPrimaryActionLabel()
                }
                .farrierFlowStandardPrimaryAction()
                .accessibilityIdentifier("client-invitation-share")
                .padding(.horizontal, SpacingTokens.standard)
                .padding(.vertical, SpacingTokens.compact)
                .background(ColorTokens.background)
            }
            .sheet(isPresented: $showsShare) {
                ClientInvitationShareSheet(invitation: invitation)
            }
            .task {
                guard !preparedQR else { return }
                qrImage = ClientInvitationQRCode.makeImage(for: invitation.code)
                preparedQR = true
            }
        }
    }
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
