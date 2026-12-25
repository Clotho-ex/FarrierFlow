import SwiftData
import SwiftUI

struct SharedVisitPublicationView: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.backupSync) private var backup
    @Environment(\.appClock) private var clock
    @Environment(\.locale) private var locale
    @Environment(PhotographLibrary.self) private var library
    let request: VisitSummaryRequest
    @Binding var requiresFreshReview: Bool
    @State private var model = SharedVisitPublicationModel()
    @State private var attempt = 0
    @State private var checkRevision = 0
    @State private var recoveryRoute: RecoveryRoute?

    private enum RecoveryRoute: Hashable { case backupSync, clientSharing(PersistentIdentifier) }

    var body: some View {
        VStack(spacing: 0) {
            reviewContent
            reviewActions
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Review Sharing").navigationBarTitleDisplayMode(.inline)
        .navigationDestination(item: $recoveryRoute) { route in
            switch route {
            case .backupSync: BackupSyncView()
            case .clientSharing(let clientID): ClientSharingView(clientID: clientID)
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task(id: SharingCheck(scope: backup?.sharingScope, revision: checkRevision)) { await loadDestination() }
        .onChange(of: model.needsReview || model.availability == .reviewChoices) { _, needsReview in
            if needsReview { requiresFreshReview = true }
        }
        .task(id: attempt) {
            guard attempt > 0 else { return }
            await model.publish(request, in: context.container, library: library, backup: backup, now: clock.now(), locale: locale)
        }
        .onDisappear { Task { await model.discard(backup: backup) } }
    }

    private var availability: SharedVisitPublicationModel.Availability {
        model.visibleAvailability(backup: backup)
    }

    private var reviewContent: some View {
        List {
            if availability != .checking, availability != .ready {
                Section {
                    SharingAvailabilityNotice(availability: availability)
                    availabilityAction
                }
                .listRowBackground(Color.clear)
            }
            Section {
                ForEach(request.source.horses.filter { request.selection.visitHorseIDs.contains($0.id) }) { horse in
                    includedContent(for: horse)
                }
            } header: {
                if !model.clientName.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("To \(model.clientName)")
                            .font(.title2.bold())
                            .foregroundStyle(Color(uiColor: .label))
                            .accessibilityAddTraits(.isHeader)
                        if case .client(let id) = request.selection.recipient,
                           let context = request.source.recipientContext(for: id, locale: locale) {
                            Text(verbatim: context)
                                .font(.subheadline)
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                        Text(verbatim: recordDates.date(request.source.startedAt))
                            .font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                    }
                    .textCase(nil)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            .listRowBackground(ColorTokens.recordSurface)
            if model.published {
                Label("Published", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(ColorTokens.success)
                    .accessibilityIdentifier("summary-publish-success")
                    .listRowBackground(ColorTokens.recordSurface)
            }
            if model.availability == .ready, model.replacesEarlierVersion, !model.published {
                StatusNotice(title: Text("Replacing a shared summary"),
                             message: Text("Replaces any earlier version."), tone: .information)
                    .listRowBackground(Color.clear)
            }
            if let message = model.message {
                StatusNotice(title: Text(model.needsReview ? "Review Choices" : model.published ? "Photo Cleanup" : "Publishing Interrupted"),
                             message: Text(verbatim: message), tone: .warning)
                    .listRowBackground(Color.clear)
            }

        }
        .listStyle(.insetGrouped)
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground()
    }

    @ViewBuilder private var availabilityAction: some View {
        switch availability {
        case .setupRequired, .backupAttention:
            Button { recoveryRoute = .backupSync } label: {
                availabilityActionLabel(Text(availability == .setupRequired ? "Set Up Backup & Sync" : "Open Backup & Sync"))
            }
            .farrierFlowStandardPrimaryAction()
            .accessibilityIdentifier("summary-open-backup-sync")
        case .clientDisconnected, .invitationPending, .horsesNotShared, .connectionNeedsReview:
            if case .client(let clientID) = request.selection.recipient {
                Button { recoveryRoute = .clientSharing(clientID) } label: {
                    availabilityActionLabel(Text("Open Client Sharing"))
                }
                .farrierFlowStandardPrimaryAction()
                .accessibilityIdentifier("summary-open-client-sharing")
            }
        case .retry:
            Button { checkRevision += 1 } label: { availabilityActionLabel(Text("Try Again")) }
                .farrierFlowStandardPrimaryAction()
                .accessibilityIdentifier("summary-sharing-retry")
        case .reviewChoices:
            Button { dismiss() } label: { availabilityActionLabel(Text("Back to Preview")) }
                .farrierFlowStandardPrimaryAction()
        case .checking, .syncing, .backupUnavailable, .serviceUnavailable, .ready:
            EmptyView()
        }
    }

    private func availabilityActionLabel(_ title: Text) -> some View {
        title
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }

    @ViewBuilder private var reviewActions: some View {
        if !model.published, availability == .ready {
            VStack(spacing: 6) {
                if model.needsReview {
                    Button("Back to Preview") { dismiss() }
                } else {
                    Button { attempt += 1 } label: {
                        HStack {
                            if model.isPublishing { ProgressView().tint(.white) }
                            Text(model.isPublishing ? "Publishing…" : attempt > 0 ? "Retry" : "Publish")
                        }
                        .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .controlSize(.regular)
                    .disabled(model.busy)
                    .accessibilityIdentifier("summary-publish-confirm")
                }
            }
            .farrierFlowPrimaryAction()
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func includedContent(for horse: ClientVisitSummarySource.Horse) -> some View {
        let included = contentItems(for: horse)
        return VStack(alignment: .leading, spacing: 6) {
            Text(horse.name).font(Typography.recordTitle)
            VStack(alignment: .leading, spacing: 4) {
                if !included.isEmpty { Text(included.formatted(.list(type: .and, width: .short))) }
                if request.selection.includesNextAppointment, let next = horse.nextAppointment {
                    let timeZone = next.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? recordDates.timeZone
                    let date = recordDates.inTimeZone(timeZone).date(next.startDate)
                    Text("Follow-up on \(date)")
                }
            }.font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func contentItems(for horse: ClientVisitSummarySource.Horse) -> [String] {
        var items: [String] = []
        if !horse.wasServiced { items.append(String(localized: "Not serviced")) }
        items.append(contentsOf: horse.services)
        if request.selection.noteIDs.contains(horse.id) { items.append(String(localized: "Care note")) }
        let count = horse.photographs.filter { request.selection.photographIDs.contains($0.id) }.count
        if count == 1 { items.append(String(localized: "1 photo")) }
        if count > 1 { items.append(String(localized: "\(count) photos")) }
        return items
    }

    private func loadDestination() async {
        await model.load(request, in: context.container, backup: backup)
    }
}

struct SharingAvailabilityNotice: View {
    let availability: SharedVisitPublicationModel.Availability

    var body: some View {
        let (title, message, tone) = Self.content(for: availability)
        StatusNotice(title: Text(title), message: Text(message), tone: tone)
            .accessibilityIdentifier("summary-sharing-status")
    }

    static func content(for availability: SharedVisitPublicationModel.Availability)
        -> (title: LocalizedStringResource, message: LocalizedStringResource, tone: StatusTone) {
        switch availability {
        case .backupUnavailable:
            ("Publishing unavailable", "Backup & Sync is unavailable. Your records remain on this iPhone.", .warning)
        case .setupRequired:
            ("Backup & Sync is off", "Set up Backup & Sync to publish summaries privately.", .information)
        case .syncing:
            ("Syncing records…", "You can publish when Backup & Sync is up to date.", .information)
        case .backupAttention:
            ("Backup & Sync needs attention", "Open Backup & Sync to review the sync status.", .warning)
        case .serviceUnavailable:
            ("Publishing unavailable", "Client Sharing isn’t available right now. You can still share the PDF.", .warning)
        case .clientDisconnected:
            ("Client not connected", "Invite this client from Client Sharing before publishing.", .information)
        case .invitationPending:
            ("Invitation Pending", "This client needs to accept your invitation before you can publish.", .information)
        case .horsesNotShared:
            ("Horse access required", "Publishing requires the client to have access to every selected horse.", .information)
        case .connectionNeedsReview:
            ("Review Client Sharing", "More than one connection matches this summary. Review the client’s access before publishing.", .warning)
        case .reviewChoices:
            ("Review Choices", "The visit or client changed. Review your choices before publishing again.", .warning)
        case .retry:
            ("Couldn’t check sharing", "Check your connection and try again.", .warning)
        case .checking, .ready:
            ("Client Sharing", "Publish this summary to the client’s library.", .information)
        }
    }
}
