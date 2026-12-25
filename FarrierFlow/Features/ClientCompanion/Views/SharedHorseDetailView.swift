import SwiftUI
import UIKit

struct SharedHorseDetailView: View {
    let model: ClientCompanionModel
    let identity: SharedHorseIdentity
    private var horse: SharedHorse? { model.feed.horses.first { $0.id == identity.key } }

    var body: some View {
        Group {
            if model.isRecoveringSharedRecords {
                SharedRecordsRecoveryView(model: model)
            } else {
                horseHistory
            }
        }
        .farrierFlowScrollBackground().navigationTitle(horse?.name ?? String(localized: "Horse")).navigationBarTitleDisplayMode(.inline)
        .farrierFlowRefreshable { await model.refresh() }
    }

    private var horseHistory: some View {
        List {
            if let horse {
                let appointments = model.feed.appointments.filter { $0.connectionID == horse.connectionID && $0.horseIDs.contains(horse.horseID) }
                Section("Upcoming") {
                    if appointments.isEmpty { Text("Nothing scheduled.").foregroundStyle(ColorTokens.textSecondary) }
                    ForEach(appointments) { SharedAppointmentRow(appointment: $0) }
                }
                .listRowBackground(ColorTokens.recordSurface)
                Section("Shared History") {
                    if let history = model.histories[horse.id] {
                        let hasMoreRecent = model.hasMoreRecentHistory(for: horse)
                        if hasMoreRecent {
                            historyButton("More Recent Visits", horse: horse, direction: .moreRecent)
                        }
                        if history.hasMore {
                            historyButton("Earlier Visits", horse: horse, direction: .earlier)
                        }
                        if history.summaries.isEmpty {
                            Text(hasMoreRecent
                                 ? LocalizedStringKey("No visits are shared on this page.")
                                 : LocalizedStringKey("Your farrier hasn’t published a visit summary yet."))
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                        ForEach(history.summaries) { summary in
                            RecordNavigationLink(value: ClientCompanionRoute.visit(.init(connectionID: summary.connectionID, visitID: summary.visitID))) {
                                HStack {
                                    VStack(alignment: .leading, spacing: 4) {
                                        let services = summary.horses.first { $0.horseID == horse.horseID }?.services ?? []
                                        if !services.isEmpty { Text(services.joined(separator: ", ")).font(.headline) }
                                        Text(summary.date, format: .dateTime.day().month(.abbreviated).year())
                                            .font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                                    }
                                    Spacer(minLength: SpacingTokens.related)
                                    Image(systemName: "chevron.right").font(.footnote.weight(.semibold))
                                        .foregroundStyle(ColorTokens.textSecondary).accessibilityHidden(true)
                                }.fixedSize(horizontal: false, vertical: true).contentShape(.rect)
                            }
                        }
                    } else if model.isLoadingHistory(for: horse) || model.isRefreshing {
                        SharedRecordProgressView(title: "Loading History…")
                    } else {
                        historyButton("Load History", horse: horse, direction: .current)
                    }
                }
                .listRowBackground(ColorTokens.recordSurface)
                if let message = model.message {
                    Text(message).foregroundStyle(ColorTokens.textSecondary)
                        .listRowBackground(ColorTokens.recordSurface)
                }
            } else { ContentUnavailableView("Sharing Ended", systemImage: "lock", description: Text("This horse is no longer shared with your account.")) }
        }
        .listRowSeparatorTint(ColorTokens.border)
    }

    private func historyButton(_ title: LocalizedStringKey, horse: SharedHorse,
                               direction: ClientCompanionModel.HistoryDirection) -> some View {
        Button(title) { Task { await model.loadHistory(horse, direction: direction) } }
            .disabled(model.isRefreshing || model.isLoadingHistory(for: horse))
    }
}

struct SharedVisitDetailView: View {
    @Environment(\.locale) private var locale
    let model: ClientCompanionModel
    let identity: SharedVisitIdentity
    private var summary: SharedVisitSummary? { model.openSummaries[identity.key] }

    var body: some View {
        Group {
            if model.isRecoveringSharedRecords {
                SharedRecordsRecoveryView(model: model)
            } else if let summary {
                visitSummary(summary)
            } else {
                SharedVisitStatusView(model: model, identity: identity)
            }
        }
        .farrierFlowScrollBackground()
        .navigationTitle("Visit Summary").navigationBarTitleDisplayMode(.inline)
        .farrierFlowRefreshable {
            if model.isRecoveringSharedRecords { await model.refresh() }
            else { await model.loadSummary(identity, force: true) }
        }
    }

