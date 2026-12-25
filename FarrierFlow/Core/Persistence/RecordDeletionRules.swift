import Foundation
import SwiftData

nonisolated enum RecordDeletionBlock: Error, Equatable {
    case businessProfileCannotBeDeleted
    case serviceHasHorseDefaults

    var alert: FeatureAlert {
        switch self {
        case .businessProfileCannotBeDeleted:
            FeatureAlert(title: "Can’t Delete Business Profile", message: "Edit the existing business profile instead.")
        case .serviceHasHorseDefaults:
            FeatureAlert(title: "Can’t Archive Service", message: "Clear or replace every Horse default first.")
        }
    }
}

nonisolated enum ServiceDefaultResolution: Hashable {
    case clear
    case replace(PersistentIdentifier)
}

nonisolated enum ServiceArchiveError: Error, Equatable {
    case replacementUnavailable
}

@MainActor
enum RecordDeletionRules {
    static func delete(_ client: Client, in context: ModelContext) throws {
        try RecordDeletionPlan.execute(.client(client.persistentModelID), in: context)
    }

    static func delete(_ barn: Barn, in context: ModelContext) throws {
        try RecordDeletionPlan.execute(.barn(barn.persistentModelID), in: context)
    }

    static func delete(_ horse: Horse, in context: ModelContext) throws {
        try RecordDeletionPlan.execute(.horse(horse.persistentModelID), in: context)
    }

    static func delete(_ appointment: Appointment, in context: ModelContext) throws {
        try RecordDeletionPlan.execute(.appointment(appointment.persistentModelID), in: context)
    }

    static func delete(_ visit: Visit, in context: ModelContext) throws {
        try RecordDeletionPlan.execute(.visit(visit.persistentModelID), in: context)
    }

    static func delete(
        _ appointmentHorse: AppointmentHorse,
        in context: ModelContext
    ) throws {
        try persistDeletion(in: context) {
            context.delete(appointmentHorse)
        }
    }

    static func archive(
        _ service: Service,
        resolving defaults: [PersistentIdentifier: ServiceDefaultResolution] = [:],
        in context: ModelContext
    ) throws {
        let horses = service.horsesUsingAsDefault
        guard Set(horses.map(\.persistentModelID)) == Set(defaults.keys) else {
            throw RecordDeletionBlock.serviceHasHorseDefaults
        }

        var replacements: [PersistentIdentifier: Service] = [:]
        for resolution in Set(defaults.values) {
            guard case .replace(let id) = resolution else { continue }
            guard id != service.persistentModelID,
                  let replacement = try context.existingModel(Service.self, for: id),
                  !ServiceRules.activeChoices([replacement]).isEmpty else {
                throw ServiceArchiveError.replacementUnavailable
            }
            replacements[id] = replacement
        }

        do {
            for horse in horses {
                switch defaults[horse.persistentModelID] {
                case .clear: horse.defaultService = nil
                case .replace(let id): horse.defaultService = replacements[id]
                case nil: throw RecordDeletionBlock.serviceHasHorseDefaults
                }
            }
            service.isArchived = true
            try DomainGraphValidator.save(context)
        } catch {
            context.rollback()
            throw error
        }
    }

    static func delete(_ service: Service, in context: ModelContext) throws {
        try RecordDeletionPlan.execute(.service(service.persistentModelID), in: context)
    }

    static func delete(_ workItem: WorkItem, in context: ModelContext) throws {
        try RecordDeletionPlan.execute(.workItem(workItem.persistentModelID), in: context)
    }

    static func delete(
        _ businessProfile: BusinessProfile,
        in context: ModelContext
    ) throws {
        throw RecordDeletionBlock.businessProfileCannotBeDeleted
    }

    private static func persistDeletion(
        in context: ModelContext,
        _ mutation: () -> Void
    ) throws {
        mutation()
        do {
            try DomainGraphValidator.save(context)
        } catch {
            context.rollback()
            throw error
        }
    }
}
