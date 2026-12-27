import SwiftData
import SwiftUI

nonisolated struct VisitPhotoHorseChoice: Hashable, Identifiable {
    let id: PersistentIdentifier
    let name: String
    let clientName: String?
    var recordedServices: [String] = []
    var plannedService: String? = nil
    var safetyNotes: String? = nil
    var workNotes: String? = nil
    var photographContext: PhotographHorseContext? = nil
    var isIdentityAmbiguous = false
    var recordingIdentity: VisitHorseRecordingIdentity? = nil
}

extension PhotographHorseContext {
    init?(recordingIdentity: VisitHorseRecordingIdentity?) {
        guard let identity = recordingIdentity, !identity.details.isEmpty else { return nil }
        let details = identity.details.compactMap { detail -> Detail? in
            switch detail.kind {
            case .client: nil
            case .plannedService: .init(kind: .plannedService, value: detail.value)
            case .safetyNotes: .init(kind: .safetyNotes, value: detail.value)
            }
        }
        self.init(clientName: identity.clientName, details: details)
    }
}

struct VisitPinnedHorseContext<Content: View>: View {
    @State private var contentHeight: CGFloat = 0
    @State private var showsFullDetails = false
    @ViewBuilder let content: () -> Content

    private let maximumHeaderHeight: CGFloat = 220

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ScrollView {
                content()
                    .onGeometryChange(for: CGFloat.self) { geometry in geometry.size.height } action: { height in
                        contentHeight = height
                    }
            }
            .frame(height: min(max(1, contentHeight), maximumHeaderHeight))
            .scrollBounceBehavior(.basedOnSize)
            if contentHeight > maximumHeaderHeight {
                Button("Full Horse Details") { showsFullDetails = true }
                    .font(.footnote.weight(.semibold))
                    .frame(minHeight: SpacingTokens.minimumTouchTarget)
                    .padding(.horizontal, SpacingTokens.standard)
                    .accessibilityIdentifier("visit-full-horse-details")
            }
        }
        .background(ColorTokens.background)
        .sheet(isPresented: $showsFullDetails) {
            NavigationStack {
                ScrollView { content() }
                    .farrierFlowScreenBackground()
                    .navigationTitle("Horse Details")
                    .navigationBarTitleDisplayMode(.inline)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) {
                            Button("Done") { showsFullDetails = false }
                        }
                    }
            }
        }
    }
}

nonisolated struct PhotographHorseContext: Hashable {
    let clientName: String?
    let details: [Detail]

    struct Detail: Hashable, Identifiable {
        enum Kind: Hashable {
            case recordedServices, plannedService, safetyNotes, workNotes

            var title: LocalizedStringResource {
                switch self {
                case .recordedServices: "Recorded Services"
                case .plannedService: "Planned Service"
                case .safetyNotes: "Safety Notes"
                case .workNotes: "Work Notes"
                }
            }

            var emptyTitle: LocalizedStringResource {
                switch self {
                case .recordedServices: "No Recorded Services"
                case .plannedService: "No Planned Service"
                case .safetyNotes: "No Safety Notes"
                case .workNotes: "No Work Notes"
                }
            }
        }

        let kind: Kind
        let value: String?
        var id: Kind { kind }

        func accessibilitySummary(locale: Locale) -> String {
            var title = value == nil ? kind.emptyTitle : kind.title
            title.locale = locale
            let label = String(localized: title)
            guard let value else { return label }
            return String(localized: "\(label): \(value)", locale: locale)
        }
    }
}

struct VisitAddPhotosRow: View {
    @Environment(\.locale) private var locale
    @State private var showsHorsePicker = false
    @State private var pendingChoice: VisitPhotoHorseChoice?
    let horses: [VisitPhotoHorseChoice]
    let selectHorse: (VisitPhotoHorseChoice) -> Void

    var body: some View {
        let candidates = horses.map { horse in
            PhotoHorseCandidate(horse: horse, title: menuTitle(for: horse), locale: locale)
        }
        let titleGroups = Dictionary(grouping: candidates, by: \.titleKey)
        Group {
            if titleGroups.values.contains(where: { $0.count > 1 }) || horses.contains(where: \.isIdentityAmbiguous) {
                Button { showsHorsePicker = true } label: { actionLabel }
            } else {
                Menu {
                    ForEach(candidates) { candidate in
                        Button(candidate.title) { selectHorse(horseForGallery(candidate.horse)) }
                            .accessibilityIdentifier("visit-add-photos-horse-\(candidate.horse.name)")
                    }
                } label: { actionLabel }
            }
        }
        .farrierFlowBorderedAction()
        .farrierFlowCardActionShape()
        .accessibilityHint("Choose the horse for these photos.")
        .accessibilityIdentifier("visit-add-photos")
        .sheet(isPresented: $showsHorsePicker, onDismiss: completeSelection) {
            horsePicker(candidates, titleGroups: titleGroups)
        }
    }

