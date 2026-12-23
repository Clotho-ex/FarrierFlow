import Foundation
import SwiftData

extension FarrierFlowSchemaV6 {
    @Model
    final class AppointmentHorse: SyncRecordIdentifying {
        private(set) var syncID: UUID?

        func initializeSyncIdentity() {
            if syncID == nil { syncID = UUID() }
        }

        var appointment: Appointment?
        var horse: Horse?
        var plannedService: Service?

        init(syncID: UUID = UUID(), appointment: Appointment, horse: Horse) {
            self.syncID = syncID
            self.appointment = appointment
            self.horse = horse
        }
    }
}

extension AppointmentHorse {
    var resolvedPlannedService: Service? {
        plannedService ?? horse?.defaultService
    }
}
