import SwiftData
import SwiftUI

struct SyncInvoiceRecoveryView: View {
    @Environment(\.backupSync) private var backupSync
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @State private var model: SyncInvoiceRecoveryModel?
    @State private var invoices: [InvoicePDFContent] = []
    @State private var settings: SyncRecoverySettingsChoice?
    @State private var failed = false
    @State private var confirms = false
    @State private var alert: FeatureAlert?

    var body: some View {
        Form {
            if failed {
                Section {
                    Text(BackupSyncCopy.invoiceRecoveryFailure)
                    Button { Task { await load() } } label: { actionLabel(Text("Retry")) }
                        .farrierFlowStandardPrimaryAction()
                }
                .listRowBackground(ColorTokens.recordSurface)
            } else if let review = model?.review {
                Section {
                    Text(BackupSyncCopy.invoiceRecoveryExplanation)
                    Text(InvoiceHistoryCopy.notProtected).foregroundStyle(ColorTokens.textSecondary)
                }
                .listRowBackground(ColorTokens.recordSurface)
                if !invoices.isEmpty {
                    Section {
                        ForEach(invoices, id: \.number) { InvoiceHistoryRow(content: $0) }
                    } header: { Text(InvoiceHistoryCopy.localOnly).recordSectionHeading() }
                    .listRowBackground(ColorTokens.recordSurface)
                }
                Section {
                    DisclosureGroup(BackupSyncCopy.thisIPhone) { profile(review.localProfile) }
                    DisclosureGroup(BackupSyncCopy.cloudVersion) { profile(review.cloudProfile) }
                    SyncReviewChoiceRow(title: BackupSyncCopy.keepLocalSettings, isSelected: settings == .keepLocal) {
                        settings = .keepLocal
                    }
                    SyncReviewChoiceRow(title: BackupSyncCopy.useCloudSettings, isSelected: settings == .useCloud) {
                        settings = .useCloud
                    }
                } header: {
                    Text(BackupSyncCopy.recoverySettings).recordSectionHeading()
                } footer: { Text(BackupSyncCopy.recoveryNumbering) }
                .listRowBackground(ColorTokens.recordSurface)
                Section {
                    Button { confirms = true } label: { actionLabel(Text(BackupSyncCopy.invoiceRecoveryContinue)) }
                        .farrierFlowStandardPrimaryAction()
                        .disabled(settings == nil || model?.isBusy == true)
                        .accessibilityIdentifier("invoice-recovery-continue")
                    if model?.isBusy == true { ProgressView() }
                }
                .listRowBackground(Color.clear)
            } else { ProgressView(BackupSyncCopy.loadingReview) }
        }
        .farrierFlowScrollBackground()
        .listRowSeparatorTint(ColorTokens.border)
        .navigationTitle(BackupSyncCopy.invoiceRecoveryTitle)
        .navigationBarTitleDisplayMode(.inline)
        .task { await load() }
        .onDisappear { model?.cancel(); backupSync?.runtime?.finishRecoveryReview() }
        .alert(BackupSyncCopy.invoiceRecoveryContinue, isPresented: $confirms) {
            Button("Continue", role: .destructive) { Task { await confirm() } }
            Button("Cancel", role: .cancel) { }
        } message: { Text(BackupSyncCopy.invoiceRecoveryConfirmation) }
        .alert(item: $alert) { Alert(title: Text($0.title), message: Text($0.message)) }
    }

    private func actionLabel(_ title: Text) -> some View {
        title
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }

    private func profile(_ record: SyncRecord) -> some View {
        ForEach(record.fields.keys.filter { $0 != "nextInvoiceNumber" }.sorted(), id: \.self) { key in
            LabeledContent {
                Text(SyncConflictPresentation.value(record.fields[key], key: key, record: record, graph: [], locale: locale))
            } label: { Text(SyncConflictPresentation.titles[key] ?? "Record Details") }
        }
    }

    private func load() async {
        failed = false
        settings = nil
        do {
            guard let backupSync, let account = backupSync.session?.accountID else { throw SyncJournalError.accountMismatch }
            if model == nil { model = try await backupSync.prepareInvoiceRecovery() }
            guard let model else { throw SyncJournalStoreError.unbound }
            try await model.load(accountID: account)
            invoices = []
            if let archive = model.review?.archive {
                let container = try SyncGraphCodec.readOnlyGraph(archive.records)
                for id in archive.invoiceIDs {
                    guard let invoice = try container.mainContext.fetch(FetchDescriptor<Invoice>()).first(where: { $0.syncID == id }) else {
                        throw InvoiceHistoryError.invoiceUnavailable
                    }
                    invoices.append(try InvoicePDFContentBuilder.build(invoice: invoice))
                }
            }
        } catch is CancellationError { }
        catch { failed = true }
    }

    private func confirm() async {
        guard let model, let settings, let account = backupSync?.session?.accountID else { failed = true; return }
        do {
            try await model.confirm(accountID: account, settings: settings)
            ActionCompletionFeedback.play()
            dismiss()
        } catch is CancellationError { }
        catch {
            alert = FeatureAlert(title: BackupSyncCopy.invoiceRecoveryTitle, message: BackupSyncCopy.invoiceRecoveryFailure)
            await load()
        }
    }
}