    private var actionLabel: some View {
        Label("Add Photos", systemImage: "plus")
            .visitActionLabel()
    }

    private func menuTitle(for horse: VisitPhotoHorseChoice) -> String {
        guard let clientName = horse.clientName else { return horse.name }
        return String(localized: "\(horse.name) · \(clientName)", locale: locale)
    }

    private func horseForGallery(
        _ horse: VisitPhotoHorseChoice, details: [PhotographHorseContext.Detail] = []
    ) -> VisitPhotoHorseChoice {
        let name = VisitHorseChoiceText.key(horse.name, locale: locale)
        guard !details.isEmpty || horses.contains(where: {
            $0.id != horse.id && VisitHorseChoiceText.key($0.name, locale: locale) == name
        }) else { return horse }
        var choice = horse
        let visibleDetails = details.isEmpty ? (horse.photographContext?.details ?? []) : details
        choice.photographContext = PhotographHorseContext(clientName: horse.clientName, details: visibleDetails)
        return choice
    }

    private func horsePicker(
        _ candidates: [PhotoHorseCandidate], titleGroups: [String: [PhotoHorseCandidate]]
    ) -> some View {
        let sections = candidates.compactMap { candidate -> PhotoHorseSection? in
            guard let group = titleGroups[candidate.titleKey], group.first?.id == candidate.id else { return nil }
            return PhotoHorseSection(leading: candidate, candidates: group)
        }
        return NavigationStack {
            List {
                ForEach(sections) { section in
                    Section {
                        ForEach(section.options) { option in
                            photoChoiceButton(option)
                        }
                    } header: {
                        if let sharedTitle = section.sharedTitle {
                            Text(verbatim: sharedTitle)
                                .recordSectionHeading()
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    } footer: {
                        if section.options.contains(where: \.isAmbiguous) {
                            Text("Rename the horses with matching details in Clients, then reopen Add Photos.")
                                .foregroundStyle(ColorTokens.textSecondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .accessibilityIdentifier("visit-add-photos-matching-details")
                        }
                    }
                    .listRowBackground(ColorTokens.recordSurface)
                }
            }
            .farrierFlowScrollBackground()
            .accessibilityIdentifier("visit-add-photos-horse-picker")
            .navigationTitle("Choose Horse")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel", role: .cancel) { showsHorsePicker = false }
                }
            }
        }
    }

