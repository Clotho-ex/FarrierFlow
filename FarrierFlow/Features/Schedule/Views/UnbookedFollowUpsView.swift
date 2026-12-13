import SwiftData
import SwiftUI

struct UnbookedFollowUpsView: View {
    @Environment(\.appClock) private var appClock
    @Environment(\.calendar) private var calendar
    @Environment(\.modelContext) private var context
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SubscriptionAccessModel.self) private var subscription
    @State private var model = UnbookedFollowUpsModel()
    @State private var booking: Booking?
    @State private var today = Date.distantPast
    @State private var nextDay: Date?

    private struct Booking: Identifiable {
        let id = UUID()
        let seed: NextAppointmentSeed
    }

    var body: some View {
        Group {
            if model.hasLoadFailure {
                ContentUnavailableView {
                    Label("Follow-ups Unavailable", systemImage: "calendar.badge.exclamationmark")
                } description: {
                    Text("The current work and bookings couldn’t be verified.")
                } actions: {
                    Button("Retry", action: reload)
                }
            } else if model.rows.isEmpty {
                ContentUnavailableView {
                    Label("No Unbooked Follow-ups", systemImage: "calendar.badge.checkmark")
                } description: {
                    Text("No horses with completed service history have an unbooked follow-up suggested through the next seven days.")
                }
            } else {
                List {
                    followUpSection("Past suggested dates", rows: model.rows.filter { $0.suggestedStart < today })
                    followUpSection("Due within seven days", rows: model.rows.filter { $0.suggestedStart >= today })
                }
                .listSectionSpacing(.custom(SpacingTokens.standard))
                .farrierFlowScrollBackground()
            }
        }
        .farrierFlowScreenBackground()
        .navigationTitle("Follow-ups")
        .toolbarTitleDisplayMode(.inline)
        .sheet(item: $booking, onDismiss: reload) { booking in
            AppointmentEditorView(seed: booking.seed)
        }
        .onAppear(perform: reload)
        .onChange(of: scenePhase) { _, phase in if phase == .active { reload() } }
        .onChange(of: calendar) { _, _ in reload() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.significantTimeChangeNotification)) { _ in reload() }
        .onReceive(ModelSaveChanges.publisher(in: context.container, entities: [
            "Horse", "Barn", "Client", "Appointment", "AppointmentHorse", "Visit", "VisitHorse", "WorkItem"
        ])) { reload() }
        .task(id: nextDay) {
            guard let nextDay else { return }
            let delay = nextDay.timeIntervalSince(appClock.now())
            guard delay > 0 else { reload(); return }
            do { try await Task.sleep(for: .seconds(delay)) }
            catch { return }
            guard !Task.isCancelled else { return }
            reload()
        }
        .alert(item: $model.alert) { Alert(title: Text($0.title), message: Text($0.message)) }
    }

    @ViewBuilder
    private func followUpSection(_ title: LocalizedStringKey, rows: [UnbookedFollowUp]) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows) { row in
                    Button {
                        if let seed = model.makeSeed(for: row.id, in: context, now: appClock.now(), calendar: calendar) {
                            booking = Booking(seed: seed)
                        }
                    } label: {
                        HStack(spacing: SpacingTokens.compact) {
                            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                                Text(verbatim: row.horseName)
                                    .font(Typography.recordTitle)
                                    .foregroundStyle(ColorTokens.textPrimary)
                                Text("\(Text(FollowUpTiming(suggestedStart: row.suggestedStart, now: today, calendar: calendar).title)) · \(row.suggestedStart, format: .dateTime.day().month().year())")
                                    .foregroundStyle(ColorTokens.textPrimary)
                                Text(verbatim: "\(row.clientName) · \(row.barnName)")
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            if subscription.allowsMutations {
                                Image(systemName: "chevron.forward")
                                    .font(.footnote.weight(.semibold))
                                    .accessibilityHidden(true)
                            }
                        }
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                        .padding(.vertical, SpacingTokens.compact)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!subscription.allowsMutations)
                    .accessibilityHint("Opens an editable appointment draft. Nothing is booked until you save.")
                    .accessibilityIdentifier("unbooked-follow-up-\(row.horseName)")
                }
            } header: { Text(title) } footer: {
                if rows.last?.id == model.rows.last?.id {
                    Text("Based on completed services and saved intervals. Horses with unfinished appointments or visits are excluded.")
                }
            }
            .listRowBackground(ColorTokens.surface)
        }
    }

    private func reload() {
        let now = appClock.now()
        today = calendar.startOfDay(for: now)
        nextDay = CalendarRules.dayInterval(containing: now, calendar: calendar).end
        model.load(in: context, now: now, calendar: calendar)
    }
}