    private func visitSummary(_ summary: SharedVisitSummary) -> some View {
        List {
            if summary.horses.count > 1 {
                visitMetadata(summary)
                    .listRowBackground(Color.clear)
                    .listRowSeparator(.hidden)
            }
            ForEach(summary.horses) { horse in
                Section {
                    if let note = horse.note {
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Care Notes")
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(ColorTokens.textSecondary)
                                .accessibilityAddTraits(.isHeader)
                            Text(note).textSelection(.enabled)
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    if !horse.wasServiced {
                        Text("Not serviced")
                    }
                    if !horse.services.isEmpty {
                        RecordDetailField(horse.services.count == 1 ? "Service" : "Services",
                                          value: horse.services.formatted(.list(type: .and)))
                    }
                    if horse.includesNextAppointment, let next = horse.nextAppointment {
                        RecordDetailField("Follow-up at Time of Visit") {
                            Text(Date(timeIntervalSince1970: next.startDate), format: Date.FormatStyle(date: .abbreviated, time: .omitted,
                                timeZone: next.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current))
                        }
                    }
                    ForEach(Array(horse.photos.enumerated()), id: \.element.id) { index, photo in
                        NavigationLink(value: ClientCompanionRoute.photo(.init(summary: identity, assetID: photo.id))) {
                            SharedPhotoImage(model: model, photo: photo, thumbnail: true)
                                .frame(width: SharedPhotoImage.thumbnailSize.width,
                                       height: SharedPhotoImage.thumbnailSize.height)
                                .clipShape(.rect(cornerRadius: 6))
                                .accessibilityHidden(true)
                        }
                        .navigationLinkIndicatorVisibility(.visible)
                        .accessibilityLabel("View photo \(index + 1) of \(horse.photos.count) for \(horse.name)")
                        .accessibilityValue(Date(timeIntervalSince1970: photo.createdAt)
                            .formatted(.dateTime.month(.abbreviated).day().year().locale(locale)))
                    }
                } header: {
                    VStack(alignment: .leading, spacing: 5) {
                        Text(horse.name).font(.title2.bold())
                            .foregroundStyle(Color(uiColor: .label))
                            .accessibilityAddTraits(.isHeader)
                        if summary.horses.count == 1 { visitMetadata(summary) }
                    }
                    .textCase(nil)
                    .padding(.bottom, 3)
                }
                .listRowBackground(ColorTokens.recordSurface)
            }
        }
        .listStyle(.insetGrouped)
        .listRowSeparatorTint(ColorTokens.border)
    }

    private func visitMetadata(_ summary: SharedVisitSummary) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            if let name = summary.businessName { Text(name) }
            let date = summary.date.formatted(.dateTime.day().month(.abbreviated).year())
            if let location = summary.location {
                Text("\(date) · \(location)")
            } else {
                Text(date)
            }
        }
        .font(.subheadline)
        .foregroundStyle(ColorTokens.textSecondary)
        .fixedSize(horizontal: false, vertical: true)
    }
}

struct SharedPhotoDetailView: View {
    let model: ClientCompanionModel
    let identity: SharedPhotoIdentity
    private var photo: SharedPhoto? {
        model.openSummaries[identity.summary.key]?.horses.flatMap(\.photos).first { $0.id == identity.assetID }
    }
    var body: some View {
        Group {
            if model.isRecoveringSharedRecords {
                SharedRecordsRecoveryView(model: model)
            } else if let photo {
                SharedPhotoImage(model: model, photo: photo)
            } else if model.openSummaries[identity.summary.key] == nil {
                SharedVisitStatusView(model: model, identity: identity.summary)
            } else { ContentUnavailableView("Photo Unavailable", systemImage: "lock") }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).farrierFlowScreenBackground()
        .navigationTitle("Photo").navigationBarTitleDisplayMode(.inline)
    }
}

private struct SharedVisitStatusView: View {
    let model: ClientCompanionModel
    let identity: SharedVisitIdentity

    var body: some View {
        switch model.summaryLoadStates[identity.key] ?? .loading {
        case .loading:
            SharedRecordProgressView(title: "Loading Visit Summary…")
        case .unavailable:
            ScrollView {
                ContentUnavailableView("Visit Summary Unavailable", systemImage: "lock",
                    description: Text("This visit summary is no longer shared with you."))
            }
        case .failed:
            ScrollView {
                ContentUnavailableView {
                    Label("Couldn’t Load Visit Summary", systemImage: "exclamationmark.circle")
                } description: {
                    Text("Check your connection and try again.")
                } actions: {
                    Button {
                        Task { await model.loadSummary(identity, force: true) }
                    } label: {
                        Text("Retry")
                            .multilineTextAlignment(.center)
                            .fixedSize(horizontal: false, vertical: true)
                            .farrierFlowStandardPrimaryActionLabel()
                    }
                    .farrierFlowStandardPrimaryAction()
                    .accessibilityIdentifier("owner-summary-retry")
                }
            }
        }
    }
}

private struct SharedRecordProgressView: View {
    let title: LocalizedStringKey
    @State private var showsProgress = false