    private func photoChoiceButton(_ option: PhotoHorseOption) -> some View {
        Button {
            pendingChoice = horseForGallery(option.candidate.horse, details: option.details)
            showsHorsePicker = false
        } label: {
            HStack(spacing: SpacingTokens.compact) {
                optionLabel(option)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if !option.isAmbiguous {
                    Image(systemName: "arrow.right")
                        .font(.system(size: 16, weight: .medium))
                        .foregroundStyle(ColorTokens.textSecondary)
                        .fixedSize()
                        .accessibilityHidden(true)
                }
            }
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .disabled(option.isAmbiguous)
        .accessibilityLabel(Text(verbatim: option.accessibilityLabel(locale: locale)))
        .accessibilityHint(Text("Opens photos for this horse."), isEnabled: !option.isAmbiguous)
        .accessibilityIdentifier("visit-add-photos-option-\(option.id)")
    }

    private func optionLabel(_ option: PhotoHorseOption) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            if option.isAmbiguous {
                Text("Matching Horse Record")
                    .font(Typography.recordTitle)
            } else if option.details.isEmpty {
                Text(verbatim: option.candidate.horse.name)
                    .font(Typography.recordTitle)
                if let clientName = option.candidate.horse.clientName {
                    Text(verbatim: clientName)
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            }
            ForEach(option.details) { detail in
                if let value = detail.value {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        Text(verbatim: value)
                            .font(option.isAmbiguous ? Typography.recordMetadata : Typography.recordTitle)
                        Text(detail.kind.title)
                            .font(Typography.recordMetadata)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                } else {
                    Text(detail.kind.emptyTitle)
                        .font(Typography.recordTitle)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func completeSelection() {
        guard let horse = pendingChoice else { return }
        pendingChoice = nil
        selectHorse(horse)
    }
}

private struct PhotoHorseSection: Identifiable {
    let id: String
    let sharedTitle: String?
    let options: [PhotoHorseOption]

    init(leading candidate: PhotoHorseCandidate, candidates: [PhotoHorseCandidate]) {
        id = candidate.titleKey
        sharedTitle = candidates.count > 1 ? candidate.title : nil
        let serviceKinds: [PhotographHorseContext.Detail.Kind] = [.recordedServices, .plannedService]
        let noteKinds: [PhotographHorseContext.Detail.Kind] = [.safetyNotes, .workNotes]
        let differingServices = Self.differences(in: serviceKinds, among: candidates)
        let matchingServices = Dictionary(grouping: candidates) { $0.keys(for: serviceKinds) }
        options = candidates.map { candidate in
            let servicePeers = matchingServices[candidate.keys(for: serviceKinds)] ?? []
            let differingNotes = Self.differences(in: noteKinds, among: servicePeers)
            let noteKey = candidate.keys(for: noteKinds)
            let sameNotes = servicePeers.count { $0.keys(for: noteKinds) == noteKey }
            let savedCue = candidate.horse.photographContext?.details.filter { $0.kind == .safetyNotes } ?? []
            let supportingDetails = (differingNotes + differingServices)
                .filter { kind in !savedCue.contains { $0.kind == kind } }
                .map { candidate.detail(for: $0) }
            return PhotoHorseOption(
                candidate: candidate,
                details: savedCue + supportingDetails,
                isAmbiguous: candidate.horse.isIdentityAmbiguous || (sameNotes > 1 && savedCue.isEmpty)
            )
        }
    }

    private static func differences(
        in kinds: [PhotographHorseContext.Detail.Kind], among candidates: [PhotoHorseCandidate]
    ) -> [PhotographHorseContext.Detail.Kind] {
        kinds.filter { kind in Set(candidates.map { $0.keys(for: [kind]) }).count > 1 }
    }
}

private struct PhotoHorseOption: Identifiable {
    let candidate: PhotoHorseCandidate
    let details: [PhotographHorseContext.Detail]
    let isAmbiguous: Bool
    var id: PersistentIdentifier { candidate.id }

    func accessibilityLabel(locale: Locale) -> String {
        var parts = [candidate.title]
        if isAmbiguous { parts.append(String(localized: "Matching Horse Record", locale: locale)) }
        parts += details.map { $0.accessibilitySummary(locale: locale) }
        return parts.formatted(.list(type: .and).locale(locale))
    }
}

private struct PhotoHorseCandidate: Identifiable {
    let horse: VisitPhotoHorseChoice
    let title: String
    let titleKey: String
    private let values: [PhotographHorseContext.Detail.Kind: String]
    private let comparisonKeys: [PhotographHorseContext.Detail.Kind: String]

    var id: PersistentIdentifier { horse.id }

    init(horse: VisitPhotoHorseChoice, title: String, locale: Locale) {
        self.horse = horse
        self.title = title
        titleKey = VisitHorseChoiceText.key(title, locale: locale)
        let recorded = TextNormalization.optional(horse.recordedServices.formatted(.list(type: .and).locale(locale)))
        let planned = horse.plannedService.flatMap(TextNormalization.optional)
        let recordedKey = VisitHorseChoiceText.key(recorded ?? "", locale: locale)
        let plannedKey = VisitHorseChoiceText.key(planned ?? "", locale: locale)
        let details: [PhotographHorseContext.Detail.Kind: String?] = [
            .recordedServices: recorded,
            .plannedService: recordedKey == plannedKey ? nil : planned,
            .safetyNotes: horse.safetyNotes.flatMap(TextNormalization.optional),
            .workNotes: horse.workNotes.flatMap(TextNormalization.optional)
        ]
        values = details.compactMapValues { $0 }
        comparisonKeys = values.mapValues { VisitHorseChoiceText.key($0, locale: locale) }
    }

    func detail(for kind: PhotographHorseContext.Detail.Kind) -> PhotographHorseContext.Detail {
        .init(kind: kind, value: values[kind])
    }

    func keys(for kinds: [PhotographHorseContext.Detail.Kind]) -> [String] {
        kinds.map { comparisonKeys[$0] ?? "" }
    }
}
