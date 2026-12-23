import OSLog
import SwiftData
import SwiftUI

extension EnvironmentValues {
    @Entry var selectedAppTab: Binding<AppTab>? = nil
    @Entry var appWorkflowActions: AppWorkflowActions? = nil
}

@MainActor @Observable
final class AppWorkflowActions {
    private static let followUpQueueKey = "today.visitFollowUps.v1"
    private static let dismissedUnbookedFollowUpsKey = "schedule.dismissedUnbookedFollowUps.v1"
    private static let logger = Logger(subsystem: "com.farrierflow.yusufcan.FarrierFlow", category: "VisitFollowUp")

    @ObservationIgnored private let preferences: UserDefaults
    @ObservationIgnored private var dismissedVisitFollowUps: Set<UUID>
    var selectedTab = AppTab.today
    var opensCompletedSchedule = false
    private(set) var appointmentSaveFeedback = false
    private(set) var scheduleReselection = false
    private(set) var pendingVisitFollowUps: [UUID]
    private(set) var dismissedUnbookedFollowUps: Set<UnbookedFollowUpID>

    init(preferences: UserDefaults = .standard) {
        self.preferences = preferences
        let queue = preferences.dictionary(forKey: Self.followUpQueueKey)
        pendingVisitFollowUps = (queue?["pending"] as? [String] ?? []).compactMap(UUID.init(uuidString:))
        dismissedVisitFollowUps = Set((queue?["dismissed"] as? [String] ?? []).compactMap(UUID.init(uuidString:)))
        dismissedUnbookedFollowUps = preferences.data(forKey: Self.dismissedUnbookedFollowUpsKey)
            .flatMap { try? JSONDecoder().decode(Set<UnbookedFollowUpID>.self, from: $0) } ?? []
    }

    func selectTabFromTabBar(_ tab: AppTab) {
        if tab == .schedule, selectedTab == .schedule, !opensCompletedSchedule {
            scheduleReselection.toggle()
        }
        selectedTab = tab
    }

    func openCompletedSchedule() {
        opensCompletedSchedule = true
        selectedTab = .schedule
    }

    func queueVisitFollowUp(visitID: PersistentIdentifier, in container: ModelContainer) {
        do {
            let context = ModelContext(container)
            guard let visit = try context.existingModel(Visit.self, for: visitID),
                  visit.completedAt != nil, let id = visit.syncID else { return }
            guard !dismissedVisitFollowUps.contains(id), !pendingVisitFollowUps.contains(id) else { return }
            pendingVisitFollowUps.insert(id, at: 0)
            saveVisitFollowUps()
        } catch {
            Self.logger.error("Could not queue a completed visit follow-up: \(error, privacy: .private)")
        }
    }

    func dismissVisitFollowUp(_ id: UUID) {
        guard pendingVisitFollowUps.contains(id) else { return }
        pendingVisitFollowUps.removeAll { $0 == id }
        dismissedVisitFollowUps.insert(id)
        saveVisitFollowUps()
    }

    private func saveVisitFollowUps() {
        preferences.set([
            "pending": pendingVisitFollowUps.map(\.uuidString),
            "dismissed": dismissedVisitFollowUps.map(\.uuidString)
        ], forKey: Self.followUpQueueKey)
    }

    func dismissUnbookedFollowUp(_ id: UnbookedFollowUpID) {
        guard !dismissedUnbookedFollowUps.contains(id) else { return }
        let updated = dismissedUnbookedFollowUps.union([id])
        do {
            preferences.set(try JSONEncoder().encode(updated), forKey: Self.dismissedUnbookedFollowUpsKey)
            dismissedUnbookedFollowUps = updated
        } catch {
            Self.logger.error("Could not dismiss a schedule follow-up: \(error, privacy: .private)")
        }
    }

    func appointmentSaved() {
        appointmentSaveFeedback.toggle()
        AccessibilityNotification.Announcement(String(localized: "Appointment saved.")).post()
    }
}
