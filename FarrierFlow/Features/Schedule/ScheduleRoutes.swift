import SwiftData

enum ScheduleRoute: Hashable {
    case detail(PersistentIdentifier)
    case recordWork(PersistentIdentifier)
    case reschedule(PersistentIdentifier)
}

nonisolated enum AppointmentDetailAction {
    case recordWork
    case reschedule
}
