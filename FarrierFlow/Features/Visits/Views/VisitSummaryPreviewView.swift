import PDFKit
import SwiftData
import SwiftUI

struct VisitSummaryPreviewView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(PhotographLibrary.self) private var library
    let request: VisitSummaryRequest
    @State private var model = VisitSummaryPreviewModel()
    @State private var sharing: VisitSummaryDocument?
    @State private var preparationRevision = 0
    @State private var sharingFailed = false
    @State private var publishes = false

    var body: some View {
        Group {
            if model.isPreparing { ProgressView("Preparing Summary…") }
            else if let document = model.document {
                VisitSummaryPDFPreview(url: document.url)
                    .accessibilityIdentifier("visit-summary-pdf")
            } else {
                ContentUnavailableView {
                    Label(model.failure == .changed ? "Visit Changed" : "Summary Unavailable", systemImage: "doc.badge.ellipsis")
                } description: {
                    if model.failure == .changed {
                        Text("Return to your choices and review the current visit before sharing.")
                    } else if model.failure == .photographUnavailable {
                        Text("A selected photo couldn’t be opened. Unlock your device or restore the photo, then try again.")
                    } else { Text("Review your choices or try again.") }
                } actions: {
                    Button("Review Choices") { dismiss() }
                    if model.failure != .changed { Button("Retry") { preparationRevision += 1 } }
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
                    sharing = model.prepareShare(request, in: context.container, library: library, now: appClock.now(), locale: locale)
                }
                .farrierFlowToolbarAction()
                .disabled(model.document == nil || model.isPreparing)
                .accessibilityIdentifier("visit-summary-share")
            }
        }
        .safeAreaInset(edge: .bottom) {
            if case .client = request.selection.recipient, model.document != nil {
                Button("Publish to Client", systemImage: "person.crop.circle.badge.checkmark") { publishes = true }
                    .buttonStyle(.borderedProminent).padding().frame(maxWidth: .infinity).background(ColorTokens.surface)
                    .accessibilityIdentifier("summary-publish-open")
            }
        }
        .navigationDestination(isPresented: $publishes) { [request] in SharedVisitPublicationView(request: request) }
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
            VisitSummaryShareSheet(url: document.url) { didFail in
                sharingFailed = didFail
                sharing = nil
            }
        }
        .alert(item: $model.alert) { Alert(title: Text($0.title), message: Text($0.message)) }
        .onChange(of: publishes) { _, value in if !value { preparationRevision += 1 } }
        .onDisappear { if sharing == nil { model.clear() } }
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
    func updateUIView(_ view: PDFView, context: Context) {}
}

struct VisitSummaryShareSheet: UIViewControllerRepresentable {
    let url: URL
    let completion: @MainActor @Sendable (Bool) -> Void
    func makeUIViewController(context: Context) -> UIActivityViewController { makeController() }
    func makeController() -> UIActivityViewController {
        let controller = UIActivityViewController(activityItems: [url], applicationActivities: nil)
        controller.completionWithItemsHandler = { _, _, _, error in
            let didFail = error != nil
            Task { @MainActor in completion(didFail) }
        }
        return controller
    }
    func updateUIViewController(_ controller: UIActivityViewController, context: Context) {}
}
