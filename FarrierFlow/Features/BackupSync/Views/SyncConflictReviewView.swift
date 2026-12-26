import SwiftData
import SwiftUI

// The legacy presentation shares the same review model and atomic save path.
struct SyncConflictReviewSheet: View {
    @Environment(\.dismiss) private var dismiss
    let container: ModelContainer
    var body: some View {
        NavigationStack {
            SyncConflictReviewView(container: container)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                            .farrierFlowToolbarAction()
                    }
                }
        }
    }
}

struct SyncConflictReviewView: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.backupSync) private var backupSync
    @Environment(\.locale) private var locale
    @Environment(\.dismiss) private var dismiss
    @State private var model: SyncConflictModel
    @State private var choices: [UUID: SyncConflictChoice] = [:]
    @State private var loadState: LoadState = .loading
    @State private var confirmsChoices = false
    @State private var showsInvoiceRecovery = false
    @State private var alert: FeatureAlert?
    @AccessibilityFocusState private var focusedChoice: UUID?

    private enum LoadState { case loading, loaded, failed }

    init(container: ModelContainer) {
        _model = State(initialValue: SyncConflictModel(container: container))
    }

    var body: some View {
        ScrollViewReader { scroll in
            reviewForm
                .alert(item: $alert) { recoveryAlert($0, scroll: scroll) }
        }
        .farrierFlowScreenBackground()
        .navigationTitle(BackupSyncCopy.reviewTitle)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsInvoiceRecovery) { SyncInvoiceRecoveryView() }
        .task { reload() }
        .alert(model.conflicts.isEmpty ? BackupSyncCopy.continueSyncQuestion : BackupSyncCopy.applyChoicesQuestion,
               isPresented: $confirmsChoices) {
            Button(model.conflicts.isEmpty ? "Continue" : "Apply", role: .destructive, action: apply)
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(model.conflicts.isEmpty ? BackupSyncCopy.continueSyncConfirmation : BackupSyncCopy.reviewConfirmation)
        }
    }

    private var reviewForm: some View {
        Form {
            switch loadState {
            case .loading:
                ProgressView(BackupSyncCopy.loadingChanges)
            case .failed:
                Section {
                    Text(BackupSyncCopy.reviewFailure)
                    Button { reload() } label: { actionLabel(Text("Retry")) }
                        .farrierFlowStandardPrimaryAction()
                }
                .listRowBackground(ColorTokens.recordSurface)
            case .loaded:
                reviewContents
            }
        }
        .farrierFlowScrollBackground()
        .listRowSeparatorTint(ColorTokens.border)
    }

    @ViewBuilder
    private var reviewContents: some View {
        if model.needsInvoiceRecovery {
            Section {
                Text(BackupSyncCopy.relatedReview)
                Button { showsInvoiceRecovery = true } label: {
                    actionLabel(Text(BackupSyncCopy.invoiceRecoveryTitle))
                }
                .farrierFlowStandardPrimaryAction()
                .accessibilityIdentifier("backup-sync-invoice-recovery")
            }
            .listRowBackground(ColorTokens.recordSurface)
        } else if !model.hasPendingReview {
            Text(BackupSyncCopy.noConflicts)
                .listRowBackground(ColorTokens.recordSurface)
        } else {
            Section {
                Text(model.conflicts.isEmpty ? BackupSyncCopy.noChoicesNeeded : BackupSyncCopy.reviewExplanation)
                    .foregroundStyle(ColorTokens.textSecondary)
                if let phoneChoices {
                    Text(BackupSyncCopy.keepIPhoneVersionsExplanation)
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.textSecondary)
                    Button {
                        choices = phoneChoices
                        confirmsChoices = true
                    } label: {
                        actionLabel(Text(BackupSyncCopy.keepIPhoneVersions))
                    }
                    .farrierFlowStandardPrimaryAction()
                    .accessibilityIdentifier("backup-sync-keep-all-iphone")
                }
            }
            .listRowBackground(ColorTokens.recordSurface)
            ForEach(model.conflicts) { conflict in
                conflictSection(conflict)
            }
            if !model.relatedChanges.isEmpty {
                relatedChangesSection
            }
            applySection
        }
    }

    private func conflictSection(_ conflict: SyncConflict) -> some View {
        let identity = model.identity(in: conflict, locale: locale)
        let hasIdentity = identity != conflict.id.uuidString
        let fields = model.changedFields(in: conflict)
        let canCompare = conflict.local != nil && conflict.remote != nil
        return Section {
            if canCompare, let first = fields.first {
                comparison(first, in: conflict)
            }
            let additionalFields = canCompare ? Array(fields.dropFirst()) : fields
            if !additionalFields.isEmpty {
                DisclosureGroup {
                    ForEach(additionalFields, id: \.self) { field in
                        comparison(field, in: conflict)
                    }
                } label: {
                    Text(canCompare ? BackupSyncCopy.moreChanges : BackupSyncCopy.versionDetails)
                }
            }
            if conflict.remote != nil {
                SyncReviewChoiceRow(
                    title: BackupSyncCopy.keepIPhone,
                    isSelected: choices[conflict.id] == .keepIPhone,
                    detail: conflict.local == nil ? Text(BackupSyncCopy.removeCloudCopy) : nil
                ) { choices[conflict.id] = .keepIPhone }
                .accessibilityIdentifier("backup-sync-keep-iphone-\(conflict.id.uuidString)")
                .accessibilityFocused($focusedChoice, equals: conflict.id)
                .id(conflict.id)
            } else {
                Text(BackupSyncCopy.cloudDeletionExplanation)
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            let cloudChoice = SyncReviewChoiceRow(
                title: conflict.remote == nil ? BackupSyncCopy.acceptCloudDeletion : BackupSyncCopy.useCloud,
                isSelected: choices[conflict.id] == .useCloud
            ) { choices[conflict.id] = .useCloud }
                .accessibilityIdentifier("backup-sync-use-cloud-\(conflict.id.uuidString)")
            if conflict.remote == nil {
                cloudChoice
                    .accessibilityFocused($focusedChoice, equals: conflict.id)
                    .id(conflict.id)
            } else {
                cloudChoice
            }
            if !hasIdentity {
                DisclosureGroup("Record ID") { Text(conflict.id.uuidString).textSelection(.enabled) }
            }
        } header: {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                recordHeading(conflict.kind, identity: hasIdentity ? identity : nil)
                if recoveryChoiceIDs.contains(conflict.id) {
                    Text("Review This Choice")
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.brandActionText)
                        .textCase(nil)
                }
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    private func comparison(_ field: String, in conflict: SyncConflict) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.related) {
            Text(SyncConflictPresentation.titles[field] ?? "Record Details")
                .font(.subheadline.weight(.semibold))
                .accessibilityAddTraits(.isHeader)
            LabeledContent {
                comparisonValue(field, in: conflict, cloud: false)
            } label: { Text(BackupSyncCopy.thisIPhone) }
            LabeledContent {
                comparisonValue(field, in: conflict, cloud: true)
            } label: { Text(BackupSyncCopy.cloudVersion) }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func comparisonValue(_ field: String, in conflict: SyncConflict, cloud: Bool) -> Text {
        guard (cloud ? conflict.remote : conflict.local) != nil else {
            return Text(cloud ? BackupSyncCopy.removedFromCloud : BackupSyncCopy.noIPhoneRecord)
        }
        return Text(verbatim: model.value(in: conflict, field: field, cloud: cloud, locale: locale))
    }

    private var relatedChangesSection: some View {
        Section {
            ForEach(model.relatedChanges) { change in
                relatedChange(change)
            }
        } header: {
            Text(BackupSyncCopy.relatedChangesTitle).recordSectionHeading()
        } footer: {
            Text(BackupSyncCopy.relatedChangesExplanation)
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    private func relatedChange(_ change: SyncConflict) -> some View {
        let identity = model.identity(in: change, locale: locale)
        return DisclosureGroup {
            ForEach(model.changedFields(in: change), id: \.self) { field in
                comparison(field, in: change)
            }
            if identity == change.id.uuidString { Text(change.id.uuidString).textSelection(.enabled) }
        } label: {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                recordHeading(change.kind, identity: identity == change.id.uuidString ? nil : identity)
                if change.remote == nil {
                    Text(BackupSyncCopy.deletedInCloud)
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.destructive)
                }
            }
        }
    }

    private func recordHeading(_ kind: SyncRecordKind, identity: String?) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            if let identity {
                Text(verbatim: identity)
                    .font(.headline)
                    .foregroundStyle(ColorTokens.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(kind.localizedTitle)
                    .font(.footnote)
                    .foregroundStyle(ColorTokens.textSecondary)
            } else {
                Text(kind.localizedTitle)
                    .font(.headline)
                    .foregroundStyle(ColorTokens.textPrimary)
                    .accessibilityAddTraits(.isHeader)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .textCase(nil)
    }

    private var applySection: some View {
        Section {
            Button {
                if model.conflicts.isEmpty && !hasRelatedBillingOrDeletion { apply() }
                else { confirmsChoices = true }
            } label: {
                actionLabel(Text(model.conflicts.isEmpty ? BackupSyncCopy.continueSync : BackupSyncCopy.applyChoices))
            }
            .farrierFlowStandardPrimaryAction()
            .disabled(!canApply)
            .accessibilityIdentifier("backup-sync-apply-choices")
        } footer: {
            if !model.conflicts.isEmpty && !canApply { Text(BackupSyncCopy.chooseForEveryRecord) }
        }
        .listRowBackground(Color.clear)
    }

    private var phoneChoices: [UUID: SyncConflictChoice]? {
        guard model.conflicts.count > 1,
              model.conflicts.contains(where: { $0.local != nil }),
              model.conflicts.allSatisfy({ $0.remote != nil }) else { return nil }
        return Dictionary(uniqueKeysWithValues: model.conflicts.map {
            ($0.id, $0.local == nil ? .useCloud : .keepIPhone)
        })
    }

    private var canApply: Bool {
        model.conflicts.allSatisfy { choices[$0.id] != nil }
    }

    private var hasRelatedBillingOrDeletion: Bool {
        model.relatedChanges.contains { change in
            if change.remote == nil { return true }
            switch change.kind {
            case .invoice, .invoiceVisit, .invoiceLineItem, .payment: return true
            default: return false
            }
        }
    }

    private func actionLabel(_ title: Text) -> some View {
        title
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }

    private var recoveryChoiceIDs: Set<UUID> {
        Set(model.locationIssues.flatMap(\.choiceIDs))
    }

    private var primaryLocationIssue: SyncConflictModel.LocationIssue? {
        model.locationIssues.first { !$0.choiceIDs.isEmpty } ?? model.locationIssues.first
    }

    private func recoveryAlert(_ alert: FeatureAlert, scroll: ScrollViewProxy) -> Alert {
        guard let id = primaryLocationIssue?.choiceIDs.first else {
            return Alert(title: Text(alert.title), message: Text(alert.message))
        }
        return Alert(title: Text(alert.title), message: Text(alert.message),
            primaryButton: .default(Text("Review Choices")) {
                withAnimation(reduceMotion ? nil : .default) { scroll.scrollTo(id, anchor: .center) }
                focusedChoice = id
            },
            secondaryButton: .cancel(Text("OK")))
    }

    private func reload(keepingUnchangedChoices: Bool = false) {
        guard let account = backupSync?.session?.accountID else { loadState = .failed; return }
        do {
            let previous = model.conflicts
            try model.load(accountID: account)
            choices = keepingUnchangedChoices ? model.unchangedChoices(choices, from: previous) : [:]
            loadState = .loaded
        } catch {
            loadState = .failed
        }
    }

    private func apply() {
        guard let account = backupSync?.session?.accountID else { loadState = .failed; return }
        do {
            try model.resolve(choices, accountID: account, locale: locale)
            ActionCompletionFeedback.play()
            backupSync?.runtime?.requestSync()
            dismiss()
        } catch SyncConflictResolutionError.changedSinceReview {
            reload(keepingUnchangedChoices: true)
            alert = FeatureAlert(title: "Records Changed", message: "Review any updated versions. No choices were applied.")
        } catch SyncConflictResolutionError.incompleteChoices {
            alert = FeatureAlert(title: "Choose a Version for Each Record", message: "Make a choice for each record, then try again. No choices were applied.")
        } catch SyncConflictResolutionError.deletedIdentity {
            alert = FeatureAlert(title: "Record Deleted in Cloud", message: "Choose the cloud deletion to continue. No choices were applied.")
        } catch SyncGraphError.unsavedChanges {
            alert = FeatureAlert(title: "Unsaved Edits", message: "Save or discard your open edit before applying choices. No choices were applied.")
        } catch DomainGraphViolation.horseOutsideAppointmentBarn {
            let message: LocalizedStringResource
            if let issue = primaryLocationIssue {
                message = "Review \(issue.horse) and the linked appointment at \(issue.appointment). Your records are unchanged."
            } else {
                message = "The selected locations cannot be saved together. Your records are unchanged."
            }
            alert = FeatureAlert(title: "Horse and Appointment Locations Differ", message: message)
        } catch SyncGraphError.immutableHistoryChanged, SyncGraphError.invoiceNumberCollision,
                DomainGraphViolation.duplicateInvoiceNumber, DomainGraphViolation.businessProfileSequenceInvalid {
            alert = FeatureAlert(title: "Invoice History Conflict", message: "These choices would alter issued invoice history or reuse an invoice number. Review the invoice changes. No choices were applied.")
        } catch is DomainGraphViolation, is SyncGraphError {
            alert = FeatureAlert(title: "Related Records Conflict", message: "The selected versions cannot be saved together. Your records are unchanged.")
        } catch {
            alert = FeatureAlert(title: "Couldn’t Apply Choices", message: "No choices were applied. Try again.")
        }
    }
}

struct SyncReviewChoiceRow: View {
    let title: LocalizedStringResource
    let isSelected: Bool
    var detail: Text? = nil
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(alignment: .firstTextBaseline, spacing: SpacingTokens.related) {
                Image(systemName: isSelected ? "circle.inset.filled" : "circle")
                    .foregroundStyle(isSelected ? ColorTokens.brandActionText : ColorTokens.textSecondary)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text(title)
                        .foregroundStyle(ColorTokens.textPrimary)
                    if let detail {
                        detail.font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
