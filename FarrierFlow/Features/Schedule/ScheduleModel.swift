import Foundation
import Observation
import SwiftData

nonisolated enum ScheduleScope: Hashable {
    case scheduled, completed
}

struct ScheduleAppointment: Identifiable {
    let id: PersistentIdentifier
    let startDate: Date
    let summary: AppointmentRowSummary
    let serviceIDs: Set<PersistentIdentifier>
}

@MainActor
@Observable
final class ScheduleModel {
    private(set) var sections: [ScheduleSection] = []
    private(set) var services: [ServiceChoice] = []
    @ObservationIgnored private var unfilteredSections: [ScheduleSection] = []
    var alert: FeatureAlert?
    private var boundary = Date.distantPast
    private var scope = ScheduleScope.scheduled

    var reviewSections: [ScheduleSection] {
        scope == .scheduled ? sections.filter { $0.dayStart < boundary } : []
    }

    var currentSections: [ScheduleSection] {
        scope == .completed ? sections : sections.filter { $0.dayStart >= boundary }
    }

    var reviewCount: Int {
        reviewSections.reduce(0) { $0 + $1.appointments.count }
    }

    func load(
        in context: ModelContext,
        now: Date,
        calendar: Calendar,
        scope: ScheduleScope = .scheduled,
        serviceID: PersistentIdentifier? = nil
    ) {
        boundary = CalendarRules.scheduleBoundary(now: now, calendar: calendar)
        self.scope = scope
        let predicate: Predicate<Appointment> = scope == .completed
            ? #Predicate { $0.visit?.completedAt != nil }
            : #Predicate { $0.visit?.completedAt == nil }
        let descriptor = FetchDescriptor<Appointment>(
            predicate: predicate,
            sortBy: [SortDescriptor(\.startDate)]
        )

        do {
            // Visits are saved in separate contexts. Copy fresh values so retained rows
            // cannot keep a stale appointment-to-visit inverse after work is completed.
            let readContext = ModelContext(context.container)
            let appointments = try readContext.fetch(descriptor)
            var choices: [PersistentIdentifier: ServiceChoice] = [:]
            let rows = appointments.map { appointment in
                let referencedServices = scope == .completed
                    ? appointment.visit?.visitHorses.flatMap(\.workItems).compactMap(\.service) ?? []
                    : appointment.appointmentHorses.compactMap(\.resolvedPlannedService)
                for service in referencedServices {
                    choices[service.persistentModelID] = ServiceChoice(
                        id: service.persistentModelID, name: service.name,
                        defaultAmountMinorUnits: service.defaultAmountMinorUnits,
                        currencyCode: service.currencyCode
                    )
                }
                return ScheduleAppointment(
                    id: appointment.persistentModelID,
                    startDate: appointment.startDate,
                    summary: AppointmentRowSummary(appointment: appointment, reviewBoundary: boundary),
                    serviceIDs: Set(referencedServices.map(\.persistentModelID))
                )
            }
            services = choices.values.sorted {
                let order = $0.name.localizedStandardCompare($1.name)
                if order != .orderedSame { return order == .orderedAscending }
                if $0.defaultAmountMinorUnits != $1.defaultAmountMinorUnits {
                    return $0.defaultAmountMinorUnits < $1.defaultAmountMinorUnits
                }
                return $0.id < $1.id
            }
            let grouped = Dictionary(grouping: rows) { calendar.startOfDay(for: $0.startDate) }
            let days = scope == .completed ? grouped.keys.sorted(by: >) : grouped.keys.sorted()
            unfilteredSections = days.map { day in
                let appointments = grouped[day] ?? []
                return ScheduleSection(dayStart: day, appointments: scope == .completed ? Array(appointments.reversed()) : appointments)
            }
            applyServiceFilter(serviceID)
            alert = nil
        } catch {
            unfilteredSections = []
            sections = []
            services = []
            alert = FeatureAlert(
                title: "Couldn’t Load Schedule",
                message: "FarrierFlow couldn’t load scheduled appointments."
            )
        }
    }

    func applyServiceFilter(_ serviceID: PersistentIdentifier?) {
        guard let serviceID else {
            sections = unfilteredSections
            return
        }
        sections = unfilteredSections.compactMap { section in
            let appointments = section.appointments.filter { $0.serviceIDs.contains(serviceID) }
            guard !appointments.isEmpty else { return nil }
            return ScheduleSection(dayStart: section.dayStart, appointments: appointments)
        }
    }
}
