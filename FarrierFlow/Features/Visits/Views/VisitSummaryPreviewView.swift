import LinkPresentation
import PDFKit
import SwiftData
import SwiftUI

struct VisitSummaryPreviewView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.backupSync) private var backup
    @Environment(PhotographLibrary.self) private var library
    let request: VisitSummaryRequest
    @State private var model = VisitSummaryPreviewModel()
    @State private var publication = SharedVisitPublicationModel()
    @State private var sharingCheckRevision = 0
    @State private var sharing: VisitSummaryDocument?
    @State private var preparationRevision = 0
    @State private var sharingFailed = false
    @State private var publishes = false
    @State private var requiresFreshReview = false

    var body: some View {
        sharingPresentation(for: previewContent)
    }

    private var previewContent: some View {
        Group {
            if model.isPreparing { ProgressView("Preparing Summary…") }
            else if let document = model.document {
                VisitSummaryPDFPreview(url: document.url)
                    .accessibilityIdentifier("visit-summary-pdf")
            } else {
                ContentUnavailableView {
                    Label(failureTitle, systemImage: "doc.badge.ellipsis")
                } description: {
                    if model.failure == .changed {
                        Text("Return to your choices and review the current visit before sharing.")
                    } else if model.failure == .billingChanged {
                        Text("Review Billing to confirm the current invoice before sharing.")
                    } else if model.failure == .photographUnavailable {
                        Text("A selected photo couldn’t be opened. Unlock your device or restore the photo, then try again.")
                    } else { Text("Review your choices or try again.") }
                } actions: {
                    Button("Review Choices") { dismiss() }
                    if model.failure != .changed, model.failure != .billingChanged {
                        Button("Retry") { preparationRevision += 1 }
                    }
                }
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Preview")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Share PDF", systemImage: "square.and.arrow.up") {
                    sharing = model.checkedDocument(request, in: context.container, library: library, now: appClock.now(), locale: locale)
                }
                .farrierFlowToolbarAction()
                .disabled(model.document == nil || model.isPreparing)
                .accessibilityIdentifier("visit-summary-share")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if case .client = request.selection.recipient, model.document != nil {
                sharingFooter
            }
        }
        .task(id: SharingCheck(scope: backup?.sharingScope, revision: sharingCheckRevision)) {
            if case .client = request.selection.recipient {
                await publication.load(request.withoutBilling, in: context.container, backup: backup)
            }
        }
        .task(id: preparationRevision) {
            if model.document == nil {
                await model.prepare(request, in: context.container, library: library,
                    now: appClock.now(), calendar: calendar, locale: locale)
            }
        }
        .sheet(item: $sharing, onDismiss: {
            if sharingFailed {
                sharingFailed = false
                model.alert = FeatureAlert(title: "Couldn’t Share Summary", message: "Your preview is still here. Try again.")
            }
        }) { document in
            VisitSummaryShareSheet(document: document) { didFail in
                sharingFailed = didFail
                sharing = nil
            }
        }
        .alert(item: $model.alert) { Alert(title: Text($0.title), message: Text($0.message)) }
        .onChange(of: publishes) { _, value in
            if !value {
                if model.document != nil {
                    _ = model.checkedDocument(request, in: context.container, library: library, now: appClock.now(), locale: locale)
                }
                sharingCheckRevision += 1
            }
        }
        .onDisappear { if sharing == nil, !publishes { model.clear() } }
    }

    private var failureTitle: LocalizedStringKey {
        switch model.failure {
        case .changed: "Visit Changed"
        case .billingChanged: "Invoice Updated"
        default: "Summary Unavailable"
        }
    }

    @ViewBuilder
    private func sharingPresentation(for content: some View) -> some View {
        if #available(iOS 26, *) {
            content.navigationDestination(isPresented: $publishes) { [request = request.withoutBilling, freshReview = $requiresFreshReview] in
                SharedVisitPublicationView(request: request, requiresFreshReview: freshReview)
            }
        } else {
            // A separate stack avoids iOS 18's layout loop when pushing from the PDF preview.
            content.sheet(isPresented: $publishes) { [request = request.withoutBilling, freshReview = $requiresFreshReview, presented = $publishes] in
                NavigationStack {
                    SharedVisitPublicationView(request: request, requiresFreshReview: freshReview)
                        .toolbar {
                            ToolbarItem(placement: .cancellationAction) {
                                Button("Close") { presented.wrappedValue = false }
                            }
                        }
                }
            }
        }
    }

    private var sharingFooter: some View {
        let availability = requiresFreshReview ? SharedVisitPublicationModel.Availability.reviewChoices : publication.visibleAvailability(backup: backup)
        return VStack(alignment: .leading, spacing: SpacingTokens.compact) {
            switch availability {
            case .checking:
                EmptyView()
            case .ready:
                if request.billing != nil {
                    Text("Billing is only in the PDF.")
                        .font(.footnote)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
                Button { publishes = true } label: {
                    Label("Publish to Client", systemImage: "person.crop.circle.badge.checkmark")
                        .frame(maxWidth: .infinity)
                }
                .farrierFlowPrimaryAction()
                .controlSize(.large)
                .disabled(publication.busy)
                .accessibilityIdentifier("summary-publish-open")
            case .reviewChoices:
                Button { dismiss() } label: {
                    sharingFooterLabel(Text("Review Choices"))
                }
                .farrierFlowBorderedAction()
            default:
                Button { publishes = true } label: {
                    HStack(spacing: SpacingTokens.compact) {
                        Text(SharingAvailabilityNotice.content(for: availability).title)
                            .multilineTextAlignment(.leading)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Image(systemName: "chevron.forward")
                            .font(.footnote.weight(.semibold))
                            .dynamicTypeSize(...DynamicTypeSize.xLarge)
                            .accessibilityHidden(true)
                    }
                    .farrierFlowStandardPrimaryActionLabel()
                }
                .farrierFlowBorderedAction()
                .accessibilityHint("Opens Sharing Details")
                .accessibilityIdentifier("summary-sharing-details")
            }
        }
        .padding(.horizontal, SpacingTokens.standard)
        .padding(.vertical, SpacingTokens.compact)
        .background(ColorTokens.background)
    }

    private func sharingFooterLabel(_ title: Text) -> some View {
        title
            .multilineTextAlignment(.center)
            .fixedSize(horizontal: false, vertical: true)
            .farrierFlowStandardPrimaryActionLabel()
    }
}

