import SwiftUI
import UIKit

struct SharedHorseDetailView: View {
    let model: ClientCompanionModel
    let identity: SharedHorseIdentity
    private var horse: SharedHorse? { model.feed.horses.first { $0.id == identity.key } }
    var body: some View {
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
                        if history.summaries.isEmpty { Text("Your farrier hasn’t published a visit summary yet.").foregroundStyle(ColorTokens.textSecondary) }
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
                        if history.hasMore {
                            Button("Load Earlier Visits") { Task { await model.loadHistory(horse, more: true) } }.disabled(model.isRefreshing)
                        }
                    } else { Button("Load History") { Task { await model.loadHistory(horse) } } }
                }
                .listRowBackground(ColorTokens.recordSurface)
                if let message = model.message {
                    Text(message).foregroundStyle(ColorTokens.textSecondary)
                        .listRowBackground(ColorTokens.recordSurface)
                }
            } else { ContentUnavailableView("Sharing Ended", systemImage: "lock", description: Text("This horse is no longer shared with your account.")) }
        }
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground().navigationTitle(horse?.name ?? String(localized: "Horse")).navigationBarTitleDisplayMode(.inline)
        .task(id: model.refreshID) { if let horse { await model.loadHistory(horse) } }
        .farrierFlowRefreshable { await model.refresh() }
    }
}

struct SharedVisitDetailView: View {
    let model: ClientCompanionModel
    let identity: SharedVisitIdentity
    private var summary: SharedVisitSummary? { model.openSummaries[identity.key] }
    var body: some View {
        List {
            if let summary {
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
                        ForEach(horse.photos) { photo in
                            NavigationLink(value: ClientCompanionRoute.photo(.init(summary: identity, assetID: photo.id))) {
                                SharedPhotoImage(model: model, photo: photo, thumbnail: true)
                                    .frame(width: 46, height: 42)
                                    .clipShape(.rect(cornerRadius: 6))
                                    .accessibilityHidden(true)
                            }
                            .navigationLinkIndicatorVisibility(.visible)
                            .accessibilityLabel("View photo from \(Date(timeIntervalSince1970: photo.createdAt).formatted(date: .abbreviated, time: .omitted))")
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
            } else {
                ContentUnavailableView("Unavailable", systemImage: "lock", description: Text("Refresh the horse’s history to check sharing access."))
            }
        }
        .listStyle(.insetGrouped)
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground()
        .navigationTitle("Visit Summary").navigationBarTitleDisplayMode(.inline)
        .task(id: model.refreshID) { await model.loadSummary(identity) }
        .farrierFlowRefreshable { await model.loadSummary(identity, force: true) }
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
            if let photo {
                VStack {
                    SharedPhotoImage(model: model, photo: photo)
                    if model.photos[photo.path] == nil { Button("Retry") { Task { await model.loadPhoto(photo) } } }
                }
            } else { ContentUnavailableView("Photo Unavailable", systemImage: "lock") }
        }.frame(maxWidth: .infinity, maxHeight: .infinity).farrierFlowScreenBackground()
        .navigationTitle("Photo").navigationBarTitleDisplayMode(.inline)
        .task(id: model.refreshID) { await model.loadSummary(identity.summary) }
    }
}

struct SharedPhotoImage: View {
    let model: ClientCompanionModel
    let photo: SharedPhoto
    var thumbnail = false
    var body: some View {
        Group {
            if let data = model.photos[photo.path], let image = UIImage(data: data) {
                Image(uiImage: image).resizable()
                    .aspectRatio(contentMode: thumbnail ? .fill : .fit)
                    .accessibilityLabel("Shared visit photo")
            } else {
                if thumbnail {
                    Image(systemName: "photo").foregroundStyle(ColorTokens.textSecondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .accessibilityLabel("Photo Unavailable")
                } else {
                    Label("Unavailable", systemImage: "photo").frame(maxWidth: .infinity, minHeight: 100)
                }
            }
        }.task(id: model.refreshID) { await model.loadPhoto(photo) }.privacySensitive()
    }
}
