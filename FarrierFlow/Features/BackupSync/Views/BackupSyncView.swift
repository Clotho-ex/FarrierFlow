import AuthenticationServices
import StoreKit
import SwiftData
import SwiftUI

private enum BackupSyncLayout {
    static let subtitleGap: CGFloat = 2
    static let rowGap: CGFloat = 8
    static let contentGap: CGFloat = 12
    static let sectionGap: CGFloat = 28
    static let cardInset = SpacingTokens.related
    static let cardRadius: CGFloat = 24
    static let symbolSide: CGFloat = 24
    static let symbolFont: Font = .system(size: 19, weight: .semibold)
    static let backupRowInsets = EdgeInsets(top: SpacingTokens.tight, leading: cardInset,
                                           bottom: SpacingTokens.tight, trailing: cardInset)
    static let statusRowInsets = EdgeInsets(top: cardInset, leading: cardInset,
                                           bottom: SpacingTokens.tight, trailing: cardInset)
    static let actionRowInsets = EdgeInsets(top: SpacingTokens.tight, leading: cardInset,
                                           bottom: cardInset, trailing: cardInset)
    static let helpRowInsets = EdgeInsets(top: SpacingTokens.tight, leading: SpacingTokens.standard,
                                         bottom: SpacingTokens.tight, trailing: SpacingTokens.standard)
}

enum BackupSyncRoute: Hashable { case account }

struct BackupSyncSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    var body: some View {
        NavigationStack {
            BackupSyncView()
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .farrierFlowToolbarAction()
                    }
                }
                .navigationDestination(for: InvoiceHistoryRoute.self) { route in
                    switch route {
                    case .list: InvoiceHistoryView(container: context.container)
                    case .detail(let identity): InvoiceHistoryDetailView(identity: identity, container: context.container)
                    }
                }
        }
    }
}

struct BackupSyncView: View {
    @Environment(\.backupSync) private var model
    @Environment(\.businessWorkspace) private var workspace
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var confirmsSignOut = false
    @State private var confirmsInvoicingTakeover = false
    @State private var confirmsCloudDeletion = false
    @State private var confirmsSeparateBusiness = false
    @State private var separateBusinessFailed = false
    @State private var showsPreviousBusinesses = false
    @State private var authorizesCloudDeletion = false
    @State private var localHistoryCount = 0
    @State private var historyUnavailable = false
    @State private var showsHistory = false
    @State private var showsReview = false
    @State private var pushesReview = false