private struct VisitSummaryPDFPreview: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.backgroundColor = ColorTokens.Palette.background
        view.document = PDFDocument(url: url)
        return view
    }
    func updateUIView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url { view.document = PDFDocument(url: url) }
    }
}

struct VisitSummaryShareSheet: UIViewControllerRepresentable {
    let document: VisitSummaryDocument
    let completion: @MainActor @Sendable (Bool) -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController { makeController() }
    func makeController() -> UIActivityViewController {
        let controller = UIActivityViewController(
            activityItems: [VisitSummaryShareItem(document: document)], applicationActivities: nil
        )
        controller.completionWithItemsHandler = { _, completed, _, error in
            let didFail = error != nil
            Task { @MainActor in
                if completed, !didFail { ActionCompletionFeedback.play() }
                completion(didFail)
            }
        }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}


// ShareSheet can request the file from a background queue.
nonisolated final class VisitSummaryShareItem: NSObject, UIActivityItemSource {
    private let document: VisitSummaryDocument

    init(document: VisitSummaryDocument) {
        self.document = document
    }

    func activityViewControllerPlaceholderItem(_ activityViewController: UIActivityViewController) -> Any {
        document.url
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                itemForActivityType activityType: UIActivity.ActivityType?) -> Any? {
        document.url
    }

    func activityViewController(_ activityViewController: UIActivityViewController,
                                subjectForActivityType activityType: UIActivity.ActivityType?) -> String {
        document.title
    }

    func activityViewControllerLinkMetadata(_ activityViewController: UIActivityViewController) -> LPLinkMetadata? {
        let metadata = LPLinkMetadata()
        metadata.title = document.title
        metadata.originalURL = document.url
        metadata.url = document.url
        if let pdf = PDFDocument(url: document.url), let page = pdf.page(at: 0) {
            let thumbnail = withExtendedLifetime(pdf) {
                page.thumbnail(of: CGSize(width: 144, height: 180), for: .mediaBox)
            }
            metadata.imageProvider = NSItemProvider(object: thumbnail)
        } else if let icon = UIImage(systemName: "doc.richtext") {
            metadata.iconProvider = NSItemProvider(object: icon)
        }
        return metadata
    }
}
