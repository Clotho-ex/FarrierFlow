import Foundation
import Observation
import SwiftData

nonisolated enum FollowUpTiming: Equatable {
    case past(days: Int)
    case today
    case upcoming(days: Int)

    init(suggestedStart: Date, now: Date, calendar: Calendar) {
        let days = calendar.dateComponents([.day], from: calendar.startOfDay(for: now),
            to: calendar.startOfDay(for: suggestedStart)).day ?? 0
        if days < 0 { self = .past(days: -days) }
        else if days > 0 { self = .upcoming(days: days) }
        else { self = .today }
    }

    var title: LocalizedStringResource {
        switch self {
        case .past(let days): "Suggested \(days) days ago"
        case .today: "Suggested today"
        case .upcoming(let days): "Due in \(days) days"
        }
    }
}

nonisolated struct UnbookedFollowUpReference: Equatable {
    let horseID: PersistentIdentifier
    let barnID: PersistentIdentifier
    let clientID: PersistentIdentifier
    let service: CompletedVisitRecency
    let intervalWeeks: Int
    let suggestedStart: Date
}

struct UnbookedFollowUp: Identifiable {
    let reference: UnbookedFollowUpReference
    let horseName: String
    let clientName: String
    let barnName: String
    var id: PersistentIdentifier { reference.horseID }
    var suggestedStart: Date { reference.suggestedStart }
    var lastServiceDate: Date { reference.service.startedAt }
    var intervalWeeks: Int { reference.intervalWeeks }
}

@MainActor
enum UnbookedFollowUpRules {
    enum ReadError: Error { case invalidMembership }

    static func candidate(for horse: Horse, calendar: Calendar) throws -> UnbookedFollowUp? {
        guard let barn = horse.currentBarn, let client = horse.client else { return nil }
        for membership in horse.appointmentHorses {
            guard membership.horse === horse, let appointment = membership.appointment,
                  appointment.appointmentHorses.contains(where: { $0 === membership }) else {
                throw ReadError.invalidMembership
            }
            // Past unresolved bookings belong in the review queue too.
            if appointment.visit?.completedAt == nil { return nil }
        }
        var latest: CompletedVisitRecency?
        var sourceStart: Date?
        for membership in horse.visitHorses {
            guard membership.horse === horse, let visit = membership.visit,
                  visit.visitHorses.contains(where: { $0 === membership }) else {
                throw ReadError.invalidMembership
            }
            guard let completedAt = visit.completedAt else { return nil }
            guard let recency = CompletedVisitRecency(visitID: visit.persistentModelID,
                startedAt: visit.startedAt, completedAt: completedAt),
                  let outcome = VisitOutcome(rawValue: membership.outcomeRawValue), outcome != .pending else {
                throw ReadError.invalidMembership
            }
            guard outcome == .serviced else { continue }
            guard !membership.workItems.isEmpty,
                  membership.workItems.allSatisfy({ $0.visitHorse === membership }) else {
                throw ReadError.invalidMembership
            }
            if latest == nil || latest.map({ CompletedVisitRecency.precedes(recency, $0,
                sourceVisitID: $0.visitID) }) == true {
                latest = recency
                sourceStart = visit.appointment?.startDate ?? visit.startedAt
            }
        }
        guard let latest, let sourceStart,
              let suggested = NextAppointmentSuggestionRules.suggestedStart(
                visitStartedAt: latest.startedAt, intervalWeeks: horse.appointmentIntervalWeeks,
                sourceAppointmentStart: sourceStart, calendar: calendar) else { return nil }
        return UnbookedFollowUp(reference: UnbookedFollowUpReference(
            horseID: horse.persistentModelID, barnID: barn.persistentModelID,
            clientID: client.persistentModelID, service: latest,
            intervalWeeks: horse.appointmentIntervalWeeks, suggestedStart: suggested),
            horseName: horse.name, clientName: client.name, barnName: barn.name)
    }

    static func isCurrent(_ reference: UnbookedFollowUpReference,
                          in container: ModelContainer, calendar: Calendar) throws -> Bool {
        let context = ModelContext(container)
        guard let horse = try context.existingModel(Horse.self, for: reference.horseID) else { return false }
        return try candidate(for: horse, calendar: calendar)?.reference == reference
    }
}

@MainActor
@Observable
final class UnbookedFollowUpsModel {
    private(set) var rows: [UnbookedFollowUp] = []
    private(set) var hasLoadFailure = false
    var alert: FeatureAlert?

    func load(in context: ModelContext, now: Date, calendar: Calendar) {
        do {
            let readContext = ModelContext(context.container)
            let today = calendar.startOfDay(for: now)
            guard let end = calendar.date(byAdding: .day, value: 8, to: today) else {
                throw UnbookedFollowUpRules.ReadError.invalidMembership
            }
            rows = try readContext.fetch(FetchDescriptor<Horse>()).compactMap {
                try UnbookedFollowUpRules.candidate(for: $0, calendar: calendar)
            }.filter { $0.suggestedStart < end }.sorted {
                if $0.suggestedStart != $1.suggestedStart { return $0.suggestedStart < $1.suggestedStart }
                let order = $0.horseName.localizedStandardCompare($1.horseName)
                if order != .orderedSame { return order == .orderedAscending }
                return $0.id < $1.id
            }
            hasLoadFailure = false
        } catch {
            rows = []
            hasLoadFailure = true
        }
    }

    func makeSeed(for horseID: PersistentIdentifier, in context: ModelContext,
                  now: Date, calendar: Calendar) -> NextAppointmentSeed? {
        load(in: context, now: now, calendar: calendar)
        guard !hasLoadFailure, let row = rows.first(where: { $0.id == horseID }) else {
            alert = FeatureAlert(title: "Follow-up Unavailable",
                message: "This horse’s work or booking has changed. Review the updated follow-ups before scheduling.")
            return nil
        }
        return NextAppointmentSeed(barnID: row.reference.barnID, horseIDs: [row.id],
            startDate: NextAppointmentSuggestionRules.editorStart(groupSuggestion: row.suggestedStart,
                now: now, calendar: calendar), hasFollowUpSuggestion: true, unbookedFollowUp: row.reference,
            originalSuggestedStart: row.suggestedStart < now ? row.suggestedStart : nil)
    }
}