    var body: some View {
        Form {
            if let model, let deletion = model.deletion, deletion.isFenced {
                deletionSection(model, deletion: deletion)
            } else if let model, model.accountState == .connected {
                protectionSection(model)
            } else {
                Section {
                    VStack(alignment: .leading, spacing: SpacingTokens.standard) {
                        if model?.isAvailable == true {
                            Text(BackupSyncCopy.benefits)
                                .accessibilityIdentifier("backup-sync-benefits")
                        } else {
                            Label("Backup & Sync Unavailable", systemImage: "exclamationmark.circle")
                                .font(.headline)
                                .accessibilityAddTraits(.isHeader)
                            Text(BackupSyncCopy.unavailable)
                                .foregroundStyle(ColorTokens.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("backup-sync-unavailable")
                        }
                        if let model, model.isAvailable {
                            signInAction(for: model)
                            if let message = accountMessage(model.accountState) {
                                BackupStatusPill(title: message, tone: .warning)
                            }
                            if model.accountState == .signedOutWithUnconfirmedRevocation {
                                Button(BackupSyncCopy.signOut) { Task { await model.signOut() } }
                            }
                        }
                        Button {
                            Task { await model?.continueLocally(); dismiss() }
                        } label: {
                            Text(BackupSyncCopy.continueLocally)
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .farrierFlowStandardPrimaryActionLabel()
                        }
                        .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
                        .disabled(model?.isBusy == true)
                        .accessibilityIdentifier("backup-sync-continue-local")
                    }
                    .listRowBackground(ColorTokens.surface)
                } header: {
                    zoneHeading(BackupSyncCopy.backupZone, identifier: "backup-sync-backup-heading")
                }
            }

            if workspace?.archives.isEmpty == false {
                Section {
                    Button { showsPreviousBusinesses = true } label: {
                        Label("Previous Businesses", systemImage: "archivebox")
                    }
                    .accessibilityIdentifier("backup-sync-previous-businesses")
                }
                .listRowBackground(ColorTokens.surface)
            }
            if localHistoryCount > 0 || historyUnavailable {
                Section {
                    Group {
                        if #available(iOS 26, *) {
                            RecordNavigationLink(value: InvoiceHistoryRoute.list) { Text(InvoiceHistoryCopy.title) }
                        } else {
                            Button { showsHistory = true } label: { Text(InvoiceHistoryCopy.title) }
                        }
                    }
                        .accessibilityIdentifier("backup-sync-local-history")
                    if historyUnavailable {
                        BackupStatusPill(title: BackupSyncCopy.needsReview, tone: .warning)
                        Text(InvoiceHistoryCopy.failure)
                    } else {
                        LabeledContent {
                            BackupStatusPill(title: InvoiceHistoryCopy.notProtected, tone: .warning)
                        } label: {
                            Text(InvoiceHistoryCopy.localOnly)
                            Text(localHistoryCount, format: .number)
                                .rollingStateText(value: localHistoryCount)
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                    }
                } header: {
                    zoneHeading(BackupSyncCopy.attentionZone, identifier: "backup-sync-history-heading")
                }
            }
            if let model, model.accountState == .connected, model.deletion?.isFenced != true {
                accountSection(model)
                if model.deletionAvailable {
                    dangerSection(model)
                }
            }
            Section {
                helpLinks
            } header: {
                zoneHeading(BackupSyncCopy.helpZone, identifier: "backup-sync-help-heading")
            }
            .listRowBackground(ColorTokens.surface)
        }
        .listSectionSpacing(.custom(BackupSyncLayout.sectionGap))
        .farrierFlowScrollBackground()
        .navigationTitle(BackupSyncCopy.title)
        .sheet(isPresented: $showsHistory) {
            InvoiceHistorySheet(container: context.container).dynamicTypeSize(dynamicTypeSize)
        }
        .sheet(isPresented: $showsReview) {
            SyncConflictReviewSheet(container: context.container).dynamicTypeSize(dynamicTypeSize)
        }
        .sheet(isPresented: $showsPreviousBusinesses) {
            if let workspace { PreviousBusinessesSheet(workspace: workspace).dynamicTypeSize(dynamicTypeSize) }
        }
        .toolbarTitleDisplayMode(.inline)
        .toolbarVisibility(.hidden, for: .tabBar)
        .navigationDestination(isPresented: $pushesReview) {
            SyncConflictReviewView(container: context.container)
        }
        .alert(BackupSyncCopy.signOutQuestion, isPresented: $confirmsSignOut) {
                Button(BackupSyncCopy.signOut, role: .destructive) { Task { await model?.signOut() } }
                Button("Cancel", role: .cancel) {}
            } message: { Text(BackupSyncCopy.signOutExplanation) }
        .alert(BackupSyncCopy.takeOverInvoicing, isPresented: $confirmsInvoicingTakeover) {
                Button("Switch", role: .destructive) { model?.runtime?.requestInvoicingTakeover() }
                Button("Cancel", role: .cancel) {}
            } message: { Text(BackupSyncCopy.takeOverConfirmation) }
        .alert(BackupSyncCopy.deleteCloudQuestion, isPresented: $confirmsCloudDeletion) {
                Button("Delete", role: .destructive) {
                    Task { if await model?.beginCloudDeletion() == true { authorizesCloudDeletion = true } }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text(BackupSyncCopy.deletionConfirmation) }
        .alert("Start a New Business?", isPresented: $confirmsSeparateBusiness) {
            Button("Start New Business") {
                guard let model, let workspace else { return }
                do {
                    try workspace.startSeparateBusiness(backup: model)
                    ActionCompletionFeedback.play()
                } catch {
                    separateBusinessFailed = true
                }
            }
            Button("Cancel", role: .cancel) { }
        } message: {
            Text("Your new business starts empty. Find the previous business and its photos on this iPhone under Previous Businesses.")
        }
        .alert("Couldn’t Start New Business", isPresented: $separateBusinessFailed) {
            Button("OK", role: .cancel) { }
        } message: {
            Text("Your previous business is still on this iPhone. Try again.")
        }
        .tint(.primary)
        .sheet(isPresented: $authorizesCloudDeletion, onDismiss: {
            if model?.deletion?.state == .awaitingApple || model?.deletion?.isFenced == false {
                Task { await model?.cancelCloudDeletion() }
            }
        }) {
            CloudDeletionAuthorizationSheet()
                .environment(\.dynamicTypeSize, dynamicTypeSize)
        }
        .alert(item: Binding(get: { model?.alert }, set: { model?.alert = $0 })) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
        .task {
            refreshHistory()
            guard let model, model.accountState == .connected,
                  model.deletion?.isFenced != true, let runtime = model.runtime else { return }
            do {
                try runtime.refreshStatus()
            } catch SyncJournalStoreError.cloudAccountDeleted {
                // The saved deletion can be visible before the in-memory account state catches up.
                return
            } catch {
                model.alert = FeatureAlert(title: BackupSyncCopy.statusFailureTitle, message: BackupSyncCopy.statusFailure)
            }
        }
        .onChange(of: model?.runtime?.recordsVersion) { refreshHistory() }
    }

    private func signInAction(for model: BackupSyncModel) -> some View {
        FarrierFlowAppleSignInAction(
            isBusy: model.isBusy,
            signInID: "backup-sync-sign-in",
            progressID: "backup-sync-signing-in"
        ) { request in
            model.prepareAppleSignIn()?.configure(request)
        } onCompletion: { result in
            switch result {
            case .success(let authorization):
                guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                      let token = credential.identityToken else { model.nativeSignInFailed(); return }
                Task { await model.completeAppleSignIn(identityToken: token) }
            case .failure(let error):
                if let appleError = error as? ASAuthorizationError, appleError.code == .canceled {
                    model.cancelAppleSignIn()
                } else { model.nativeSignInFailed() }
            }
        }
    }

    private func refreshHistory() {
        do {
            localHistoryCount = try InvoiceHistoryArchiveReader(container: context.container).invoiceCount()
            historyUnavailable = false
        } catch { historyUnavailable = true }
    }

    private func zoneHeading(_ title: LocalizedStringResource, identifier: String) -> some View {
        Text(title)
            .recordSectionHeading()
            .accessibilityIdentifier(identifier)
    }

    private func actionLabel(_ title: LocalizedStringResource, symbol: String) -> some View {
        Group {
            if dynamicTypeSize.isAccessibilitySize {
                Text(title)
            } else {
                Label { Text(title) } icon: { Image(systemName: symbol) }
            }
        }
        .lineLimit(nil)
        .multilineTextAlignment(.center)
        .fixedSize(horizontal: false, vertical: true)
        .frame(maxWidth: .infinity)
    }

    private func rowActionLabel(_ title: LocalizedStringResource, symbol: String) -> some View {
        HStack(spacing: BackupSyncLayout.rowGap) {
            Image(systemName: symbol)
                .font(BackupSyncLayout.symbolFont)
                .frame(width: BackupSyncLayout.symbolSide, height: BackupSyncLayout.symbolSide)
                .accessibilityHidden(true)
            Text(title)
                .lineLimit(nil)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private func dangerSection(_ model: BackupSyncModel) -> some View {
        Section {
            VStack {
                Button(role: .destructive) { confirmsCloudDeletion = true } label: {
                    borderedActionLabel(BackupSyncCopy.deleteCloudAccount, systemImage: "trash")
                }
                .buttonStyle(BackupSyncDestructiveButtonStyle())
                .disabled(model.isBusy)
                .accessibilityIdentifier("backup-sync-delete")
            }
            .backupSyncCard(fill: ColorTokens.BackupSync.dangerFill)
        } header: {
            zoneHeading(BackupSyncCopy.dangerZone, identifier: "backup-sync-danger-heading")
        } footer: {
            Text(BackupSyncCopy.deleteHint)
                .accessibilityIdentifier("backup-sync-delete-hint")
        }
    }

    @ViewBuilder
    private var helpLinks: some View {
        let faqURL = URL(string: "https://farrierflow.vercel.app/support/#backup-sync")
        let privacyURL = URL(string: "https://farrierflow.vercel.app/privacy/")
        if let faqURL {
            helpLink(BackupSyncCopy.faq, to: faqURL)
                .accessibilityIdentifier("backup-sync-faq")
        }
        if let privacyURL {
            helpLink("Privacy Policy", to: privacyURL)
                .accessibilityIdentifier("backup-sync-privacy")
        }
    }

    private func helpLink(_ title: LocalizedStringResource, to url: URL) -> some View {
        Link(destination: url) {
            ExternalLinkLabel { Text(title).foregroundStyle(ColorTokens.brandActionText) }
                .frame(minHeight: SpacingTokens.minimumTouchTarget)
                .contentShape(Rectangle())
        }
        .listRowInsets(BackupSyncLayout.helpRowInsets)
    }

    private func accountSection(_ model: BackupSyncModel) -> some View {
        Section {
            VStack(alignment: .leading, spacing: SpacingTokens.compact) {
                if let runtime = model.runtime, runtime.invoicingGeneration > 0, runtime.invoicingDeviceID != nil {
                    BackupDeviceRow(isThisIPhone: runtime.isInvoicingPhone)
                    if !runtime.isInvoicingPhone {
                        Button { confirmsInvoicingTakeover = true } label: {
                            rowActionLabel(BackupSyncCopy.takeOverInvoicing, symbol: "iphone.gen3")
                        }
                        .tint(ColorTokens.brandActionText)
                        .disabled(!runtime.canTakeOverInvoicing || model.isBusy)
                        .accessibilityIdentifier("backup-sync-invoicing-takeover")
                    }
                    BackupSyncCardDivider()
                }
                Button(role: .destructive) { confirmsSignOut = true } label: {
                    borderedActionLabel(
                        BackupSyncCopy.signOut,
                        systemImage: "rectangle.portrait.and.arrow.right"
                    )
                }
                .buttonStyle(BackupSyncDestructiveButtonStyle())
                .disabled(model.isBusy)
                .accessibilityIdentifier("backup-sync-sign-out")
            }
            .backupSyncCard()
        } header: {
            zoneHeading(BackupSyncCopy.accountZone, identifier: "backup-sync-account-heading")
        }
    }

    private func deletionSection(_ model: BackupSyncModel, deletion: CloudDeletionController) -> some View {
        let notice = deletionNotice(deletion.state)
        let isComplete = deletion.state == .complete
        return Group {
            Section {
                VStack(spacing: SpacingTokens.related) {
                    StatusNotice(title: Text(notice.title), message: Text(notice.message), tone: notice.tone)
                        .accessibilityIdentifier("backup-sync-deletion-state")
                    if isComplete, deletion.accountNeedingSessionCleanup != nil {
                        deletionCheckButton(model, title: BackupSyncCopy.finishDeletionCleanup,
                                            identifier: "backup-sync-deletion-finish-cleanup")
                    } else if deletion.state == .pending || deletion.state == .unconfirmed || deletion.state == .localOnly {
                        deletionCheckButton(model, title: BackupSyncCopy.checkDeletion,
                                            identifier: "backup-sync-deletion-check")
                    }
                }
                .listRowBackground(Color.clear)
                .listRowSeparator(.hidden)
            } header: {
                zoneHeading(isComplete ? BackupSyncCopy.backupZone : BackupSyncCopy.deleteCloudAccount,
                            identifier: isComplete ? "backup-sync-backup-heading" : "backup-sync-deletion-heading")
            }

            if workspace != nil, deletion.canStartSeparateBusiness {
                Section {
                    Button { confirmsSeparateBusiness = true } label: {
                        Text("Start New Business")
                            .farrierFlowStandardPrimaryActionLabel()
                    }
                    .farrierFlowStandardPrimaryAction()
                    .disabled(model.isBusy || workspace?.isImporting == true)
                    .accessibilityIdentifier("backup-sync-start-new-business")
                    Text("Set up a separate business and sign in again. You can browse and export your previous records offline.")
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .listRowBackground(ColorTokens.surface)
            }

            if model.deletionAvailable, deletion.intent?.phase == .sent || deletion.intent?.phase == .prepared {
                Section {
                    Button {
                        Task { if await model.beginCloudDeletion() { authorizesCloudDeletion = true } }
                    } label: {
                        rowActionLabel(BackupSyncCopy.retryDeletion, symbol: "arrow.clockwise")
                    }
                    .disabled(model.isBusy)
                    .accessibilityIdentifier("backup-sync-deletion-retry")
                    if deletion.intent?.phase == .prepared {
                        Button { Task { await model.cancelCloudDeletion() } } label: {
                            rowActionLabel(BackupSyncCopy.cancelDeletion, symbol: "xmark")
                        }
                        .disabled(model.isBusy)
                    }
                }
                .listRowBackground(ColorTokens.surface)
            }
            if isComplete, let url = URL(string: "https://support.apple.com/102571") {
                Section {
                    Link(destination: url) { Text(BackupSyncCopy.deletionAppleHelp) }
                        .accessibilityIdentifier("backup-sync-deletion-apple-help")
                    Text(BackupSyncCopy.deletionAppleHelpExplanation)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                .listRowBackground(ColorTokens.surface)
            }
        }
    }

    private func deletionCheckButton(_ model: BackupSyncModel, title: LocalizedStringResource,
                                     identifier: String) -> some View {
        Button { Task { await model.refreshCloudDeletion() } } label: {
            actionLabel(title, symbol: "arrow.clockwise")
                .farrierFlowStandardPrimaryActionLabel()
        }
        .farrierFlowStandardPrimaryAction()
        .disabled(model.isBusy)
        .accessibilityIdentifier(identifier)
    }

    private func deletionNotice(
        _ state: CloudDeletionRunState
    ) -> (title: LocalizedStringResource, message: LocalizedStringResource, tone: StatusTone) {
        switch state {
        case .complete: (BackupSyncCopy.deletionComplete, BackupSyncCopy.deletionLocalOnly, .success)
        case .pending: (BackupSyncCopy.deletionPendingTitle, BackupSyncCopy.deletionPending, .information)
        case .submitting: (BackupSyncCopy.deletionSubmitting, BackupSyncCopy.deletionPending, .information)
        case .awaitingApple: (BackupSyncCopy.deletionAwaitingAppleTitle, BackupSyncCopy.deletionAwaitingApple, .warning)
        case .unconfirmed, .localOnly: (BackupSyncCopy.deletionFailureTitle, BackupSyncCopy.deletionFailure, .warning)
        }
    }

    private func protectionSection(_ model: BackupSyncModel) -> some View {
        let status = model.protectionStatus
        let needsReview = (status?.conflictCount ?? 0) > 0
        let runtimeState = model.runtime?.state ?? .pending
        let state: BackupSyncRunState = needsReview && runtimeState.failure == nil ? .needsReview : runtimeState
        return Section {
            BackupSummaryStatusRow(
                title: statusMessage(state),
                tone: statusTone(state),
                systemImage: statusSystemImage(state),
                lastSuccessfulSync: status?.lastRecordSync,
                failureMessage: state.failure.map(BackupSyncCopy.failureMessage)
            )
            .accessibilityIdentifier("backup-sync-status")
            .listRowInsets(BackupSyncLayout.statusRowInsets)
            .listRowSeparator(status == nil ? .hidden : .automatic, edges: .bottom)
            if let status {
                if status.pendingBillingHoldCount > 0 {
                    billingSafeguardRow(count: status.pendingBillingHoldCount, showsStatus: state != .needsReview)
                        .listRowInsets(BackupSyncLayout.backupRowInsets)
                }
                BackupProtectionDetails(status: status)
                    .listRowInsets(BackupSyncLayout.backupRowInsets)
                    .listRowSeparator(needsReview ? .automatic : .hidden, edges: .bottom)
            }
            if needsReview {
                reviewChangesAction
            } else {
                Button { Task { await model.retry() } } label: {
                    syncActionLabel(state)
                }
                .farrierFlowBorderedAction()
                .disabled(model.runtime?.state == .syncingRecords || model.runtime?.state == .syncingPhotos)
                .accessibilityIdentifier("backup-sync-retry")
                .listRowInsets(BackupSyncLayout.actionRowInsets)
                .listRowSeparator(.hidden, edges: .top)
            }
        } header: {
            zoneHeading(BackupSyncCopy.backupZone, identifier: "backup-sync-backup-heading")
        } footer: {
            Text(BackupSyncCopy.protectionExplanation)
                .accessibilityIdentifier("backup-sync-protection-explanation")
        }
        .listRowBackground(ColorTokens.surface)
    }

    private func billingSafeguardRow(count: Int, showsStatus: Bool) -> some View {
        LabeledContent {
            if showsStatus {
                BackupStatusPill(title: BackupSyncCopy.needsReview, tone: .warning)
            } else {
                billingSafeguardCount(count)
            }
        } label: {
            Text(BackupSyncCopy.pendingBillingHold)
            if showsStatus {
                billingSafeguardCount(count)
            }
        }
    }

    private func billingSafeguardCount(_ count: Int) -> some View {
        Text(count, format: .number)
            .rollingStateText(value: count)
            .foregroundStyle(ColorTokens.textSecondary)
    }

    private var reviewChangesAction: some View {
        Button {
            if #available(iOS 26, *) { pushesReview = true }
            else { showsReview = true }
        } label: {
            reviewChangesLabel
        }
        .farrierFlowStandardPrimaryAction()
        .listRowInsets(BackupSyncLayout.actionRowInsets)
        .accessibilityIdentifier("backup-sync-review")
    }

    private var reviewChangesLabel: some View {
        Text(BackupSyncCopy.reviewTitle)
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }

    private func syncActionLabel(_ state: BackupSyncRunState) -> some View {
        borderedActionLabel(
            state.failure != nil ? BackupSyncCopy.tryAgain : BackupSyncCopy.syncNow,
            systemImage: "arrow.triangle.2.circlepath",
            isProgressing: state == .syncingRecords || state == .syncingPhotos
        )
    }

    private func borderedActionLabel(
        _ title: LocalizedStringResource,
        systemImage: String,
        isProgressing: Bool = false
    ) -> some View {
        HStack(spacing: BackupSyncLayout.rowGap) {
            if isProgressing {
                ProgressView()
                    .controlSize(.small)
                    .frame(width: BackupSyncLayout.symbolSide, height: BackupSyncLayout.symbolSide)
                    .accessibilityHidden(true)
            } else if !dynamicTypeSize.isAccessibilitySize {
                Image(systemName: systemImage)
                    .font(BackupSyncLayout.symbolFont)
                    .frame(width: BackupSyncLayout.symbolSide, height: BackupSyncLayout.symbolSide)
                    .accessibilityHidden(true)
            }
            Text(title)
                .font(.body.weight(.semibold))
                .lineLimit(nil)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .farrierFlowStandardPrimaryActionLabel()
    }

    private func statusSystemImage(_ state: BackupSyncRunState) -> String {
        switch state {
        case .upToDate:
            "checkmark.icloud"
        case .syncingRecords, .syncingPhotos:
            "arrow.triangle.2.circlepath"
        default:
            statusTone(state).systemImage
        }
    }

    private func statusTone(_ state: BackupSyncRunState) -> StatusTone {
        switch state {
        case .upToDate:
            .success
        case .syncingRecords, .syncingPhotos, .pending:
            .active
        case .waitingForConnection, .localOnly:
            .neutral
        case .waitingForSavedChanges, .needsReview, .missingPhotos, .updateRequired:
            .warning
        case .failed:
            .destructive
        }
    }

    private func statusMessage(_ state: BackupSyncRunState) -> LocalizedStringResource {
        switch state {
        case .localOnly: BackupSyncCopy.localOnly
        case .pending: BackupSyncCopy.pending
        case .syncingRecords: BackupSyncCopy.syncingRecords
        case .syncingPhotos: BackupSyncCopy.syncingPhotos
        case .upToDate: localHistoryCount > 0 || historyUnavailable ? BackupSyncCopy.activeProtected : BackupSyncCopy.protected
        case .waitingForConnection: BackupSyncCopy.offline
        case .waitingForSavedChanges: BackupSyncCopy.saveDraft
        case .needsReview: BackupSyncCopy.needsReview
        case .missingPhotos: BackupSyncCopy.missingPhotos
        case .updateRequired: BackupSyncCopy.updateRequired
        case .failed: BackupSyncCopy.syncFailed
        }
    }

    private func accountMessage(_ state: CloudAccountSessionState) -> LocalizedStringResource? {
        switch state {
        case .waitingForConnection: BackupSyncCopy.offline
        case .needsMatchingAccount: BackupSyncCopy.matchingAccount
        case .failed: BackupSyncCopy.signInFailure
        case .signedOutWithUnconfirmedRevocation: BackupSyncCopy.unconfirmedSignOut
        case .localOnly, .working, .connected: nil
        }
    }
}

private struct BackupStatusPill: View {
    private static let minimumWidth: CGFloat = 112

    let title: LocalizedStringResource
    let tone: StatusTone
    let systemImage: String?
    var identifier: String?

    init(
        title: LocalizedStringResource,
        tone: StatusTone,
        systemImage: String? = nil,
        identifier: String? = nil
    ) {
        self.title = title
        self.tone = tone
        self.systemImage = systemImage
        self.identifier = identifier
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.tight) {
            Image(systemName: systemImage ?? tone.systemImage)
                .font(BackupSyncLayout.symbolFont)
                .foregroundStyle(tone.emphasis)
                .frame(width: BackupSyncLayout.symbolSide, height: BackupSyncLayout.symbolSide)
                .accessibilityHidden(true)
            if let identifier {
                Text(title)
                    .rollingStateText(value: String(localized: title))
                    .accessibilityIdentifier(identifier)
            } else {
                Text(title)
                    .rollingStateText(value: String(localized: title))
            }
        }
        .font(.caption2.weight(.semibold))
        .monospacedDigit()
        .foregroundStyle(ColorTokens.textPrimary)
        .lineLimit(nil)
        .multilineTextAlignment(.leading)
        .fixedSize(horizontal: false, vertical: true)
        .padding(.horizontal, SpacingTokens.compact)
        .padding(.vertical, SpacingTokens.tight)
        .frame(minWidth: Self.minimumWidth, minHeight: 28, alignment: .leading)
        .background(tone.background, in: Capsule())
        .overlay {
            Capsule()
                .stroke(tone.emphasis.opacity(0.45), lineWidth: 0.5)
        }
    }
}

private struct BackupSummaryStatusRow: View {
    @Environment(\.recordDates) private var recordDates
    let title: LocalizedStringResource
    let tone: StatusTone
    let systemImage: String
    let lastSuccessfulSync: Date?
    let failureMessage: LocalizedStringResource?

    var body: some View {
        HStack(alignment: .top, spacing: BackupSyncLayout.rowGap) {
            Image(systemName: systemImage)
                .font(BackupSyncLayout.symbolFont)
                .symbolRenderingMode(.hierarchical)
                .foregroundStyle(tone.emphasis)
                .frame(width: BackupSyncLayout.symbolSide, height: BackupSyncLayout.symbolSide)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: BackupSyncLayout.subtitleGap) {
                ZStack(alignment: .topLeading) {
                    // Progress labels can wrap at large text sizes. Reserve
                    // their height so starting sync does not move its action.
                    Text(BackupSyncCopy.syncingRecords)
                        .hidden()
                        .accessibilityHidden(true)
                    Text(BackupSyncCopy.syncingPhotos)
                        .hidden()
                        .accessibilityHidden(true)
                    Text(title)
                        .rollingStateText(value: String(localized: title))
                }
                .font(.headline)
                .foregroundStyle(ColorTokens.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                if let failureMessage {
                    Text(failureMessage)
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Text(lastSuccessfulSync.map(lastSyncMessage) ?? BackupSyncCopy.noSyncYet)
                    .rollingStateText(value: lastSuccessfulSync)
                    .font(.subheadline)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .accessibilityElement(children: .combine)
    }

    private func lastSyncMessage(_ date: Date) -> LocalizedStringResource {
        let calendar = recordDates.calendar
        let time = recordDates.time(date)
        if calendar.isDate(date, inSameDayAs: recordDates.now) {
            return BackupSyncCopy.lastSyncToday(time)
        }
        if let yesterday = calendar.date(byAdding: .day, value: -1, to: recordDates.now),
           calendar.isDate(date, inSameDayAs: yesterday) {
            return BackupSyncCopy.lastSyncYesterday(time)
        }
        return BackupSyncCopy.lastSyncDate(recordDates.dateTime(date))
    }
}

private struct BackupDeviceRow: View {
    let isThisIPhone: Bool

    var body: some View {
        LabeledContent {
            Text(isThisIPhone ? BackupSyncCopy.invoicingHere : BackupSyncCopy.invoicingElsewhere)
                .rollingStateText(value: isThisIPhone)
                .foregroundStyle(ColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        } label: {
            Text(BackupSyncCopy.invoicingTitle)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, SpacingTokens.tight)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("backup-sync-invoicing-device")
    }
}

private struct BackupProtectionDetails: View {
    @Environment(\.locale) private var locale
    let status: SyncProtectionStatus

    private static let categories: [(kind: SyncRecordKind, title: LocalizedStringResource)] = [
        (.businessProfile, "Business Profile"), (.client, "Clients"), (.horse, "Horses"),
        (.barn, "Service Locations"), (.service, "Services"), (.appointment, "Appointments"),
        (.visit, "Visits"), (.invoice, "Invoices"), (.payment, "Payments")
    ]

    var body: some View {
        DisclosureGroup {
            VStack(alignment: .leading, spacing: BackupSyncLayout.rowGap) {
                ForEach(Self.categories, id: \.kind) { category in
                    if let count = status.recordCounts[category.kind], count.total > 0 {
                        countRow(category.title, protected: count.protected, total: count.total)
                            .accessibilityIdentifier("backup-detail-\(category.kind.rawValue)")
                    }
                }
                if status.photoCount > 0 {
                    countRow("Photos", protected: status.protectedPhotoCount, total: status.photoCount)
                        .accessibilityIdentifier("backup-detail-photograph")
                }
                if status.recordCount == 0 && status.photoCount == 0 {
                    Text("No business records on this iPhone yet.")
                        .font(.subheadline)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                if status.pendingRecordCount > 0 || status.pendingPhotoDeletionCount > 0 {
                    Text("Some changes are waiting to sync.")
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            }
            .padding(.vertical, SpacingTokens.tight)
        } label: {
            Label("What’s Backed Up", systemImage: "tray.full")
                .foregroundStyle(ColorTokens.textPrimary)
                .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
                .contentShape(.rect)
                .accessibilityIdentifier("backup-sync-protection-progress")
        }
        .tint(ColorTokens.brandActionText)
    }

    private func countRow(_ title: LocalizedStringResource, protected: Int, total: Int) -> some View {
        LabeledContent {
            Text(BackupSyncCopy.counts(protected: protected, total: total, locale: locale))
                .monospacedDigit()
        } label: {
            Text(title)
        }
        .font(.subheadline)
        .accessibilityElement(children: .combine)
    }
}

private struct BackupSyncCardDivider: View {
    var body: some View {
        Rectangle()
            .fill(ColorTokens.border)
            .frame(height: 0.5)
            .accessibilityHidden(true)
    }
}

private struct BackupSyncDestructiveButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        let pressed = isEnabled && configuration.isPressed
        let shape = Capsule(style: .continuous)
        return configuration.label
            .padding(.vertical, 7)
            .padding(.horizontal, SpacingTokens.related)
            .foregroundStyle(pressed ? Color.white : ColorTokens.BackupSync.dangerText)
            .background(pressed ? ColorTokens.BackupSync.dangerPressedFill : ColorTokens.BackupSync.controlFill, in: shape)
            .overlay {
                shape.strokeBorder(pressed ? ColorTokens.BackupSync.dangerPressedFill : ColorTokens.BackupSync.controlBorder)
                    .allowsHitTesting(false)
            }
            .contentShape(shape)
            .opacity(isEnabled ? 1 : 0.55)
    }
}

extension View {
    fileprivate func backupSyncCard(fill: Color = ColorTokens.surface) -> some View {
        padding(BackupSyncLayout.cardInset)
            .background(fill, in: .rect(cornerRadius: BackupSyncLayout.cardRadius))
            .listRowInsets(EdgeInsets())
            .listRowBackground(Color.clear)
    }

    fileprivate func backupSyncAppleAction() -> some View {
        frame(maxWidth: .infinity)
            .frame(height: 50)
            .clipShape(.capsule)
    }
}

private struct CloudDeletionAuthorizationSheet: View {
    @Environment(\.backupSync) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.colorScheme) private var colorScheme
    @State private var presentsManageSubscriptions = false
    @State private var confirmsSessionDeletion = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Text(BackupSyncCopy.deletionRetention)
                        .accessibilityIdentifier("backup-sync-deletion-retention")
                    Button(BackupSyncCopy.manageSubscription) { presentsManageSubscriptions = true }
                        .accessibilityIdentifier("backup-sync-deletion-subscriptions")
                }
                Section {
                    SignInWithAppleButton(.continue) { request in
                        model?.prepareCloudDeletion()?.configure(request)
                    } onCompletion: { result in
                        Task {
                            switch result {
                            case .success(let authorization):
                                guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                                      let token = credential.identityToken, let code = credential.authorizationCode else {
                                    model?.cloudDeletionFailed(); dismiss(); return
                                }
                                await model?.completeCloudDeletion(identityToken: token, authorizationCode: code)
                            case .failure(let error):
                                if let error = error as? ASAuthorizationError, error.code == .canceled {
                                    await model?.cancelCloudDeletion()
                                } else { model?.cloudDeletionFailed() }
                            }
                            dismiss()
                        }
                    }
                    .signInWithAppleButtonStyle(colorScheme == .dark ? .white : .black)
                    .backupSyncAppleAction()
                    .listRowBackground(Color.clear)
                    .disabled(model?.isBusy != false)
                    .accessibilityIdentifier("backup-sync-deletion-apple")
                } footer: { Text(BackupSyncCopy.deletionAppleExplanation) }
                Section {
                    Button(BackupSyncCopy.deletionUsingSession, role: .destructive) { confirmsSessionDeletion = true }
                        .disabled(model?.isBusy != false)
                        .accessibilityIdentifier("backup-sync-deletion-session")
                        .alert(BackupSyncCopy.deleteCloudQuestion, isPresented: $confirmsSessionDeletion) {
                                Button("Delete", role: .destructive) {
                                    Task { await model?.completeCloudDeletionWithoutApple(); dismiss() }
                                }
                                .accessibilityIdentifier("backup-sync-deletion-session-confirm")
                                Button("Cancel", role: .cancel) {}
                            } message: { Text(BackupSyncCopy.deletionSessionConfirmation) }
                    if let url = URL(string: "https://support.apple.com/102571") {
                        Link(destination: url) { Text(BackupSyncCopy.deletionAppleHelp) }
                    }
                } footer: { Text(BackupSyncCopy.deletionSessionExplanation) }
            }
            .farrierFlowScrollBackground()
            .navigationTitle(BackupSyncCopy.deleteCloudAccount)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { Task { await model?.cancelCloudDeletion(); dismiss() } }
                        .disabled(model?.isBusy == true)
                }
            }
        }
        .interactiveDismissDisabled(model?.isBusy == true)
        .manageSubscriptionsSheet(isPresented: $presentsManageSubscriptions)
    }
}

enum BackupSyncCopy {
    static let backupZone = LocalizedStringResource("backupSync.zone.backup", defaultValue: "Backup")
    static let accountZone = LocalizedStringResource("backupSync.zone.account", defaultValue: "Account & Devices")
    static let dangerZone = LocalizedStringResource("backupSync.zone.danger", defaultValue: "Danger Zone")
    static let helpZone = LocalizedStringResource("backupSync.zone.help", defaultValue: "Help")
    static let attentionZone = LocalizedStringResource("backupSync.zone.attention", defaultValue: "Needs Attention")
    static let deleteHint = LocalizedStringResource("backupSync.zone.deleteHint", defaultValue: "Deletes the cloud copy. Keeps records on this iPhone.")
    static let statusTitle = LocalizedStringResource("backupSync.statusTitle", defaultValue: "Status")
    static let noSyncYet = LocalizedStringResource("backupSync.noSyncYet", defaultValue: "No successful sync yet")
    static let faq = LocalizedStringResource("backupSync.faq", defaultValue: "Backup & Sync FAQ")
    static let syncFailed = LocalizedStringResource("backupSync.syncFailed", defaultValue: "Sync Failed")

    static func failureMessage(_ failure: BackupSyncFailure) -> LocalizedStringResource {
        switch failure {
        case .accountAccess:
            "The backup service couldn’t verify your access. Try again."
        case .differentAccount:
            "This backup belongs to a different account. Sign in with the account that set it up."
        case .cloudResponse:
            "FarrierFlow couldn’t verify the backup service’s response. Try again."
        case .cloudRejected:
            "The backup service rejected the request. Try again. If it keeps failing, open Help below."
        case .cloudUnavailable:
            "The backup service is temporarily unavailable. Try again in a few minutes."
        case .recordValidation:
            "FarrierFlow couldn’t verify some records. Open Help below if the problem continues."
        case .unreadableData:
            "FarrierFlow couldn’t read the data needed for backup. Open Help below if the problem continues."
        case .localStatus:
            "FarrierFlow couldn’t read the local backup status. Try again."
        case .deviceLocked:
            "Unlock this iPhone so FarrierFlow can access your photos, then try again."
        case .storageFull:
            "There isn’t enough space on this iPhone to sync photos. Free some space and try again."
        case .timedOut:
            "The backup request timed out. Try again when your connection is stable."
        case .secureConnection:
            "FarrierFlow couldn’t connect securely to the backup service. Try again on another network."
        case .records:
            "FarrierFlow couldn’t finish syncing records. Try again."
        case .photos:
            "FarrierFlow couldn’t finish syncing photos. Try again."
        case .invoicing:
            "FarrierFlow couldn’t confirm which iPhone can create invoices. Try again."
        }
    }
    static let relatedChangesTitle = LocalizedStringResource("backupSync.review.relatedChanges.title", defaultValue: "Related Records")
    static let relatedChangesExplanation = LocalizedStringResource("backupSync.review.relatedChanges.explanation", defaultValue: "Keeping an iPhone version can also keep the location of a linked appointment or horse.")
    static let invoiceRecoveryTitle = LocalizedStringResource("backupSync.recovery.title", defaultValue: "Review Invoice History")
    static let invoiceRecoveryExplanation = LocalizedStringResource("backupSync.recovery.explanation", defaultValue: "Keep these invoices on this iPhone to continue syncing.")
    static let invoiceRecoveryContinue = LocalizedStringResource("backupSync.recovery.continue", defaultValue: "Keep History & Continue")
    static let invoiceRecoveryConfirmation = LocalizedStringResource("backupSync.recovery.confirmation", defaultValue: "The listed invoices stay on this iPhone only, with their original numbers and payments.")
    static let invoiceRecoveryFailure = LocalizedStringResource("backupSync.recovery.failure", defaultValue: "Recovery could not be confirmed. Your original invoices and pending changes are kept. Save any open edits, reconnect and review again. Different currencies or incompatible histories cannot be merged.")
    static let loadingReview = LocalizedStringResource("backupSync.recovery.loading", defaultValue: "Loading cloud history…")
    static let keepLocalSettings = LocalizedStringResource("backupSync.recovery.keepLocalSettings", defaultValue: "Keep iPhone Settings")
    static let useCloudSettings = LocalizedStringResource("backupSync.recovery.useCloudSettings", defaultValue: "Use Cloud Settings")
    static let recoverySettings = LocalizedStringResource("backupSync.recovery.settings", defaultValue: "Business Settings")
    static let recoveryNumbering = LocalizedStringResource("backupSync.recovery.numbering", defaultValue: "Original invoice numbers and payments stay unchanged.")
    static let pendingBillingHold = LocalizedStringResource("backupSync.recovery.pendingHold", defaultValue: "Billing safeguard awaiting sync")
    static let activeProtected = LocalizedStringResource("backupSync.activeProtected", defaultValue: "Current data is backed up")
    static let updateRequired = LocalizedStringResource("backupSync.updateRequired", defaultValue: "Update App to Sync")
    static let deleteCloudAccount = LocalizedStringResource("backupSync.deletion.title", defaultValue: "Delete Cloud Account")
    static let deleteCloudQuestion = LocalizedStringResource("backupSync.deletion.question", defaultValue: "Delete Cloud Account?")
    static let deletionConfirmation = LocalizedStringResource("backupSync.deletion.confirmation", defaultValue: "Deletes your cloud account and backups. Records on this iPhone stay.")
    static let deletionRetention = LocalizedStringResource("backupSync.deletion.retention", defaultValue: "Your records and photos stay on this iPhone. Apple billing continues unless you cancel your subscription.")
    static let manageSubscription = LocalizedStringResource("backupSync.deletion.subscriptions", defaultValue: "Manage Subscription")
    static let deletionUsingSession = LocalizedStringResource("backupSync.deletion.session", defaultValue: "Delete Using This Session")
    static let deletionSessionExplanation = LocalizedStringResource("backupSync.deletion.sessionExplanation", defaultValue: "If Apple verification is unavailable, use your current signed-in session. After deletion, remove FarrierFlow from Sign in with Apple if it is still listed.")
    static let deletionSessionConfirmation = LocalizedStringResource("backupSync.deletion.sessionConfirmation", defaultValue: "Permanently deletes your cloud account and backups. Local records and photos stay. Apple access may need manual removal.")
    static let deletionAppleHelp = LocalizedStringResource("backupSync.deletion.appleHelp", defaultValue: "Manage Apple Access")
    static let deletionAppleHelpExplanation = LocalizedStringResource("backupSync.deletion.appleHelpExplanation", defaultValue: "If FarrierFlow is still listed in Sign in with Apple, remove its access in Apple Account settings.")
    static let deletionAppleExplanation = LocalizedStringResource("backupSync.deletion.apple", defaultValue: "Confirm with the same Apple account.")
    static let deletionLocalOnly = LocalizedStringResource("backupSync.deletion.localOnly", defaultValue: "Your records and photos stay on this iPhone. Backup is off for this business.")
    static let deletionComplete = LocalizedStringResource("backupSync.deletion.complete", defaultValue: "Cloud Account Deleted")
    static let deletionPendingTitle = LocalizedStringResource("backupSync.deletion.pending.title", defaultValue: "Cloud Deletion in Progress")
    static let deletionPending = LocalizedStringResource("backupSync.deletion.pending", defaultValue: "Backup is paused. Your records and photos stay on this iPhone.")
    static let deletionSubmitting = LocalizedStringResource("backupSync.deletion.submitting", defaultValue: "Requesting cloud account deletion…")
    static let deletionAwaitingAppleTitle = LocalizedStringResource("backupSync.deletion.awaitingApple.title", defaultValue: "Confirm Deletion with Apple")
    static let deletionAwaitingApple = LocalizedStringResource("backupSync.deletion.awaitingApple", defaultValue: "Continue with Apple to delete your cloud account, or cancel to keep it.")
    static let checkDeletion = LocalizedStringResource("backupSync.deletion.check", defaultValue: "Check Deletion Progress")
    static let finishDeletionCleanup = LocalizedStringResource("backupSync.deletion.finishCleanup", defaultValue: "Finish Account Cleanup")
    static let retryDeletion = LocalizedStringResource("backupSync.deletion.retry", defaultValue: "Retry with Apple")
    static let cancelDeletion = LocalizedStringResource("backupSync.deletion.cancel", defaultValue: "Cancel Deletion")
    static let deletionFailureTitle = LocalizedStringResource("backupSync.deletion.failure.title", defaultValue: "Cloud Deletion Not Confirmed")
    static let deletionFailure = LocalizedStringResource("backupSync.deletion.failure", defaultValue: "Your records and photos stay on this iPhone. Check deletion progress to confirm whether the cloud account was removed.")
    static let invoicingTitle = LocalizedStringResource("backupSync.invoicing.title", defaultValue: "Invoicing iPhone")
    static let invoicingHere = LocalizedStringResource("backupSync.invoicing.here", defaultValue: "This iPhone")
    static let invoicingElsewhere = LocalizedStringResource("backupSync.invoicing.elsewhere", defaultValue: "Another iPhone")
    static let takeOverInvoicing = LocalizedStringResource("backupSync.invoicing.takeOver", defaultValue: "Make This My Invoicing iPhone")
    static let takeOverConfirmation = LocalizedStringResource("backupSync.invoicing.confirmation", defaultValue: "The other iPhone stops invoicing at its next sync. Offline invoice numbers stay.")
    static let continueLocally = LocalizedStringResource("backupSync.continueLocally", defaultValue: "Continue Without Signing In")
    static func counts(protected: Int, total: Int, locale: Locale) -> LocalizedStringResource {
        LocalizedStringResource("backupSync.counts", defaultValue: "\(protected.formatted(.number.locale(locale))) of \(total.formatted(.number.locale(locale)))")
    }
    static func lastSyncToday(_ time: String) -> LocalizedStringResource {
        LocalizedStringResource("backupSync.lastSync.today", defaultValue: "Last sync today at \(time)")
    }
    static func lastSyncYesterday(_ time: String) -> LocalizedStringResource {
        LocalizedStringResource("backupSync.lastSync.yesterday", defaultValue: "Last sync yesterday at \(time)")
    }
    static func lastSyncDate(_ dateAndTime: String) -> LocalizedStringResource {
        LocalizedStringResource("backupSync.lastSync.date", defaultValue: "Last sync \(dateAndTime)")
    }
    static let reviewTitle = LocalizedStringResource("backupSync.review.title", defaultValue: "Review Changes")
    static let reviewExplanation = LocalizedStringResource("backupSync.review.explanation", defaultValue: "Compare the iPhone and cloud versions, then choose which to keep for each record.")
    static let reviewConfirmation = LocalizedStringResource("backupSync.review.confirmation", defaultValue: "Applies the choices shown here. Existing invoice numbers stay the same.")
    static let relatedReview = LocalizedStringResource("backupSync.review.related", defaultValue: "Review overlapping business settings or invoice history before continuing sync.")
    static let reviewFailure = LocalizedStringResource("backupSync.review.failure", defaultValue: "Couldn’t load the changes to review.")
    static let noConflicts = LocalizedStringResource("backupSync.review.none", defaultValue: "There are no conflicting changes to review.")
    static let thisIPhone = LocalizedStringResource("backupSync.review.iPhone", defaultValue: "This iPhone")
    static let cloudVersion = LocalizedStringResource("backupSync.review.cloud", defaultValue: "Cloud")
    static let keepIPhone = LocalizedStringResource("backupSync.review.keepIPhone", defaultValue: "Keep iPhone Version")
    static let keepIPhoneVersions = LocalizedStringResource("backupSync.review.keepIPhoneVersions", defaultValue: "Keep iPhone Versions")
    static let keepIPhoneVersionsExplanation = LocalizedStringResource("backupSync.review.keepIPhoneVersions.explanation", defaultValue: "Keeps versions already on this iPhone and brings in records that are only in the backup.")
    static let useCloud = LocalizedStringResource("backupSync.review.useCloud", defaultValue: "Use Cloud Version")
    static let applyChoices = LocalizedStringResource("backupSync.review.apply", defaultValue: "Apply Choices")
    static let applyChoicesQuestion = LocalizedStringResource("backupSync.review.applyQuestion", defaultValue: "Apply These Choices?")
    static let loadingChanges = LocalizedStringResource("backupSync.review.loading", defaultValue: "Loading Changes…")
    static let noChoicesNeeded = LocalizedStringResource("backupSync.review.noChoicesNeeded", defaultValue: "No choices are needed. You can continue syncing.")
    static let continueSync = LocalizedStringResource("backupSync.review.continue", defaultValue: "Continue Sync")
    static let continueSyncQuestion = LocalizedStringResource("backupSync.review.continueQuestion", defaultValue: "Continue Sync?")
    static let continueSyncConfirmation = LocalizedStringResource("backupSync.review.continueConfirmation", defaultValue: "Applies the listed cloud changes before sync continues.")
    static let moreChanges = LocalizedStringResource("backupSync.review.moreChanges", defaultValue: "More Changes")
    static let versionDetails = LocalizedStringResource("backupSync.review.versionDetails", defaultValue: "Record Details")
    static let noIPhoneRecord = LocalizedStringResource("backupSync.review.noIPhoneRecord", defaultValue: "Not on this iPhone")
    static let cloudDeletionExplanation = LocalizedStringResource("backupSync.review.cloudDeletionExplanation", defaultValue: "The cloud backup no longer has this record. Accepting the deletion removes it from this iPhone.")
    static let removeCloudCopy = LocalizedStringResource("backupSync.review.removeCloudCopy", defaultValue: "Not on this iPhone. Applying this choice removes the cloud copy when sync runs.")
    static let removedFromCloud = LocalizedStringResource("backupSync.review.removedFromCloud", defaultValue: "Removed from the cloud backup")
    static let acceptCloudDeletion = LocalizedStringResource("backupSync.review.acceptCloudDeletion", defaultValue: "Accept Cloud Deletion")
    static let deletedInCloud = LocalizedStringResource("backupSync.review.deletedInCloud", defaultValue: "Will be removed from this iPhone")
    static let chooseForEveryRecord = LocalizedStringResource("backupSync.review.chooseForEveryRecord", defaultValue: "Choose a version for each record.")
    static let title = LocalizedStringResource("backupSync.title", defaultValue: "Backup & Sync")
    static let restoreBusiness = LocalizedStringResource("backupSync.restoreBusiness", defaultValue: "Restore My Business")
    static let benefitsTitle = LocalizedStringResource("backupSync.benefits.title", defaultValue: "Keep Your Business Safe")
    static let benefits = LocalizedStringResource("backupSync.benefits", defaultValue: "Back up your records and photos.")
    static let privacyTitle = LocalizedStringResource("backupSync.privacy.title", defaultValue: "Your Business Stays Yours")
    static let analytics = LocalizedStringResource("backupSync.analytics", defaultValue: "Anonymous app analytics and subscription processing are separate. Signing in does not send your business records to those services.")
    static let localOnly = LocalizedStringResource("backupSync.localOnly", defaultValue: "Backup Off")
    static let unavailable = LocalizedStringResource("backupSync.unavailable", defaultValue: "Your records remain on this iPhone.")
    static let protectionTitle = LocalizedStringResource("backupSync.protection.title", defaultValue: "Cloud Protection")
    static let lastRecordSync = LocalizedStringResource("backupSync.lastRecordSync", defaultValue: "Last successful sync")
    static let protectionExplanation = LocalizedStringResource(
        "backupSync.protection.explanation",
        defaultValue: "Protects your clients, horses, appointments, invoices, and photos so they can be recovered on another iPhone."
    )
    static let syncNow = LocalizedStringResource("backupSync.syncNow", defaultValue: "Sync Now")
    static let tryAgain = LocalizedStringResource("backupSync.tryAgain", defaultValue: "Try Again")
    static let pending = LocalizedStringResource("backupSync.pending", defaultValue: "Waiting to Sync")
    static let syncingRecords = LocalizedStringResource("backupSync.syncingRecords", defaultValue: "Syncing Records…")
    static let syncingPhotos = LocalizedStringResource("backupSync.syncingPhotos", defaultValue: "Syncing Photos…")
    static let protected = LocalizedStringResource("backupSync.protected", defaultValue: "Everything is backed up")
    static let offline = LocalizedStringResource("backupSync.offline", defaultValue: "Offline")
    static let saveDraft = LocalizedStringResource("backupSync.saveDraft", defaultValue: "Save or Cancel Open Edit")
    static let needsReview = LocalizedStringResource("backupSync.needsReview", defaultValue: "Review Needed")
    static let missingPhotos = LocalizedStringResource("backupSync.missingPhotos", defaultValue: "Photos Missing")
    static let statusFailureTitle = LocalizedStringResource("backupSync.statusFailure.title", defaultValue: "Couldn’t Check Backup")
    static let statusFailure = LocalizedStringResource("backupSync.statusFailure", defaultValue: "Backup could not finish. Your local records have been kept. Try syncing again.")
    static let matchingAccount = LocalizedStringResource("backupSync.matchingAccount", defaultValue: "These records belong to a different Apple account. Sign in with the account used to back up this business.")
    static let signInFailure = LocalizedStringResource("backupSync.signInFailure.message", defaultValue: "Your records are still on this iPhone. Try signing in again when you have an internet connection.")
    static let signOut = LocalizedStringResource("backupSync.signOut", defaultValue: "Sign Out")
    static let signOutQuestion = LocalizedStringResource("backupSync.signOut.question", defaultValue: "Stop syncing this iPhone?")
    static let signOutExplanation = LocalizedStringResource("backupSync.signOut.explanation", defaultValue: "Backup pauses on this iPhone. Your records and backups stay.")
    static let unconfirmedSignOut = LocalizedStringResource("backupSync.signOut.unconfirmed", defaultValue: "Sync has stopped, but sign-out could not be confirmed. Connect to the internet and retry signing out.")
}
