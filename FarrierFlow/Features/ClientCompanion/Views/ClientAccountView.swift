import AuthenticationServices
import SwiftUI

enum ClientAccountRoute: Hashable { case deletion, appMode }

struct ClientAccountView: View {
    let model: ClientCompanionModel
    let joinFarrier: () -> Void
    let openHorses: () -> Void
    @State private var leaving: UUID?
    @State private var signsOut = false
    var body: some View {
        Form {
            if let deletion = model.deletion, deletion.isFenced || deletion.state == .complete {
                Section("Account Deletion") {
                    Text(deletion.state == .complete ? "Your cloud account was deleted." : "Account deletion is not yet confirmed. Shared records stay hidden while this is resolved.")
                        .fixedSize(horizontal: false, vertical: true)
                    Button("Check Deletion Status") { Task { await model.recoverDeletion() } }.disabled(deletion.isBusy)
                    if deletion.intent?.phase == .prepared {
                        Button("Cancel Deletion") {
                            Task { await model.cancelPreparedDeletion() }
                        }
                    }
                    if deletion.intent?.phase == .sent || deletion.intent?.phase == .prepared {
                        NavigationLink("Continue Deletion", value: ClientAccountRoute.deletion)
                            .navigationLinkIndicatorVisibility(.visible)
                    }
                }
                .listRowBackground(ColorTokens.surface)
            } else if model.isConnected {
                Section("Farriers") {
                    if model.feed.connections.isEmpty { Text("No connected farriers.") }
                    ForEach(model.feed.connections) { connection in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(connection.businessName).font(.headline)
                            Button("Remove Connection", role: .destructive) { leaving = connection.id }
                        }
                    }
                    Button("Join Farrier", systemImage: "person.badge.plus", action: joinFarrier)
                        .accessibilityIdentifier("client-account-join")
                }
                .listRowBackground(ColorTokens.surface)
                Section {
                    Button("Sign Out", role: .destructive) { signsOut = true }
                        .actionConfirmation(
                            "Sign Out?", isPresented: $signsOut, actionTitle: "Sign Out", role: .destructive,
                            message: Text("Shared records will be cleared from this iPhone.")
                        ) {
                            Task { await model.signOut() }
                        }
                    NavigationLink(value: ClientAccountRoute.deletion) {
                        Label("Delete Cloud Account", systemImage: "person.crop.circle.badge.minus").foregroundStyle(ColorTokens.destructive)
                    }
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityIdentifier("client-delete-account")
                }
                .listRowBackground(ColorTokens.surface)
            } else if !model.active || model.isSigningIn {
                ProgressView("Loading Shared Records…")
                    .listRowBackground(ColorTokens.surface)
            } else {
                Section {
                    Text("Sign in on Horses to manage your shared access.")
                        .foregroundStyle(ColorTokens.textSecondary)
                    Button("Open Horses", action: openHorses)
                }
                .listRowBackground(ColorTokens.surface)
            }
            Section {
                NavigationLink(value: ClientAccountRoute.appMode) { Label("App Mode", systemImage: "arrow.triangle.2.circlepath") }
                    .navigationLinkIndicatorVisibility(.visible)
                    .accessibilityIdentifier("client-app-mode")
            }
            .listRowBackground(ColorTokens.surface)
            if let message = model.message {
                Text(message).foregroundStyle(ColorTokens.textSecondary)
                    .listRowBackground(ColorTokens.surface)
            }
        }
        .alert(
            "Remove this farrier?",
            isPresented: Binding(get: { leaving != nil }, set: { if !$0 { leaving = nil } }),
            presenting: leaving
        ) { connectionID in
            Button("Remove", role: .destructive) { Task { await model.leave(connectionID) } }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Their shared records will leave your library.")
        }
        .farrierFlowScrollBackground()
        .navigationTitle("Account")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(for: ClientAccountRoute.self) { route in
            switch route {
            case .deletion: ClientAccountDeletionView(client: model)
            case .appMode: AppExperienceSettingsView()
            }
        }
    }
}

struct ClientAccountDeletionView: View {
    @Environment(\.colorScheme) private var scheme
    let client: ClientCompanionModel
    @State private var model = ClientAccountDeletionModel()
    @State private var confirms = false
    @State private var manual = false
    var body: some View {
        Form {
            Section {
                Text("This deletes your account in both Horse Owner and Farrier modes, cloud backups, shared photos and connections. Local farrier business records stay on this iPhone. Your farriers keep their own business records.")
                    .fixedSize(horizontal: false, vertical: true)
            }
            .listRowBackground(ColorTokens.surface)
            if let deletion = client.deletion, deletion.state == .pending || deletion.state == .complete {
                Section {
                    Text(deletion.state == .complete ? "Your cloud account was deleted." : "Deletion is queued. You can check its status in Account.")
                    Button("Check Status") { Task { await client.recoverDeletion() } }
                }
                .listRowBackground(ColorTokens.surface)
            } else if model.challenge != nil {
                Section {
                    SignInWithAppleButton(.continue) { request in model.challenge?.configure(request) } onCompletion: { result in
                        switch result {
                        case .success(let authorization):
                            if let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                               let token = credential.identityToken, let code = credential.authorizationCode {
                                Task { await model.submit(client, token: token, code: code) }
                            } else { model.cancel(client) }
                        case .failure: model.cancel(client)
                        }
                    }
                    .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
                    .frame(height: 50)
                    .clipShape(.capsule)
                    Text("Confirm your Apple account to request deletion.").font(.footnote)
                    Button("Delete Without Apple Confirmation", role: .destructive) { manual = true }
                        .actionConfirmation(
                            "Delete without Apple confirmation?", isPresented: $manual,
                            actionTitle: "Delete", role: .destructive,
                            message: Text("You’ll need to revoke Apple access separately.")
                        ) {
                            Task { await model.submitWithoutApple(client) }
                        }
                }
                .listRowBackground(ColorTokens.surface)
            } else {
                Button("Delete Cloud Account", role: .destructive) { confirms = true }
                    .disabled(model.preparing || client.deletion?.isBusy == true)
                    .actionConfirmation(
                        "Delete Cloud Account?", isPresented: $confirms, actionTitle: "Continue", role: .destructive,
                        message: Text("Deletes both cloud roles and their shared records. This can’t be undone.")
                    ) {
                        Task { await model.prepare(client) }
                    }
                    .listRowBackground(ColorTokens.surface)
            }
            if model.preparing {
                ProgressView("Preparing Deletion…").listRowBackground(ColorTokens.surface)
            }
            if model.failed {
                Text("Deletion could not be confirmed. Check Account before retrying.")
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(ColorTokens.surface)
            }
        }.farrierFlowScrollBackground().navigationTitle("Delete Cloud Account").navigationBarTitleDisplayMode(.inline)
        .onDisappear { model.cancel(client) }
    }
}
