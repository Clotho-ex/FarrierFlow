import SwiftData
import SwiftUI

struct SharedVisitPublicationView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.modelContext) private var context
    @Environment(\.backupSync) private var backup
    @Environment(\.appClock) private var clock
    @Environment(\.locale) private var locale
    @Environment(PhotographLibrary.self) private var library
    let request: VisitSummaryRequest
    @State private var model = SharedVisitPublicationModel()
    @State private var attempt = 0

    var body: some View {
        VStack(spacing: 0) {
            reviewContent
            reviewActions
        }
        .background(Color(uiColor: .systemGroupedBackground).ignoresSafeArea())
        .navigationTitle("Review Sharing").navigationBarTitleDisplayMode(.inline)
        .task { await loadDestination() }
        .task(id: attempt) {
            guard attempt > 0 else { return }
            await model.publish(request, in: context.container, library: library, backup: backup, now: clock.now(), locale: locale)
        }
        .onDisappear { Task { await model.discard(backup: backup) } }
    }

    private var reviewContent: some View {
        List {
            Section {
                ForEach(request.source.horses.filter { request.selection.visitHorseIDs.contains($0.id) }) { horse in
                    includedContent(for: horse)
                }
            } header: {
                if !model.clientName.isEmpty {
                    VStack(alignment: .leading, spacing: 4) {
                        Text("To \(model.clientName)")
                            .font(.title2.bold())
                            .foregroundStyle(Color(uiColor: .label))
                            .accessibilityAddTraits(.isHeader)
                        Text(request.source.startedAt, format: .dateTime.day().month(.abbreviated).year())
                            .font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                    }
                    .textCase(nil)
                    .fixedSize(horizontal: false, vertical: true)
                }
            }
            if model.published {
                Label("Published", systemImage: "checkmark.circle.fill")
                    .font(.headline).foregroundStyle(ColorTokens.success)
                    .accessibilityIdentifier("summary-publish-success")
            }
            if let message = model.message {
                Text(message).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
            }
            if model.busy { ProgressView(attempt == 0 ? "Checking Access…" : "Publishing…") }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    @ViewBuilder private var reviewActions: some View {
        if !model.published, !model.busy, model.destination != nil || model.message != nil {
            VStack(spacing: 6) {
                if model.needsReview {
                    Button("Review Choices") { dismiss() }
                } else if model.destination != nil {
                    Text("Replaces any earlier version.")
                        .font(.footnote).foregroundStyle(ColorTokens.textSecondary)
                        .multilineTextAlignment(.center)
                        .fixedSize(horizontal: false, vertical: true)
                    Button { attempt += 1 } label: {
                        Text(attempt > 0 ? "Retry" : "Publish")
                            .frame(maxWidth: .infinity, minHeight: 32)
                    }
                    .controlSize(.regular)
                    .accessibilityIdentifier("summary-publish-confirm")
                } else if model.message != nil {
                    Button("Retry") { Task { await loadDestination() } }
                }
            }
            .farrierFlowPrimaryAction()
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.vertical, 8)
        }
    }

    private func includedContent(for horse: ClientVisitSummarySource.Horse) -> some View {
        let included = contentItems(for: horse)
        return VStack(alignment: .leading, spacing: 6) {
            Text(horse.name).font(Typography.recordTitle)
            VStack(alignment: .leading, spacing: 4) {
                if !included.isEmpty { Text(included.formatted(.list(type: .and, width: .short))) }
                if request.selection.includesNextAppointment, let next = horse.nextAppointment {
                    Text("Follow-up on \(next.startDate.formatted(Date.FormatStyle(date: .abbreviated, time: .omitted, timeZone: next.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current)))")
                }
            }.font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func contentItems(for horse: ClientVisitSummarySource.Horse) -> [String] {
        var items: [String] = []
        if !horse.wasServiced { items.append(String(localized: "Not serviced")) }
        items.append(contentsOf: horse.services)
        if request.selection.noteIDs.contains(horse.id) { items.append(String(localized: "Care note")) }
        let count = horse.photographs.filter { request.selection.photographIDs.contains($0.id) }.count
        if count == 1 { items.append(String(localized: "1 photo")) }
        if count > 1 { items.append(String(localized: "\(count) photos")) }
        return items
    }

    private func loadDestination() async {
        await model.load(request, in: context.container, backup: backup)
    }
}
