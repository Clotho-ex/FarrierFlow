import SwiftUI

struct AppExperienceView: View {
    @Environment(\.appExperience) private var experience
    var body: some View {
        NavigationStack {
            List {
                Section {
                    Text("How will you use FarrierFlow?")
                        .font(.title2.bold()).fixedSize(horizontal: false, vertical: true)
                    Text("Choose your workspace. You can switch later in Settings.")
                        .foregroundStyle(ColorTokens.textSecondary)
                }.listRowBackground(Color.clear).listRowSeparator(.hidden)
                Section {
                    Button { experience?.choose(.farrier) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("I’m a Farrier").font(.headline)
                                Text("Manage visits, appointments and your business.").font(.subheadline)
                            }.fixedSize(horizontal: false, vertical: true)
                        } icon: { Image(systemName: "wrench.and.screwdriver") }
                    }.accessibilityIdentifier("choose-farrier")
                    Button { experience?.choose(.horseOwner) } label: {
                        Label {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("I’m a Horse Owner").font(.headline)
                                Text("See records shared privately by your farrier.").font(.subheadline)
                            }.fixedSize(horizontal: false, vertical: true)
                        } icon: { Image(systemName: "figure.equestrian.sports") }
                    }.accessibilityIdentifier("choose-horse-owner")
                }.listRowBackground(ColorTokens.surface)
            }.farrierFlowScrollBackground().navigationTitle("Welcome")
        }
    }
}

struct AppExperienceSettingsView: View {
    @Environment(\.appExperience) private var experience
    var body: some View {
        Form {
            Section {
                Button("Farrier", systemImage: "wrench.and.screwdriver") { experience?.choose(.farrier) }
                    .disabled(experience?.role == .farrier).accessibilityIdentifier("switch-farrier")
                Button("Horse Owner", systemImage: "figure.equestrian.sports") { experience?.choose(.horseOwner) }
                    .disabled(experience?.role == .horseOwner).accessibilityIdentifier("switch-horse-owner")
            } footer: {
                Text("Switching keeps your local business records and accounts. Horse Owner mode only shows records your farrier has shared.")
            }
        }.navigationTitle("App Mode").navigationBarTitleDisplayMode(.inline).farrierFlowScrollBackground()
    }
}
