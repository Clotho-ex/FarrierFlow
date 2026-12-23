import SwiftUI
import UIKit

struct PhotographFullImageView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(\.backupSync) private var backupSync
    let item: PhotographItem
    let url: URL
    let horseName: String
    let position: Int
    let total: Int
    var includesInSummary: Binding<Bool>? = nil

    @State private var image: UIImage?
    @State private var loadFinished = false
    @State private var protectedDataIsAvailable =
        UIApplication.shared.isProtectedDataAvailable
    @State private var reloadToken = 0

    var body: some View {
        NavigationStack {
            ZStack {
                Color.black.ignoresSafeArea()
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFit()
                        .accessibilityLabel(photoAccessibilityLabel)
                } else if item.availability == .unavailable
                    || (loadFinished && protectedDataIsAvailable) {
                    ContentUnavailableView(
                        "Photo Unavailable",
                        systemImage: "photo.badge.exclamationmark",
                        description: Text("The stored photo file is missing.")
                    )
                    .foregroundStyle(.white)
                } else {
                    ProgressView()
                        .tint(.white)
                }
            }
            .safeAreaInset(edge: .bottom, spacing: 0) {
                if let includesInSummary {
                    VStack {
                        Toggle("Include in Summary", isOn: includesInSummary)
                            .fixedSize(horizontal: false, vertical: true)
                            .disabled(item.availability != .available || !protectedDataIsAvailable)
                            .accessibilityIdentifier("visit-summary-gallery-include")
                    }
                    .padding()
                    .background(.regularMaterial)
                }
            }
            .navigationTitle("\(horseName) · \(position) of \(total)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        dismiss()
                    }
                    .farrierFlowToolbarAction()
                }
            }
        }
        .preferredColorScheme(.dark)
        .task(id: reloadToken) {
            guard item.availability == .available else {
                loadFinished = true
                return
            }
            guard protectedDataIsAvailable else { return }
            let loaded = await PhotographImageLoader().load(
                url: url,
                maximumPixelSize: PhotographConstants.maximumLongestEdge
            )
            guard !Task.isCancelled, protectedDataIsAvailable,
                  UIApplication.shared.isProtectedDataAvailable else { return }
            image = loaded
            loadFinished = true
        }
        .onChange(of: item.availability) { _, _ in
            image = nil
            loadFinished = false
            reloadToken += 1
        }
        .onChange(of: backupSync?.runtime?.photographsVersion) { _, _ in reloadToken += 1 }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataWillBecomeUnavailableNotification
            )
        ) { _ in
            protectedDataIsAvailable = false
            image = nil
            loadFinished = false
        }
        .onReceive(
            NotificationCenter.default.publisher(
                for: UIApplication.protectedDataDidBecomeAvailableNotification
            )
        ) { _ in
            protectedDataIsAvailable = true
            reloadToken += 1
        }
    }

    private var photoAccessibilityLabel: String {
        let date = item.createdAt.formatted(
            .dateTime.month(.abbreviated).day().year()
                .hour().minute().locale(locale)
        )
        return String(
            localized: "Photo for \(horseName), \(position) of \(total), created \(date)",
            locale: locale
        )
    }
}
