import SwiftUI
import UIKit

struct PhotographThumbnailView: View {
    @Environment(\.recordDates) private var recordDates
    @Environment(\.backupSync) private var backupSync
    let item: PhotographItem
    let url: URL
    let position: Int
    let total: Int

    @State private var image: UIImage?
    @State private var loadFinished = false
    @State private var protectedDataIsAvailable =
        UIApplication.shared.isProtectedDataAvailable
    @State private var reloadToken = 0

    var body: some View {
        PhotographThumbnailContentView(
            image: image,
            showsUnavailableState: item.availability == .unavailable
                || (loadFinished && protectedDataIsAvailable)
        )
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Photo \(position) of \(total)")
        .accessibilityValue(
            item.availability == .available
                ? "Created \(recordDates.dateTime(item.createdAt))"
                : "Unavailable"
        )
        .task(id: reloadToken) {
            guard item.availability == .available else {
                loadFinished = true
                return
            }
            guard protectedDataIsAvailable else { return }
            let loaded = await PhotographImageLoader().load(
                url: url,
                maximumPixelSize: 600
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
}

struct PhotographThumbnailContentView: View {
    let image: UIImage?
    let showsUnavailableState: Bool

    var body: some View {
        ColorTokens.surfaceElevated
            .aspectRatio(1, contentMode: .fit)
            .overlay {
                if let image {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else if showsUnavailableState {
                    VStack(spacing: SpacingTokens.rowContent) {
                        Image(systemName: "photo.badge.exclamationmark")
                        Text("Unavailable")
                            .font(.caption)
                    }
                    .foregroundStyle(ColorTokens.textSecondary)
                } else {
                    ProgressView()
                }
            }
            .compositingGroup()
            .clipShape(.rect(cornerRadius: 8))
    }
}
