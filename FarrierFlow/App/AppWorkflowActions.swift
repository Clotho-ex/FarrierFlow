import SwiftUI

extension EnvironmentValues {
    @Entry var selectedAppTab: Binding<AppTab>? = nil
    @Entry var openCompletedSchedule: @MainActor () -> Void = {}
    @Entry var appointmentSaved: @MainActor () -> Void = {}
}
