import AuthenticationServices
import SwiftUI

struct ClientAccountView: View {
    let model: ClientCompanionModel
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
                        NavigationLink("Continue Deletion") { ClientAccountDeletionView(client: model) }
                    }
                }
            } else if model.isConnected {
                Section("Farriers") {
                    if model.feed.connections.isEmpty { Text("No connected farriers.") }
                    ForEach(model.feed.connections) { connection in
                        VStack(alignment: .leading, spacing: 8) {
                            Text(connection.businessName).font(.headline)
                            Button("Remove Connection", role: .destructive) { leaving = connection.id }
                                .confirmationDialog("Remove this farrier?", isPresented: Binding(
                                    get: { leaving == connection.id }, set: { if !$0 { leaving = nil } })) {
                                    Button("Remove Connection", role: .destructive) { Task { await model.leave(connection.id) }; leaving = nil }
                                } message: { Text("Their shared records will leave your library. Your farrier keeps their business records.") }
                        }
                    }
                }
                Section {
                    Button("Sign Out", role: .destructive) { signsOut = true }
                        .confirmationDialog("Sign out of Horse Owner mode?", isPresented: $signsOut) {
                            Button("Sign Out", role: .destructive) { Task { await model.signOut() } }
                        } message: { Text("Shared records will be cleared from this iPhone.") }
                    NavigationLink { ClientAccountDeletionView(client: model) } label: {
                        Label("Delete Cloud Account", systemImage: "person.crop.circle.badge.minus").foregroundStyle(ColorTokens.destructive)
                    }.accessibilityIdentifier("client-delete-account")
                }
            }
            Section {
                NavigationLink { AppExperienceSettingsView() } label: { Label("App Mode", systemImage: "arrow.triangle.2.circlepath") }
                    .accessibilityIdentifier("client-app-mode")
            }
            if let message = model.message { Text(message).foregroundStyle(ColorTokens.textSecondary) }
        }.farrierFlowScrollBackground().navigationTitle("Account").navigationBarTitleDisplayMode(.inline)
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
            if let deletion = client.deletion, deletion.state == .pending || deletion.state == .complete {
                Text(deletion.state == .complete ? "Your cloud account was deleted." : "Deletion is queued. You can check its status in Account.")
                Button("Check Status") { Task { await client.recoverDeletion() } }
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
                    }.signInWithAppleButtonStyle(scheme == .dark ? .white : .black).frame(height: 50)
                    Text("Confirm your Apple account to request deletion.").font(.footnote)
                    Button("Delete Without Apple Confirmation", role: .destructive) { manual = true }
                        .confirmationDialog("Delete without Apple confirmation?", isPresented: $manual) {
                            Button("Delete Cloud Account", role: .destructive) { Task { await model.submitWithoutApple(client) } }
                        } message: { Text("Your signed-in cloud account will be deleted. Apple token revocation will require manual follow-up.") }
                }
            } else {
                Button("Delete Cloud Account", role: .destructive) { confirms = true }
                    .disabled(model.preparing || client.deletion?.isBusy == true)
                    .confirmationDialog("Delete this cloud account permanently?", isPresented: $confirms) {
                        Button("Continue", role: .destructive) { Task { await model.prepare(client) } }
                    } message: { Text("All cloud roles for this account will be deleted. This cannot be undone.") }
            }
            if model.preparing { ProgressView("Preparing Deletion…") }
            if model.failed { Text("Deletion could not be confirmed. Check Account before retrying.").fixedSize(horizontal: false, vertical: true) }
        }.farrierFlowScrollBackground().navigationTitle("Delete Cloud Account").navigationBarTitleDisplayMode(.inline)
        .onDisappear { model.cancel(client) }
    }
}
