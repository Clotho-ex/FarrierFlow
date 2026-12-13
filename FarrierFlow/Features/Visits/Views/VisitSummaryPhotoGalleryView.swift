import SwiftData
import SwiftUI
import UIKit

struct VisitSummaryPhotoRoute: Hashable {
    let horseID: PersistentIdentifier
}

struct VisitSummaryPhotoStack: View {
    let photos: [ClientVisitSummarySource.Photo]
    let library: PhotographLibrary

    var body: some View {
        ZStack {
            ForEach(Array(photos.prefix(3).enumerated()).reversed(), id: \.element.id) { index, photo in
                PhotographThumbnailView(item: photo.item, url: library.canonicalURL(for: photo.id),
                    position: index + 1, total: photos.count)
                    .frame(width: 64, height: 64)
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.background, lineWidth: 2))
                    .rotationEffect(.degrees(Double(index) * 4))
                    .offset(x: CGFloat(index) * 3, y: -CGFloat(index) * 3)
            }
        }
    }
}

struct VisitSummaryPhotoGalleryView: View {
    @Environment(PhotographLibrary.self) private var library
    let model: ClientVisitSummaryModel
    let horseID: PersistentIdentifier
    @State private var selectedPhotoID: UUID?

    init(model: ClientVisitSummaryModel, horseID: PersistentIdentifier) {
        self.model = model
        self.horseID = horseID
        _selectedPhotoID = State(initialValue: model.availableHorses.first { $0.id == horseID }?.photographs.first?.id)
    }

    private var horse: ClientVisitSummarySource.Horse? {
        model.availableHorses.first { $0.id == horseID && model.selection.visitHorseIDs.contains($0.id) }
    }

    var body: some View {
        Group {
            if let horse, !horse.photographs.isEmpty {
                VStack(spacing: SpacingTokens.related) {
                    TabView(selection: $selectedPhotoID) {
                        ForEach(horse.photographs) { photo in
                            VisitSummaryPhotoPage(photo: photo, url: library.canonicalURL(for: photo.id), horseName: horse.name)
                                .tag(Optional(photo.id))
                        }
                    }
                    .tabViewStyle(.page(indexDisplayMode: .never))
                    if let photo = horse.photographs.first(where: { $0.id == selectedPhotoID }),
                       let index = horse.photographs.firstIndex(where: { $0.id == photo.id }) {
                        VStack(spacing: SpacingTokens.related) {
                            Text("\(index + 1) of \(horse.photographs.count)").font(.headline)
                            Text(photo.createdAt, format: .dateTime.month(.abbreviated).day().year().hour().minute())
                                .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                            Toggle(isOn: Binding(get: {
                                model.selection.photographIDs.contains(photo.id)
                            }, set: { model.includePhoto(photo.id, for: horseID, included: $0) })) {
                                Text("Include in Summary").fixedSize(horizontal: false, vertical: true)
                            }
                                .fixedSize(horizontal: false, vertical: true)
                                .disabled(!photo.isAvailable)
                                .accessibilityIdentifier("visit-summary-gallery-include")
                        }
                        .padding()
                        .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                ContentUnavailableView("Photos Unavailable", systemImage: "photo.badge.exclamationmark")
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle(horse?.name ?? String(localized: "Photos"))
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.hidden, for: .tabBar)
        .onChange(of: horse?.photographs.map(\.id)) { _, _ in reconcileSelection() }
    }

    private func reconcileSelection() {
        if !(horse?.photographs.contains { $0.id == selectedPhotoID } ?? false) {
            selectedPhotoID = horse?.photographs.first?.id
        }
    }
}

private struct VisitSummaryPhotoPage: View {
    @Environment(\.backupSync) private var backupSync
    let photo: ClientVisitSummarySource.Photo
    let url: URL
    let horseName: String
    @State private var image: UIImage?
    @State private var finished = false
    @State private var protectedDataAvailable = UIApplication.shared.isProtectedDataAvailable
    @State private var reloadToken = 0

    var body: some View {
        ZStack {
            Color.black
            if let image {
                Image(uiImage: image).resizable().scaledToFit()
                    .accessibilityLabel("Photo for \(horseName)")
            } else if !photo.isAvailable || (finished && protectedDataAvailable) {
                ContentUnavailableView("Photo Unavailable", systemImage: "photo.badge.exclamationmark")
                    .foregroundStyle(.white)
            } else { ProgressView().tint(.white) }
        }
        .task(id: reloadToken) {
            guard photo.isAvailable, protectedDataAvailable else { return }
            let loaded = await PhotographImageLoader().load(url: url, maximumPixelSize: PhotographConstants.maximumLongestEdge)
            guard !Task.isCancelled, UIApplication.shared.isProtectedDataAvailable else { return }
            image = loaded
            finished = true
        }
        .onChange(of: photo) { _, _ in image = nil; finished = false; reloadToken += 1 }
        .onChange(of: backupSync?.runtime?.photographsVersion) { _, _ in reloadToken += 1 }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            protectedDataAvailable = false
            image = nil
            finished = false
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            protectedDataAvailable = true
            reloadToken += 1
        }
    }
}
