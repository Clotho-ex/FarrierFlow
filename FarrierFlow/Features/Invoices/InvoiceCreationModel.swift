import Foundation
import Observation
import OSLog
import SwiftData

nonisolated enum InvoiceCreationLoadState: Equatable {
    case loading
    case loaded
    case failed
}

nonisolated struct InvoiceSelectionSummary: Equatable {
    let visitCount: Int
    let recordedServiceCount: Int
    let totalMinorUnits: Int64
    let currencyCode: String
}

@MainActor
@Observable
final class InvoiceCreationModel {
    private static let logger = Logger(
        subsystem: Bundle.main.bundleIdentifier ?? "FarrierFlow",
        category: "InvoiceCreation"
    )

    let clientID: PersistentIdentifier
    private let initiallySelectedVisitID: PersistentIdentifier?
    private let recipientVisitID: PersistentIdentifier?
    var draft: InvoiceCreationDraft?
    private(set) var recipient: InvoiceRecipient?
    var clientName: String? { recipient?.name }
    private(set) var visitChoices: [InvoiceVisitChoice] = []
    private(set) var hasValidBusinessProfile = false
    private(set) var loadState: InvoiceCreationLoadState = .loading
    private(set) var isGenerating = false
    private var capturedDefaultDueDays = InvoiceDateRules.standardDueDays
    private var derivedDueDate: Date?
    var alert: FeatureAlert?

    var areAllVisitsSelected: Bool {
        !visitChoices.isEmpty && draft?.selectedVisitIDs == Set(visitChoices.map(\.id))
    }

    var canGenerate: Bool {
        guard
            loadState == .loaded,
            hasValidBusinessProfile,
            recipient?.isAmbiguous == false,
            !isGenerating,
            let draft,
            InputLimits.fits(draft.note, maximum: InputLimits.notes),
            selectionSummary != nil
        else {
            return false
        }
        return draft.selectedVisitIDs.isSubset(of: Set(visitChoices.map(\.id)))
    }

    var selectionSummary: InvoiceSelectionSummary? {
        guard let draft else {
            return nil
        }
        let selectedChoices = visitChoices.filter {
            draft.selectedVisitIDs.contains($0.id)
        }
        guard !selectedChoices.isEmpty,
              let currencyCode = selectedChoices.first?.currencyCode,
              selectedChoices.allSatisfy({ $0.currencyCode == currencyCode }),
              let total = try? InvoiceDomainRules.checkedTotal(
                  selectedChoices.map(\.subtotalMinorUnits)
              )
        else {
            return nil
        }
        return InvoiceSelectionSummary(
            visitCount: selectedChoices.count,
            recordedServiceCount: selectedChoices.reduce(0) {
                $0 + $1.eligibleWorkItemCount
            },
            totalMinorUnits: total,
            currencyCode: currencyCode
        )
    }

    init(
        clientID: PersistentIdentifier,
        initiallySelectedVisitID: PersistentIdentifier? = nil,
        usesVisitRecipientContext: Bool = false
    ) {
        self.clientID = clientID
        self.initiallySelectedVisitID = initiallySelectedVisitID
        recipientVisitID = usesVisitRecipientContext ? initiallySelectedVisitID : nil
    }

    func load(
        in context: ModelContext,
        now: Date = .now,
        locale: Locale = .current
    ) {
        loadState = .loading
        do {
            guard let client = try context.existingModel(Client.self, for: clientID) else {
                throw InvoiceGenerationError.clientUnavailable
            }
            let choices = try InvoiceEligibilityRules.choices(
                for: clientID,
                in: context
            )
            let profile = try currentBusinessProfile(in: context)
            let hasValidBusinessProfile = profile.map { isValid($0) } ?? false
            recipient = try InvoiceRecipient.current(for: client, in: context, locale: locale, visitID: recipientVisitID)
            visitChoices = choices
            self.hasValidBusinessProfile = hasValidBusinessProfile

            if var draft {
                draft.selectedVisitIDs.formIntersection(Set(choices.map(\.id)))
                self.draft = draft
            } else {
                let suggestedDays = hasValidBusinessProfile ? profile?.defaultInvoiceDueDays : nil
                capturedDefaultDueDays = suggestedDays ?? InvoiceDateRules.standardDueDays
                self.draft = InvoiceCreationDraft(
                    clientID: clientID,
                    selectedVisitIDs: initiallySelectedVisitID.map { visitID in
                        choices.contains(where: { $0.id == visitID }) ? [visitID] : []
                    } ?? [],
                    invoiceDate: now,
                    dueDate: nil,
                    note: hasValidBusinessProfile
                        ? profile?.defaultInvoiceNote ?? ""
                        : ""
                )
            }
            alert = nil
            loadState = .loaded
        } catch {
            loadState = .failed
            recipient = nil
            visitChoices = []
            hasValidBusinessProfile = false
            alert = nil
            Self.logger.error("Failed to load invoice creation: \(error, privacy: .private)")
        }
    }

    func toggleVisit(_ visitID: PersistentIdentifier) {
        guard
            var draft,
            visitChoices.contains(where: { $0.id == visitID })
        else {
            return
        }
        if draft.selectedVisitIDs.contains(visitID) {
            draft.selectedVisitIDs.remove(visitID)
        } else {
            draft.selectedVisitIDs.insert(visitID)
        }
        self.draft = draft
    }

