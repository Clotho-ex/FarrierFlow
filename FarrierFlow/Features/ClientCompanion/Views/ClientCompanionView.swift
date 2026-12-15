import AuthenticationServices
import SwiftUI
import UIKit

struct ClientCompanionView: View {
    @Environment(\.clientCompanion) private var companion
    @Environment(\.scenePhase) private var phase
    @Environment(\.colorScheme) private var scheme
    @State private var joins = false
    @State private var path: [ClientCompanionRoute] = []
    var body: some View {
        Group {
            if let model = companion {
                if model.active {
                    NavigationStack(path: $path) {
                        List {
                            if model.isConnected, !model.feed.appointments.isEmpty {
                                upcomingSection(model)
                            } else {
                                libraryTitle
                                    .listRowBackground(Color.clear)
                                    .listRowSeparator(.hidden)
                            }
                            if model.isConnected {
                                if model.feed.horses.isEmpty {
                                    if model.hasLoadedFeed {
                                        RecordEmptyStateRow("No Shared Records Yet", description: Text("Ask your farrier for an invitation.")) {
                                            Button { joins = true } label: {
                                                Label("Join Farrier", systemImage: "person.badge.plus")
                                                    .frame(maxWidth: .infinity, minHeight: SpacingTokens.minimumTouchTarget)
                                            }
                                            .farrierFlowPrimaryAction()
                                            .controlSize(.large)
                                            .accessibilityIdentifier("client-join")
                                        }
                                    } else if model.message == nil {
                                        ProgressView("Loading Shared Records…")
                                    }
                                } else {
                                    Section {
                                        ForEach(model.feed.horses) { horse in
                                            NavigationLink(value: ClientCompanionRoute.horse(.init(connectionID: horse.connectionID, horseID: horse.horseID))) {
                                                VStack(alignment: .leading, spacing: 4) {
                                                    Text(horse.name).font(Typography.recordTitle)
                                                    if let farrier = model.feed.connections.first(where: { $0.id == horse.connectionID }) {
                                                        Text(farrier.businessName)
                                                            .font(Typography.recordMetadata).foregroundStyle(ColorTokens.textSecondary)
                                                    }
                                                }
                                                .fixedSize(horizontal: false, vertical: true)
                                            }
                                            .navigationLinkIndicatorVisibility(.visible)
                                            .accessibilityIdentifier("client-horse-\(horse.name)")
                                        }
                                    }
                                }
                            } else if model.deletion?.isFenced == true {
                                Section {
                                    Text("An account deletion request needs your attention. Open Account to continue or cancel.")
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                            } else { signInSection(model) }
                            if let message = model.message {
                                Section {
                                    Text(message).foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
                                    Button("Retry") { Task { await model.foreground() } }
                                }
                            }
                        }
                        .listStyle(.insetGrouped)
                        .navigationBarTitleDisplayMode(.inline)
                        .toolbar {
                            ToolbarItem(placement: .topBarTrailing) {
                                NavigationLink { ClientAccountView(model: model) } label: {
                                    Label("Account", systemImage: "person.crop.circle")
                                }
                                .farrierFlowToolbarAction()
                                .accessibilityIdentifier("client-account")
                            }
                            if model.isConnected, !model.feed.horses.isEmpty {
                                ToolbarItem(placement: .topBarLeading) {
                                    Button("Join Farrier", systemImage: "person.badge.plus") { joins = true }.labelStyle(.iconOnly)
                                }
                            }
                        }
                        .navigationDestination(for: ClientCompanionRoute.self) { [model] route in
                            switch route {
                            case .horse(let identity): SharedHorseDetailView(model: model, identity: identity)
                            case .visit(let identity): SharedVisitDetailView(model: model, identity: identity)
                            case .photo(let identity): SharedPhotoDetailView(model: model, identity: identity)
                            }
                        }
                        .refreshable { await model.refresh() }
                        .sheet(isPresented: $joins) { ClientJoinView(model: model) }
                    }
                } else { ProgressView("Loading Shared Records…").frame(maxWidth: .infinity, maxHeight: .infinity) }
            } else {
                NavigationStack {
                    ContentUnavailableView("Client Sharing Unavailable", systemImage: "icloud.slash",
                        description: Text("Try again later."))
                        .toolbar { NavigationLink("App Mode") { AppExperienceSettingsView() } }
                }
            }
        }
        .onChange(of: companion?.navigationResetID) { _, _ in path = []; joins = false }
        .privacySensitive()
        .overlay {
            if phase != .active { ColorTokens.background.ignoresSafeArea() }
        }
        .task(id: phase) {
            guard !Task.isCancelled else { return }
            // A native authorization prompt may temporarily make the scene inactive.
            // Preserve its navigation/nonce until completion; background and lock still clear records.
            if phase == .inactive { return }
            guard phase == .active, UIApplication.shared.isProtectedDataAvailable, let model = companion else { companion?.suspend(); return }
            model.activate()
            await model.foreground()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                await model.refresh()
            }
        }
        .task(id: companion?.client != nil) { await companion?.observeAuthentication() }
        .onChange(of: phase) { _, value in if value == .background { companion?.suspend() } }
        .onDisappear { companion?.suspend() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in companion?.suspend() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            if phase == .active {
                companion?.activate()
                Task { await companion?.foreground() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
            Task { await companion?.revalidateAppleCredential() }
        }
    }

    private func upcomingSection(_ model: ClientCompanionModel) -> some View {
        Section {
            ForEach(model.feed.appointments) { appointment in
                let names = model.feed.horses.filter {
                    $0.connectionID == appointment.connectionID && appointment.horseIDs.contains($0.horseID)
                }.map(\.name)
                SharedAppointmentRow(appointment: appointment, names: names)
            }
        } header: {
            VStack(alignment: .leading, spacing: 14) {
                libraryTitle
                Text(model.feed.appointments.count == 1 ? "Next Appointment" : "Upcoming")
                    .recordSectionHeading()
            }
            .textCase(nil)
        }
    }

    private var libraryTitle: some View {
        Text("My Horses")
            .font(.title2.bold())
            .foregroundStyle(Color(uiColor: .label))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("client-library-title")
    }

    private func signInSection(_ model: ClientCompanionModel) -> some View {
        Section {
            Text("Use your farrier’s invitation to see shared records.")
                .foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
            SignInWithAppleButton(.signIn) { request in model.prepareAppleSignIn()?.configure(request) } onCompletion: { result in
                switch result {
                case .success(let authorization):
                    if let credential = authorization.credential as? ASAuthorizationAppleIDCredential, let token = credential.identityToken {
                        Task { await model.completeAppleSignIn(token) }
                    } else { model.signInFailed() }
                case .failure(let error):
                    if (error as? ASAuthorizationError)?.code == .canceled { model.cancelAppleSignIn() }
                    else { model.signInFailed() }
                }
            }
            .signInWithAppleButtonStyle(scheme == .dark ? .white : .black)
            .frame(height: 50).disabled(!model.ready || model.session?.isBusy == true || model.deletion?.isFenced == true)
            .accessibilityIdentifier("client-sign-in")
        }
    }
}

struct ClientJoinView: View {
    @Environment(\.dismiss) private var dismiss
    let model: ClientCompanionModel
    @State private var code = ""
    var body: some View {
        NavigationStack {
            Form {
                Section {
                    SecureField("Invitation code", text: $code).textInputAutocapitalization(.never)
                        .autocorrectionDisabled().accessibilityIdentifier("client-invitation-code")
                    if !code.isEmpty {
                        Button("Clear Code", systemImage: "xmark.circle") { code = "" }
                            .accessibilityIdentifier("client-clear-invitation")
                    }
                    PasteButton(payloadType: String.self) { values in
                        if let value = values.first, value.utf8.count <= 128 { code = value.trimmingCharacters(in: .whitespacesAndNewlines) }
                    }
                } footer: { Text("The code from your farrier expires after seven days.") }
                if let message = model.message { Text(message).fixedSize(horizontal: false, vertical: true) }
            }.farrierFlowScrollBackground().navigationTitle("Invitation").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { code = ""; dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Join") { Task { if await model.join(code) { code = ""; dismiss() } } }
                            .farrierFlowToolbarAction()
                            .disabled(!ClientInvitation.isValid(code.trimmingCharacters(in: .whitespacesAndNewlines)) || model.isBusy)
                    }
                }
        }.onDisappear { code = "" }
    }
}

struct SharedAppointmentRow: View {
    let appointment: SharedAppointment
    var names: [String] = []
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(appointment.date, format: Date.FormatStyle(date: .abbreviated, time: .shortened,
                timeZone: appointment.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? .current))
                .font(.headline)
            let horseNames = names.formatted(.list(type: .and))
            if !horseNames.isEmpty, let location = appointment.location {
                Text("\(horseNames) · \(location)")
                    .font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
            } else if let detail = horseNames.isEmpty ? appointment.location : horseNames {
                Text(detail).font(.subheadline).foregroundStyle(ColorTokens.textSecondary)
            }
        }.fixedSize(horizontal: false, vertical: true).accessibilityElement(children: .combine)
    }
}
