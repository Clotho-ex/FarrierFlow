import SwiftUI

extension EnvironmentValues {
    @Entry var selectedAppTab: Binding<AppTab>? = nil
    @Entry var appWorkflowActions: AppWorkflowActions? = nil
}

@MainActor @Observable
final class AppWorkflowActions {
    var selectedTab = AppTab.today
    var opensCompletedSchedule = false
    private(set) var appointmentSaveFeedback = false

    func openCompletedSchedule() {
        opensCompletedSchedule = true
        selectedTab = .schedule
    }

    func appointmentSaved() {
        appointmentSaveFeedback.toggle()
        AccessibilityNotification.Announcement(String(localized: "Appointment saved.")).post()
    }
}