    func selectAll() {
        setAllVisitsSelected(true)
    }

    func setAllVisitsSelected(_ selected: Bool) {
        guard var draft else { return }
        draft.selectedVisitIDs = selected ? Set(visitChoices.map(\.id)) : []
        self.draft = draft
    }

    func updateInvoiceDate(_ date: Date, calendar: Calendar = .current) {
        guard var draft else { return }
        let wasAutomaticallyDerived = draft.dueDate == derivedDueDate
            && derivedDueDate != nil
        draft.invoiceDate = date
        if wasAutomaticallyDerived {
            derivedDueDate = try? InvoiceDateRules.defaultDueDate(
                for: date,
                days: capturedDefaultDueDays,
                calendar: calendar
            )
            draft.dueDate = derivedDueDate
        }
        self.draft = draft
    }

    func setDueDateEnabled(_ enabled: Bool, calendar: Calendar = .current) {
        guard var draft else { return }
        if enabled {
            derivedDueDate = try? InvoiceDateRules.defaultDueDate(
                for: draft.invoiceDate,
                days: capturedDefaultDueDays,
                calendar: calendar
            )
            draft.dueDate = derivedDueDate
        } else {
            draft.dueDate = nil
            derivedDueDate = nil
        }
        self.draft = draft
    }

    func updateDueDate(_ date: Date) {
        guard var draft else { return }
        draft.dueDate = date
        derivedDueDate = nil
        self.draft = draft
    }

    @discardableResult
    func generate(
        in context: ModelContext,
        locale: Locale = .current,
        analyticsClient: any AnalyticsClient = NoOpAnalyticsClient(),
        deviceIDProvider: @Sendable () throws -> UUID = { try SyncDeviceIdentity.loadOrCreate() }
    ) -> PersistentIdentifier? {
        guard let draft, canGenerate else {
            return nil
        }

        // Time can pass between reviewing the recipient and generating the invoice.
        // Verify the current saved identity before any invoice snapshot is written.
        let savedContext = ModelContext(context.container)
        do {
            guard let client = try savedContext.existingModel(Client.self, for: clientID),
                  try InvoiceRecipient.current(for: client, in: savedContext, locale: locale, visitID: recipientVisitID) == recipient else {
                load(in: savedContext, locale: locale)
                alert = FeatureAlert(title: "Client Details Changed",
                    message: "Review the client’s details before generating this invoice.")
                return nil
            }
        } catch {
            alert = FeatureAlert(title: "Couldn’t Generate Invoice",
                message: "Your visit selection is unchanged. Try again.")
            return nil
        }
        isGenerating = true
        defer { isGenerating = false }

        do {
            let invoiceID = try InvoiceGenerationUseCase.generate(draft, in: context, deviceIDProvider: deviceIDProvider)
            alert = nil
            analyticsClient.track(.invoiceCreated)
            return invoiceID
        } catch InvoiceGenerationError.notDesignatedInvoicingPhone {
            alert = FeatureAlert(
                title: LocalizedStringResource("backupSync.invoicePhone.required.title", defaultValue: "Invoice phone required"),
                message: LocalizedStringResource("backupSync.invoicePhone.required.message", defaultValue: "This business uses one invoicing iPhone. Open Backup & Sync to choose this phone.")
            )
            return nil
        } catch InvoiceGenerationError.invoicingAuthorityUnavailable {
            alert = FeatureAlert(
                title: LocalizedStringResource("backupSync.invoicePhone.unavailable.title", defaultValue: "Invoice phone unavailable"),
                message: LocalizedStringResource("backupSync.invoicePhone.unavailable.message", defaultValue: "FarrierFlow couldn’t check this iPhone’s invoice setting. Open Backup & Sync and try again.")
            )
            return nil
        } catch {
            alert = FeatureAlert(
                title: "Couldn’t Generate Invoice",
                message: "Your visit selection is unchanged. Try again."
            )
            return nil
        }
    }

    private func currentBusinessProfile(
        in context: ModelContext
    ) throws -> BusinessProfile? {
        var descriptor = FetchDescriptor<BusinessProfile>()
        descriptor.fetchLimit = 2
        let profiles = try context.fetch(descriptor)
        return profiles.count == 1 ? profiles.first : nil
    }

    private func isValid(_ profile: BusinessProfile) -> Bool {
        guard profile.nextInvoiceNumber > 0 else {
            return false
        }
        guard let values = try? BusinessProfileRules.validated(
            BusinessProfileDraft(
                name: profile.name,
                phone: profile.phone ?? "",
                email: profile.email ?? "",
                address: profile.address ?? "",
                defaultInvoiceNote: profile.defaultInvoiceNote ?? "",
                defaultAppointmentDurationMinutes: profile.defaultAppointmentDurationMinutes,
                defaultInvoiceDueDays: profile.defaultInvoiceDueDays,
                currencyCode: profile.currencyCode
            )
        ) else {
            return false
        }
        return values.name == profile.name
            && values.phone == profile.phone
            && values.email == profile.email
            && values.address == profile.address
            && values.defaultInvoiceNote == profile.defaultInvoiceNote
            && values.defaultAppointmentDurationMinutes
                == profile.defaultAppointmentDurationMinutes
            && values.defaultInvoiceDueDays == profile.defaultInvoiceDueDays
            && values.currencyCode == profile.currencyCode
    }
}
