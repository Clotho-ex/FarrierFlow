import Foundation
import Observation
import SwiftData

struct ServiceArchiveReview {
    let name: String
    let horses: [HorseDetailSnapshot]
    let replacementChoices: [ServiceChoice]
    var resolutions: [PersistentIdentifier: ServiceDefaultResolution] = [:]

    var isReady: Bool { horses.allSatisfy { resolutions[$0.id] != nil } }
}

@MainActor
@Observable
final class ServiceDetailModel {
    private(set) var service: ServiceDetailSnapshot?
    private(set) var usage = RecordUsageSnapshot()
    private(set) var archiveReview: ServiceArchiveReview?
    var archiveAlert: FeatureAlert?
    var alert: FeatureAlert?

    func load(id: PersistentIdentifier, in context: ModelContext) {
        do {
            if let record = try context.existingModel(Service.self, for: id) {
                usage = try RecordUsageSnapshot(service: record)
                service = ServiceDetailSnapshot(service: record)
            } else {
                service = nil
                usage = RecordUsageSnapshot()
            }
        } catch {
            service = nil
            usage = RecordUsageSnapshot()
            alert = FeatureAlert(
                title: "Service Unavailable",
                message: "The service couldn’t be loaded. Try again."
            )
        }
    }

    func archive(in context: ModelContext, locale: Locale = .current) -> Bool {
        do {
            guard let id = service?.id,
                  let record = try context.existingModel(Service.self, for: id) else {
                alert = unavailableAlert
                return false
            }
            if !record.horsesUsingAsDefault.isEmpty {
                archiveReview = try makeArchiveReview(for: record, in: context, locale: locale)
                archiveAlert = nil
                return false
            }
            try RecordDeletionRules.archive(record, in: context)
            service = ServiceDetailSnapshot(service: record)
            return true
        } catch {
            alert = archiveFailureAlert
            return false
        }
    }

    func selectArchiveResolution(_ resolution: ServiceDefaultResolution?, for horseID: PersistentIdentifier) {
        archiveReview?.resolutions[horseID] = resolution
    }

    func selectArchiveResolutionForAll(_ resolution: ServiceDefaultResolution) {
        guard var review = archiveReview else { return }
        review.resolutions = Dictionary(uniqueKeysWithValues: review.horses.map { ($0.id, resolution) })
        archiveReview = review
    }

    func cancelArchiveReview() {
        archiveReview = nil
        archiveAlert = nil
    }

    func confirmArchive(in context: ModelContext, locale: Locale = .current) -> Bool {
        guard let review = archiveReview, review.isReady, let id = service?.id else { return false }
        do {
            guard let record = try context.existingModel(Service.self, for: id), !record.isArchived else {
                archiveAlert = unavailableAlert
                return false
            }
            do {
                try RecordDeletionRules.archive(record, resolving: review.resolutions, in: context)
            } catch RecordDeletionBlock.serviceHasHorseDefaults {
                archiveReview = try makeArchiveReview(for: record, in: context, locale: locale)
                archiveAlert = FeatureAlert(title: "Horse Defaults Changed",
                    message: "Review the current horse defaults before archiving this service.")
                return false
            } catch ServiceArchiveError.replacementUnavailable {
                archiveReview = try makeArchiveReview(for: record, in: context, locale: locale)
                archiveAlert = FeatureAlert(title: "Default Service Unavailable",
                    message: "Choose an active service or None before archiving.")
                return false
            }
            service = ServiceDetailSnapshot(service: record)
            cancelArchiveReview()
            return true
        } catch {
            archiveAlert = archiveFailureAlert
            return false
        }
    }

    private func makeArchiveReview(for service: Service, in context: ModelContext, locale: Locale) throws -> ServiceArchiveReview {
        let horses = service.horsesUsingAsDefault.map(HorseDetailSnapshot.init).sorted {
            $0.name.compare($1.name, options: .caseInsensitive, locale: locale) == .orderedAscending
        }
        let available = try context.fetch(FetchDescriptor<Service>()).filter { $0 !== service }
        let choices = ServiceRules.activeChoices(available, locale: locale)
        let choiceIDs = Set(choices.map(\.id))
        var review = ServiceArchiveReview(name: service.name, horses: horses, replacementChoices: choices)
        for horse in horses {
            switch archiveReview?.resolutions[horse.id] {
            case .clear: review.resolutions[horse.id] = .clear
            case .replace(let id) where choiceIDs.contains(id): review.resolutions[horse.id] = .replace(id)
            default: break
            }
        }
        return review
    }

    func reactivate(in context: ModelContext) -> Bool {
        do {
            guard let id = service?.id,
                  let record = try context.existingModel(Service.self, for: id) else {
                alert = unavailableAlert
                return false
            }
            if record.isArchived {
                record.isArchived = false
                try DomainGraphValidator.save(context)
            }
            service = ServiceDetailSnapshot(service: record)
            return true
        } catch {
            context.rollback()
            alert = FeatureAlert(
                title: "Couldn’t Reactivate Service",
                message: "The service remains archived. Try again."
            )
            return false
        }
    }

    func delete(
        in context: ModelContext,
        deleting: (Service, ModelContext) throws -> Void = { record, context in
            try RecordDeletionRules.delete(record, in: context)
        }
    ) -> Bool {
        guard let displayed = service else {
            alert = unavailableAlert
            return false
        }
        do {
            guard let record = try context.existingModel(Service.self, for: displayed.id) else {
                alert = unavailableAlert
                return false
            }
            try deleting(record, context)
            service = nil
            alert = nil
            return true
        } catch let block as RecordDeletionBlock {
            alert = block.alert
            return false
        } catch {
            alert = FeatureAlert(
                title: "Couldn’t Delete Service",
                message: "The service wasn’t deleted. Try again."
            )
            return false
        }
    }

    private var unavailableAlert: FeatureAlert {
        FeatureAlert(
            title: "Service Unavailable",
            message: "This service is no longer available."
        )
    }

    private var archiveFailureAlert: FeatureAlert {
        FeatureAlert(title: "Couldn’t Archive Service", message: "The service remains active. Try again.")
    }
}
