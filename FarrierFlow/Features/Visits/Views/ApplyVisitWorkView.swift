import SwiftData
import SwiftUI

struct ApplyVisitWorkView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.locale) private var locale
    @Environment(SubscriptionAccessModel.self) private var subscription

    @Bindable var model: VisitEditorModel
    @State private var selectedSource: VisitBatchWorkChoice?
    @State private var selectedTargets: [VisitBatchWorkChoice] = []
    @State private var showsRecipients = false

    var body: some View {
        let sources = model.batchWorkSourceChoices(locale: locale)
        let currentSource = sources.first { $0.id == selectedSource?.id && $0.isSelectable }
        let targets = currentSource.map { model.batchWorkTargetChoices(for: $0.id, locale: locale) } ?? []
        let needsReview = selectedSource != currentSource || selectedTargets.contains { !targets.contains($0) }
        Form {
            if needsReview {
                Section {
                    StatusNotice(
                        title: Text("Work Choices Changed"),
                        message: Text("Choose the source and horses again. No work was copied."),
                        tone: .warning
                    )
                    Button("Review Choices") { selectSource(nil) }
                }
            }
            if sources.isEmpty {
                ContentUnavailableView {
                    Label("No Work Available", systemImage: "rectangle.on.rectangle.slash")
                } description: {
                    Text("Record a valid Service for one horse before applying work.")
                }
            } else {
                sourceSection(sources)
                if let currentSource {
                    recordedWorkSection(for: currentSource)
                    targetSection(targets)
                }
            }
        }
        .farrierFlowScrollBackground()
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if !selectedTargets.isEmpty, !needsReview {
                recipientSummary(selectedTargets.map(\.recipient))
            }
        }
        .sheet(isPresented: $showsRecipients) {
            recipientReview(selectedTargets.map(\.recipient))
        }
        .navigationTitle("Apply Work to Horses")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") {
                    dismiss()
                }
                .tint(ColorTokens.textSecondary)
            }
            ToolbarItemGroup(placement: .bottomBar) {
                Spacer()
                Button(confirmationTitle) {
                    applyWork()
                }
                .farrierFlowPrimaryAction()
                .accessibilityHint("Marks the selected horses Serviced and adds independent copies of the recorded Services.")
                .accessibilityIdentifier("visit-batch-confirm")
                .disabled(!subscription.allowsMutations || selectedTargets.isEmpty || needsReview)
            }
        }
        .onAppear {
            guard selectedSource == nil else { return }
            let selectable = sources.filter(\.isSelectable)
            if !sources.contains(where: \.hasMatchingName) || selectable.count == 1 {
                selectSource(selectable.first)
            }
        }
        .alert(item: $model.alert) {
            Alert(title: Text($0.title), message: Text($0.message))
        }
    }

    private func recipientSummary(_ recipients: [VisitWorkRecipient]) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            Button {
                showsRecipients = true
            } label: {
                HStack(spacing: SpacingTokens.compact) {
                    if recipients.count == 1, let recipient = recipients.first {
                        Text(verbatim: recipient.displayName(locale: locale))
                            .lineLimit(2)
                    } else {
                        Text("\(recipients.count) selected horses")
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundStyle(ColorTokens.textSecondary)
                        .accessibilityHidden(true)
                }
                .font(Typography.recordTitle)
                .frame(minHeight: SpacingTokens.minimumTouchTarget)
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            .accessibilityHint("Review which horses will receive the copied work.")
            .accessibilityIdentifier("visit-batch-recipients")

            Text("Marks selected horses Serviced.")
                .font(Typography.recordMetadata)
                .foregroundStyle(ColorTokens.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("visit-batch-effect")
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, SpacingTokens.standard)
        .padding(.vertical, SpacingTokens.tight)
        .background(ColorTokens.background)
    }

    private func recipientReview(_ recipients: [VisitWorkRecipient]) -> some View {
        NavigationStack {
            List(recipients) { recipient in
                VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                    Text(verbatim: recipient.horseName)
                        .font(Typography.recordTitle)
                    ForEach(recipient.stableDetails) { detail in
                        Text(verbatim: detail.text(locale: locale))
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .combine)
            }
            .farrierFlowScrollBackground()
            .accessibilityIdentifier("visit-batch-recipient-list")
            .navigationTitle("Selected Horses")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showsRecipients = false }
                }
            }
        }
    }

    private var confirmationTitle: LocalizedStringResource {
        if selectedTargets.isEmpty {
            "Apply Work"
        } else if selectedTargets.count == 1 {
            "Apply to 1 Horse"
        } else {
            "Apply to \(selectedTargets.count) Horses"
        }
    }

    private func sourceSection(_ sources: [VisitBatchWorkChoice]) -> some View {
        let currentSelectionID = sources.first { $0 == selectedSource }?.id
        return Section {
            if sources.contains(where: \.hasMatchingName) {
                ForEach(displayGroups(sources)) { group in
                    if group.isBlocked {
                        blockedHorseGroup(group).accessibilityIdentifier("visit-batch-source-matching-horses")
                    } else {
                        groupHeading(group)
                        ForEach(group.choices) { source in
                            sourceButton(source, prominentValue: group.value(for: source, locale: locale))
                        }
                    }
                }
            } else {
                Picker("Copy Work From", selection: Binding(
                    get: { currentSelectionID },
                    set: { id in selectSource(sources.first { $0.id == id }) }
                )) {
                    if currentSelectionID == nil {
                        Text("Choose Source Horse").tag(nil as PersistentIdentifier?)
                            .disabled(true)
                    }
                    ForEach(sources) { source in
                        Text(source.horseName)
                            .tag(Optional(source.id))
                    }
                }
                .accessibilityHint("Choose the serviced horse whose recorded Services and prices will be copied.")
                .accessibilityIdentifier("visit-batch-source")
            }
        } header: {
            Text("Source Horse").recordSectionHeading()
        }
        .listRowBackground(ColorTokens.surface)
    }

    private func sourceButton(_ source: VisitBatchWorkChoice, prominentValue: String?) -> some View {
        let isSelected = selectedSource == source
        return Button {
            selectSource(source)
        } label: {
            HStack(spacing: SpacingTokens.compact) {
                horseLabel(source, prominentValue: prominentValue)
                    .frame(maxWidth: .infinity, alignment: .leading)
                if source.isSelectable {
                    Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 20))
                        .foregroundStyle(isSelected ? ColorTokens.brandActionText : ColorTokens.textSecondary)
                        .accessibilityHidden(true)
                }
            }
            .frame(minHeight: SpacingTokens.minimumTouchTarget)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .disabled(!source.isSelectable)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .accessibilityLabel(horseAccessibilityLabel(source))
        .accessibilityIdentifier("visit-batch-source-option-\(source.horseName)")
    }

    private func selectSource(_ source: VisitBatchWorkChoice?) {
        guard source != selectedSource else { return }
        selectedSource = source
        selectedTargets.removeAll()
    }

    private func recordedWorkSection(
        for source: VisitBatchWorkChoice
    ) -> some View {
        Section {
            ForEach(source.workItems) { workItem in
                LabeledContent(
                    workItem.serviceNameSnapshot,
                    value: formattedAmount(for: workItem)
                )
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(
                    "\(workItem.serviceNameSnapshot), \(formattedAmount(for: workItem))"
                )
                .accessibilityIdentifier(
                    "visit-batch-summary-\(workItem.serviceNameSnapshot)"
                )
            }
        } header: {
            Text("Recorded Work").recordSectionHeading()
        } footer: {
            Text("Service names and prices are copied exactly. Work Notes and photographs are not copied.")
        }
        .listRowBackground(ColorTokens.surface)
    }

    private func targetSection(_ targets: [VisitBatchWorkChoice]) -> some View {
        Section {
            ForEach(displayGroups(targets)) { group in
                if group.isBlocked {
                    blockedHorseGroup(group).accessibilityIdentifier("visit-batch-target-matching-horses")
                } else {
                    groupHeading(group)
                    ForEach(group.choices) { target in
                        targetRow(target, prominentValue: group.value(for: target, locale: locale))
                    }
                }
            }
        } header: {
            Text("Apply To").recordSectionHeading()
        } footer: {
            Text("Horses with an outcome, Work Notes, or recorded Services are never changed.")
        }
        .listRowBackground(ColorTokens.surface)
    }

    private func blockedHorseGroup(_ group: BatchChoiceGroup) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            if let horse = group.choices.first {
                if group.choices.count == 1 {
                    Text(verbatim: horse.horseName)
                        .font(Typography.recordTitle)
                } else {
                    Text("\(horse.horseName) · \(group.choices.count) matching records")
                        .font(Typography.recordTitle)
                }
            }
            Text("Rename these horses in Clients, then reopen Apply Work.")
                .foregroundStyle(ColorTokens.textSecondary)
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private func targetRow(_ target: VisitBatchWorkChoice, prominentValue: String?) -> some View {
        if let violation = target.violation {
            ineligibleTarget(target, violation: violation)
                .accessibilityIdentifier("visit-batch-target-ineligible-\(target.horseName)")
        } else {
            Toggle(isOn: targetSelection(for: target)) {
                if target.hasMatchingName || target.hasUnresolvedIdentity {
                    horseLabel(target, prominentValue: prominentValue)
                } else {
                    VStack(alignment: .leading, spacing: SpacingTokens.rowContent) {
                        Text(target.horseName)
                        Text("Not Started")
                            .font(Typography.recordMetadata)
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                }
            }
            .disabled(!target.isSelectable)
            .accessibilityLabel(horseAccessibilityLabel(target, showsPending: !target.hasMatchingName))
            .accessibilityValue(selectedTargets.contains(target) ? "Selected" : "Not Selected")
            .accessibilityIdentifier("visit-batch-target-\(target.horseName)")
        }
    }

    private func displayGroups(_ choices: [VisitBatchWorkChoice]) -> [BatchChoiceGroup] {
        let groups = Dictionary(grouping: choices) { choice in
            BatchChoiceGroup.Key(
                name: VisitHorseChoiceText.key(choice.horseName, locale: locale),
                blocked: choice.hasUnresolvedIdentity && choice.violation == nil
            )
        }
        return choices.compactMap { choice in
            let key = BatchChoiceGroup.Key(
                name: VisitHorseChoiceText.key(choice.horseName, locale: locale),
                blocked: choice.hasUnresolvedIdentity && choice.violation == nil
            )
            guard let group = groups[key], group.first?.id == choice.id else { return nil }
            return BatchChoiceGroup(id: key, choices: group)
        }
    }

    @ViewBuilder
    private func groupHeading(_ group: BatchChoiceGroup) -> some View {
        if let title = group.title(locale: locale) {
            Text(verbatim: title)
                .recordSectionHeading()
                .fixedSize(horizontal: false, vertical: true)
                .listRowSeparator(.hidden, edges: .bottom)
        }
    }

    @ViewBuilder
    private func ineligibleTarget(_ target: VisitBatchWorkChoice, violation: VisitBatchWorkViolation) -> some View {
        if target.hasMatchingName {
            VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                horseLabel(target)
                if !target.distinctions.contains(where: { $0.kind == .recordedWork }),
                   let work = target.distinction(.recordedWork, locale: locale) {
                    distinctionLabel(.init(kind: .recordedWork, value: work))
                }
                Text(targetExplanation(for: violation, outcome: target.horse.outcome))
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent(target.horseName) {
                Text(targetExplanation(for: violation, outcome: target.horse.outcome))
                    .foregroundStyle(ColorTokens.textSecondary)
            }
            .accessibilityElement(children: .combine)
        }
    }

    private func horseLabel(_ choice: VisitBatchWorkChoice, prominentValue: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            if let prominentValue {
                Text(verbatim: prominentValue)
                    .font(Typography.recordTitle)
                ForEach(Array(choice.distinctions.dropFirst())) { distinction in
                    Text(verbatim: distinctionSummary(distinction))
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            } else {
                Text(choice.horseName)
                    .font(Typography.recordTitle)
                ForEach(choice.distinctions) { distinction in
                    distinctionLabel(distinction)
                }
                if choice.hasUnresolvedIdentity {
                    Text("Matching Horse Record")
                        .font(Typography.recordMetadata)
                        .foregroundStyle(ColorTokens.textSecondary)
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func horseAccessibilityLabel(_ choice: VisitBatchWorkChoice, showsPending: Bool = false) -> Text {
        var phrases = [choice.horseName] + choice.distinctions.map(distinctionSummary)
        if choice.hasUnresolvedIdentity {
            phrases.append(String(localized: "Matching Horse Record", locale: locale))
        } else if showsPending {
            phrases.append(String(localized: "Not Started", locale: locale))
        }
        return Text(verbatim: phrases.formatted(.list(type: .and).locale(locale)))
    }

    private func distinctionSummary(_ distinction: VisitBatchWorkChoice.Distinction) -> String {
        var title = distinction.value == nil ? distinction.kind.emptyTitle : distinction.kind.title
        title.locale = locale
        let label = String(localized: title)
        guard let value = distinction.value else { return label }
        return String(localized: "\(label): \(value)", locale: locale)
    }

    private func distinctionLabel(_ distinction: VisitBatchWorkChoice.Distinction) -> some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            if let value = distinction.value {
                Text(verbatim: value)
                Text(distinction.kind.title)
                    .foregroundStyle(ColorTokens.textSecondary)
            } else {
                Text(distinction.kind.emptyTitle)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .font(Typography.recordMetadata)
    }

    private func targetSelection(
        for target: VisitBatchWorkChoice
    ) -> Binding<Bool> {
        Binding(
            get: { selectedTargets.contains(target) },
            set: { isSelected in
                selectedTargets.removeAll { $0.id == target.id }
                if isSelected {
                    selectedTargets.append(target)
                }
            }
        )
    }

    private func formattedAmount(for workItem: WorkItemDraft) -> String {
        MoneyFormatter.currency(
            minorUnits: workItem.amountMinorUnits,
            currencyCode: workItem.currencyCode,
            locale: locale
        )
            ?? String(localized: "Unavailable", locale: locale)
    }

    private func targetExplanation(
        for violation: VisitBatchWorkViolation, outcome: VisitOutcome
    ) -> LocalizedStringResource {
        switch violation {
        case .targetMustBePending:
            outcome.localizedTitle
        case .targetHasWorkNotes:
            "Already has Work Notes"
        case .targetHasRecordedWork:
            "Already has recorded Services"
        case .targetSelectionRequired,
             .duplicateTarget,
             .sourceSelectedAsTarget,
             .sourceHorseUnavailable,
             .sourceMustBeServiced,
             .sourceRequiresRecordedWork,
             .invalidSourceWork,
             .sourceContainsDeletedService,
             .sourceContainsArchivedService,
             .targetHorseUnavailable,
             .invalidResult:
            "Unavailable for batch work"
        }
    }

    private func applyWork() {
        guard subscription.allowsMutations, let selectedSource else { return }
        if model.applyReviewedWork(from: selectedSource, to: selectedTargets, locale: locale) {
            dismiss()
        }
    }
}

private struct BatchChoiceGroup: Identifiable {
    struct Key: Hashable {
        let name: String
        let blocked: Bool
    }

    let id: Key
    let choices: [VisitBatchWorkChoice]
    var isBlocked: Bool { id.blocked }

    private var sharedDistinction: VisitBatchWorkChoice.Distinction.Kind? {
        guard choices.count > 1, let first = choices.first,
              let kind = first.distinctions.first?.kind,
              choices.allSatisfy({
                  $0.isSelectable && $0.horseName == first.horseName
                      && $0.distinctions.first?.kind == kind && $0.distinctions.first?.value != nil
              })
        else { return nil }
        return kind
    }

    private var sharedService: WorkItemDraft? {
        guard sharedDistinction == .recordedWork, let first = choices.first?.workItems.first,
              choices.allSatisfy({ choice in
                  choice.workItems.count == 1 && choice.workItems.first?.serviceNameSnapshot == first.serviceNameSnapshot
                      && choice.workItems.first?.currencyCode == first.currencyCode
              })
        else { return nil }
        return first
    }

    func title(locale: Locale) -> String? {
        guard let first = choices.first, let kind = sharedDistinction else { return nil }
        var title = kind.title
        title.locale = locale
        let sharedValue = sharedService?.serviceNameSnapshot ?? String(localized: title)
        return String(localized: "\(first.horseName) · \(sharedValue)", locale: locale)
    }

    func value(for choice: VisitBatchWorkChoice, locale: Locale) -> String? {
        guard sharedDistinction != nil else { return nil }
        if sharedService != nil, let work = choice.workItems.first,
           let amount = MoneyFormatter.currency(
               minorUnits: work.amountMinorUnits, currencyCode: work.currencyCode, locale: locale,
               showsZeroAsComplimentary: false
           ) {
            return String(localized: "\(amount) \(work.currencyCode)", locale: locale)
        }
        return choice.distinctions.first?.value
    }
}
