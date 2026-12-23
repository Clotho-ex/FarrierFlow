import SwiftUI

struct AppExperienceView: View {
    @Environment(\.appExperience) private var experience
    var body: some View {
        NavigationStack {
            List {
                Section {
                    VStack(alignment: .leading, spacing: SpacingTokens.related) {
                        Text("How will you use FarrierFlow?")
                            .font(.title2.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("You can switch later in Settings.")
                            .foregroundStyle(ColorTokens.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }.listRowBackground(Color.clear).listRowSeparator(.hidden)
                Section {
                    roleButton(.farrier, title: "I’m a Farrier", detail: "Manage visits, appointments and your business.",
                               symbol: "wrench.and.screwdriver", identifier: "choose-farrier")
                    roleButton(.horseOwner, title: "I’m a Horse Owner", detail: "See records shared privately by your farrier.",
                               symbol: "figure.equestrian.sports", identifier: "choose-horse-owner")
                }.listRowBackground(ColorTokens.surface)
            }
            .listSectionSpacing(.custom(SpacingTokens.related))
            .farrierFlowScrollBackground()
            .navigationTitle("Welcome")
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func roleButton(_ role: AppExperience, title: LocalizedStringKey, detail: LocalizedStringKey,
                            symbol: String, identifier: String) -> some View {
        Button { experience?.choose(role) } label: {
            HStack(spacing: SpacingTokens.related) {
                Label {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        Text(title).font(.headline)
                        Text(detail).font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
                    }
                    .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: symbol).accessibilityHidden(true)
                }
                Spacer(minLength: 0)
                Image(systemName: "chevron.right")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(ColorTokens.brandActionText)
                    .accessibilityHidden(true)
            }
            .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget, alignment: .leading)
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier(identifier)
    }
}

struct AppExperienceSettingsView: View {
    @Environment(\.appExperience) private var experience
    @Environment(\.backupSync) private var backup
    @State private var isSyncingAppointments = false
    @State private var confirmsUnsyncedSwitch = false
    var body: some View {
        Form {
            Section {
                modeButton(.farrier, title: "Farrier", subtitle: nil, symbol: "wrench.and.screwdriver", identifier: "switch-farrier")
                modeButton(.horseOwner, title: "Horse Owner", subtitle: "View records shared by your farrier", symbol: "figure.equestrian.sports", identifier: "switch-horse-owner")
            } footer: {
                Text("Switching keeps your local business records and accounts. Horse Owner mode only shows records your farrier has shared.")
            }
            .listRowBackground(ColorTokens.surface)
        }
        .navigationTitle("App Mode")
        .navigationBarTitleDisplayMode(.inline)
        .farrierFlowScrollBackground()
        .actionConfirmation("Appointments haven’t synced", isPresented: $confirmsUnsyncedSwitch,
            actionTitle: "Switch Anyway", cancelTitle: "Stay in Farrier",
            message: Text("New appointment changes will reach Horse Owner after Backup & Sync finishes.")) {
            experience?.choose(.horseOwner)
        }
        .task(id: isSyncingAppointments) {
            guard isSyncingAppointments else { return }
            let synced = await backup?.syncAppointmentsBeforeChangingMode() ?? true
            guard !Task.isCancelled else { return }
            isSyncingAppointments = false
            if synced { experience?.choose(.horseOwner) }
            else { confirmsUnsyncedSwitch = true }
        }
    }
    private func modeButton(_ role: AppExperience, title: LocalizedStringKey, subtitle: LocalizedStringKey?, symbol: String, identifier: String) -> some View {
        Button {
            guard experience?.role != role else { return }
            if role == .horseOwner, backup?.accountState == .connected {
                isSyncingAppointments = true
            } else {
                experience?.choose(role)
            }
        } label: {
            HStack(spacing: SpacingTokens.related) {
                Label {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        Text(title)
                        if let subtitle { Text(subtitle).font(.subheadline).foregroundStyle(ColorTokens.textSecondary) }
                    }
                } icon: { Image(systemName: symbol) }
                Spacer(minLength: SpacingTokens.compact)
                if experience?.role == role {
                    Image(systemName: "checkmark").foregroundStyle(ColorTokens.brandActionText).accessibilityHidden(true)
                } else if role == .horseOwner, isSyncingAppointments {
                    ProgressView().accessibilityLabel("Syncing appointments")
                }
            }
            .foregroundStyle(ColorTokens.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
        }
        .disabled(isSyncingAppointments)
        .accessibilityAddTraits(experience?.role == role ? .isSelected : [])
        .accessibilityIdentifier(identifier)
    }

}