    var body: some View {
        Group {
            if showsProgress { ProgressView(title) }
            else { Color.clear.accessibilityHidden(true) }
        }
        .task {
            do { try await Task.sleep(for: .milliseconds(250)) }
            catch { return }
            showsProgress = true
        }
        .onDisappear { showsProgress = false }
    }
}

private struct SharedRecordsRecoveryView: View {
    let model: ClientCompanionModel

    var body: some View {
        ScrollView {
            VStack(spacing: SpacingTokens.compact) {
                ContentUnavailableView("Shared Records Unavailable", systemImage: "wifi.slash",
                    description: Text("Couldn’t refresh shared records. Reconnect and try again."))
                Button {
                    Task { await model.refresh() }
                } label: {
                    Text("Retry")
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                        .farrierFlowStandardPrimaryActionLabel()
                }
                .farrierFlowStandardPrimaryAction()
                .disabled(model.isRefreshing)
                .accessibilityIdentifier("owner-shared-refresh-retry")
            }
            .padding(.horizontal, SpacingTokens.standard)
            .padding(.bottom, SpacingTokens.related)
        }
    }
}

struct SharedPhotoImage: View {
    static let thumbnailSize = CGSize(width: 46, height: 42)

    @Environment(\.displayScale) private var displayScale
    @State private var decoded: DecodedPhoto?
    @State private var decodeAttempt = 0

    let model: ClientCompanionModel
    let photo: SharedPhoto
    var thumbnail = false

    private struct LoadRequest: Equatable {
        let photo: SharedPhoto
        let refreshID: UUID
        let hasFullPhotoData: Bool
    }

    private struct DecodeRequest: Equatable {
        let photo: SharedPhoto
        let maximumPixelSize: Int
        let attempt: Int
    }

    private struct DecodedPhoto {
        let request: DecodeRequest
        let image: UIImage?
    }

    private var decodeRequest: DecodeRequest? {
        guard model.isConnected, model.hasLoadedFeed, model.photos[photo.path] != nil else { return nil }
        let longestEdge = max(photo.pixelWidth, photo.pixelHeight)
        guard thumbnail else { return DecodeRequest(photo: photo, maximumPixelSize: longestEdge, attempt: decodeAttempt) }
        let fillScale = max(
            Self.thumbnailSize.width / CGFloat(photo.pixelWidth),
            Self.thumbnailSize.height / CGFloat(photo.pixelHeight)
        ) * displayScale
        let maximumPixelSize = Int((CGFloat(longestEdge) * min(1, fillScale)).rounded(.up))
        return DecodeRequest(photo: photo, maximumPixelSize: maximumPixelSize, attempt: decodeAttempt)
    }

    var body: some View {
        let request = decodeRequest
        // Reload the open photo if the shared cache drops its bytes while it is visible.
        let load = LoadRequest(photo: photo, refreshID: model.refreshID, hasFullPhotoData: !thumbnail && request != nil)
        ZStack {
            if let decoded, decoded.request == request, let image = decoded.image {
                Image(uiImage: image).resizable()
                    .aspectRatio(contentMode: thumbnail ? .fill : .fit)
                    .accessibilityLabel("Shared visit photo")
            } else if thumbnail {
                Image(systemName: "photo").foregroundStyle(ColorTokens.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .accessibilityLabel("Photo Unavailable")
            } else if model.failedPhotoPaths.contains(photo.path) || (request != nil && decoded?.request == request) {
                ScrollView {
                    ContentUnavailableView {
                        Label("Couldn’t Load Photo", systemImage: "exclamationmark.circle")
                    } description: {
                        Text(request == nil
                             ? LocalizedStringKey("Check your connection and try again.")
                             : LocalizedStringKey("This photo couldn’t be opened."))
                    } actions: {
                        Button {
                            Task {
                                decodeAttempt += 1
                                await model.loadPhoto(photo, retry: true)
                            }
                        } label: {
                            Text("Retry")
                                .multilineTextAlignment(.center)
                                .fixedSize(horizontal: false, vertical: true)
                                .farrierFlowStandardPrimaryActionLabel()
                        }
                        .farrierFlowStandardPrimaryAction()
                        .accessibilityIdentifier("owner-photo-retry")
                    }
                }
            } else {
                SharedRecordProgressView(title: "Loading Photo…")
            }
        }
        .task(id: load) { await model.loadPhoto(photo) }
        .task(id: request) {
            if let request, decoded?.request == request { return }
            decoded = nil
            guard let request, let data = model.photos[request.photo.path] else { return }
            let image = await PhotographImageLoader().load(data: data, maximumPixelSize: request.maximumPixelSize)
            guard !Task.isCancelled, decodeRequest == request, model.photos[request.photo.path] == data else { return }
            decoded = DecodedPhoto(request: request, image: image)
        }
        .privacySensitive()
    }
}
