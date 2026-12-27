import AuthenticationServices
import AVFoundation
import SwiftUI
import UIKit

struct ClientCompanionView: View {
    private enum TabSelection: Hashable { case appointments, horses, account }
    private struct VisibleRecordRequest: Equatable {
        let route: ClientCompanionRoute?
        let refreshID: UUID?
    }

    @Environment(\.clientCompanion) private var companion
    @Environment(\.scenePhase) private var phase
    @Environment(\.appClock) private var appClock
    @State private var selectedTab = TabSelection.horses
    @State private var joins = false
    @State private var horsePath: [ClientCompanionRoute] = []
    @State private var accountPath: [ClientAccountRoute] = []
    @State private var hasForegroundAccess = false

    private var visibleRecordRequest: VisibleRecordRequest {
        VisibleRecordRequest(route: selectedTab == .horses ? horsePath.last : nil, refreshID: companion?.refreshID)
    }

    var body: some View {
        // The authorization sheet can temporarily deactivate the scene.
        // Keep the Horses navigation stack mounted while credentials change.
        ZStack {
            if let model = companion {
                ownerTabs(model)
            } else {
                NavigationStack {
                    ContentUnavailableView("Client Sharing Unavailable", systemImage: "icloud.slash",
                        description: Text("Try again later."))
                        .toolbar { NavigationLink("App Mode") { AppExperienceSettingsView() } }
                }
            }
        }
        .onChange(of: companion?.navigationResetID) { _, _ in
            horsePath = []
            joins = false
            // Preparing deletion fences the shared records before Apple authorization.
            // Keep the account's authorization screen mounted until the request is sent.
            let deletionState = companion?.deletion?.state
            if companion?.active != true || accountPath.last != .deletion ||
                (deletionState != .awaitingApple && deletionState != .submitting) {
                accountPath = []
            }
        }
        .privacySensitive()
        .overlay {
            if phase != .active { ColorTokens.background.ignoresSafeArea() }
        }
        .task(id: hasForegroundAccess) {
            guard !Task.isCancelled, hasForegroundAccess, let model = companion else { return }
            model.activate()
            await model.foreground()
            while !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(30)) } catch { return }
                if UIApplication.shared.applicationState == .active { await model.refresh() }
            }
        }
        .task(id: visibleRecordRequest) {
            await companion?.showRecord(visibleRecordRequest.route)
        }
        .task(id: companion?.client != nil) { await companion?.observeAuthentication() }
        .onChange(of: phase, initial: true) { _, phase in
            if let access = ForegroundSyncAccess.change(for: phase, protectedDataAvailable: UIApplication.shared.isProtectedDataAvailable) {
                if access { hasForegroundAccess = true }
                else { suspendSharedRecords() }
            }
        }
        .onDisappear { suspendSharedRecords() }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataWillBecomeUnavailableNotification)) { _ in
            suspendSharedRecords()
        }
        .onReceive(NotificationCenter.default.publisher(for: UIApplication.protectedDataDidBecomeAvailableNotification)) { _ in
            if phase == .active { hasForegroundAccess = true }
        }
        .onReceive(NotificationCenter.default.publisher(for: ASAuthorizationAppleIDProvider.credentialRevokedNotification)) { _ in
            Task { await companion?.revalidateAppleCredential() }
        }
    }

    private func suspendSharedRecords() {
        hasForegroundAccess = false
        companion?.suspend()
    }

    private func ownerTabs(_ model: ClientCompanionModel) -> some View {
        TabView(selection: $selectedTab) {
            Tab("Appointments", systemImage: "calendar", value: .appointments) {
                NavigationStack { appointments(model) }
            }
            Tab("Horses", systemImage: "figure.equestrian.sports", value: .horses) {
                NavigationStack(path: $horsePath) { horses(model) }
            }
            Tab("Account", systemImage: "person.crop.circle", value: .account) {
                NavigationStack(path: $accountPath) {
                    ClientAccountView(model: model, joinFarrier: { joins = true }, openHorses: { selectedTab = .horses })
                }
            }
        }
        .sheet(isPresented: $joins) { ClientJoinView(model: model) }
        .onChange(of: selectedTab) { _, tab in
            if tab == .appointments { Task { await model.refresh() } }
        }
    }

    private func appointments(_ model: ClientCompanionModel) -> some View {
        List {
            if model.deletion?.isFenced == true {
                accountAttention
            } else if !model.active || model.isSigningIn {
                SharedRecordsLoadingRow()
            } else if model.isConnected {
                if model.hasLoadedFeed {
                    upcomingSection(model.feed)
                } else if model.message == nil {
                    SharedRecordsLoadingRow()
                }
            } else {
                RecordEmptyStateRow("Sign In to See Appointments", description: Text("See the upcoming appointments your farrier shares with you.")) {
                    Button("Open Horses") { selectedTab = .horses }
                        .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
                }
            }
            recoverySection(model)
        }
        .listStyle(.insetGrouped)
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground()
        .navigationTitle("Appointments")
        .navigationBarTitleDisplayMode(.inline)
        .farrierFlowRefreshable { await model.refresh() }
    }

    @ViewBuilder
    private func upcomingSection(_ feed: SharedClientFeed) -> some View {
        let now = appClock.now()
        let upcoming = feed.appointments.filter { $0.date >= now }.sorted {
            $0.date == $1.date ? $0.id < $1.id : $0.date < $1.date
        }
        if upcoming.isEmpty {
            RecordEmptyStateRow("No Upcoming Appointments", description: Text("Appointments your farrier shares will appear here.")) { EmptyView() }
        } else {
            let horsesByConnection = Dictionary(grouping: feed.horses, by: \.connectionID)
            let namesByConnection = Dictionary(uniqueKeysWithValues: feed.connections.map { ($0.id, $0.businessName) })
            RecordSection(Text("Upcoming")) {
                ForEach(upcoming) { appointment in
                    let assigned = Set(appointment.horseIDs)
                    let names = (horsesByConnection[appointment.connectionID] ?? [])
                        .filter { assigned.contains($0.horseID) }.map(\.name)
                    SharedAppointmentRow(appointment: appointment, names: names, businessName: namesByConnection[appointment.connectionID])
                }
            }
            .listRowBackground(ColorTokens.recordSurface)
        }
    }

    private func horses(_ model: ClientCompanionModel) -> some View {
        List {
            if model.deletion?.isFenced == true {
                accountAttention
            } else if !model.active, !model.isSigningIn {
                SharedRecordsLoadingRow()
            } else if model.isConnected, !model.isSigningIn {
                if !model.feed.horses.isEmpty {
                    horseRows(model.feed)
                } else if model.hasLoadedFeed {
                    RecordEmptyStateRow("No Shared Records Yet", description: Text("Ask your farrier for an invitation.")) {
                        Button { joins = true } label: {
                            Label("Join Farrier", systemImage: "person.badge.plus")
                                .farrierFlowStandardPrimaryActionLabel()
                        }
                        .farrierFlowStandardPrimaryAction()
                        .accessibilityIdentifier("client-join")
                    }
                } else if model.message == nil {
                    SharedRecordsLoadingRow()
                }
            } else {
                signInSection(model)
            }
            recoverySection(model)
        }
        .listStyle(.insetGrouped)
        .listRowSeparatorTint(ColorTokens.border)
        .farrierFlowScrollBackground()
        .navigationTitle("My Horses")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if model.isConnected, !model.isSigningIn, !model.feed.horses.isEmpty {
                ToolbarItem(placement: .topBarTrailing) {
                    Button("Join Farrier", systemImage: "person.badge.plus") { joins = true }
                        .farrierFlowToolbarAction()
                }
            }
        }
        .navigationDestination(for: ClientCompanionRoute.self) { route in
            switch route {
            case .horse(let identity): SharedHorseDetailView(model: model, identity: identity)
            case .visit(let identity): SharedVisitDetailView(model: model, identity: identity)
            case .photo(let identity): SharedPhotoDetailView(model: model, identity: identity)
            }
        }
        .farrierFlowRefreshable { await model.refresh() }
    }

    private func horseRows(_ feed: SharedClientFeed) -> some View {
        let farriers = Dictionary(uniqueKeysWithValues: feed.connections.map { ($0.id, $0.businessName) })
        return Section {
            ForEach(feed.horses) { horse in
                NavigationLink(value: ClientCompanionRoute.horse(.init(connectionID: horse.connectionID, horseID: horse.horseID))) {
                    VStack(alignment: .leading, spacing: SpacingTokens.tight) {
                        Text(horse.name).font(Typography.recordTitle)
                        if let business = farriers[horse.connectionID] {
                            Text(verbatim: business)
                                .font(Typography.recordMetadata)
                                .foregroundStyle(ColorTokens.textSecondary)
                        }
                    }
                    .fixedSize(horizontal: false, vertical: true)
                }
                .navigationLinkIndicatorVisibility(.visible)
                .accessibilityIdentifier("client-horse-\(horse.name)")
            }
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    private var accountAttention: some View {
        Section {
            Text("An account deletion request needs your attention.")
                .fixedSize(horizontal: false, vertical: true)
            Button("Open Account") { selectedTab = .account }
        }
        .listRowBackground(ColorTokens.recordSurface)
    }

    @ViewBuilder
    private func recoverySection(_ model: ClientCompanionModel) -> some View {
        if let message = model.message {
            Section {
                Text(message)
                    .foregroundStyle(ColorTokens.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button("Retry") {
                    Task {
                        if model.isRecoveringSharedRecords { await model.refresh() }
                        else { await model.foreground() }
                    }
                }
                .disabled(model.isRefreshing)
            }
            .listRowBackground(ColorTokens.recordSurface)
        }
    }

    private func signInSection(_ model: ClientCompanionModel) -> some View {
        Section {
            Text("Use your farrier’s invitation to see shared records.")
                .foregroundStyle(ColorTokens.textSecondary).fixedSize(horizontal: false, vertical: true)
            FarrierFlowAppleSignInAction(isBusy: model.isSigningIn,
                isEnabled: model.ready && model.session?.isBusy == false && model.deletion?.isFenced != true,
                signInID: "client-sign-in", progressID: "client-signing-in") { request in
                    model.prepareAppleSignIn()?.configure(request)
                } onCompletion: { result in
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
        }
        .listRowBackground(ColorTokens.recordSurface)
    }
}

struct SharedRecordsLoadingRow: View {
    var body: some View {
        VStack(spacing: SpacingTokens.compact) {
            ProgressView()
                .accessibilityHidden(true)
            Text("Loading Shared Records…")
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .center)
        .listRowBackground(ColorTokens.recordSurface)
    }
}

struct ClientJoinView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    let model: ClientCompanionModel
    @State private var code = ""
    @State private var requestsCamera = false
    @State private var presentsScanner = false
    @State private var scannerUnavailable = false
    @State private var showsCameraPermission = false

    var body: some View {
        NavigationStack {
            Form {
                if ClientInvitationScanner.isSupported {
                    Section {
                        Button("Scan QR Code", systemImage: "qrcode.viewfinder") { requestsCamera = true }
                            .farrierFlowBorderedAction(tint: ColorTokens.brandActionText)
                            .disabled(requestsCamera || model.isBusy)
                    }
                    .listRowBackground(ColorTokens.surface)
                }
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
                .listRowBackground(ColorTokens.surface)
                if let message = model.message {
                    Text(message).fixedSize(horizontal: false, vertical: true)
                        .listRowBackground(ColorTokens.surface)
                }
            }.farrierFlowScrollBackground().navigationTitle("Invitation").navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Cancel") { code = ""; dismiss() } }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Join") {
                            Task {
                                if await model.join(code) {
                                    ActionCompletionFeedback.play()
                                    code = ""
                                    dismiss()
                                }
                            }
                        }
                        .farrierFlowToolbarAction()
                        .disabled(!ClientInvitation.isValid(code.trimmingCharacters(in: .whitespacesAndNewlines)) || model.isBusy)
                    }
                }
        }
        .task(id: requestsCamera) {
            guard requestsCamera else { return }
            defer { requestsCamera = false }
            let authorized: Bool
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .authorized:
                authorized = true
            case .notDetermined:
                authorized = await AVCaptureDevice.requestAccess(for: .video)
            default:
                authorized = false
            }
            guard !Task.isCancelled else { return }
            if authorized {
                scannerUnavailable = !ClientInvitationScanner.isAvailable
                presentsScanner = true
            } else {
                showsCameraPermission = true
            }
        }
        .alert("Camera Access Needed", isPresented: $showsCameraPermission) {
            Button("Open Settings") {
                if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Allow camera access to scan an invitation, or paste the invitation code.")
        }
        .sheet(isPresented: $presentsScanner) {
            NavigationStack {
                Group {
                    if scannerUnavailable {
                        ContentUnavailableView("Scanner Unavailable", systemImage: "qrcode.viewfinder",
                            description: Text("You can still join by pasting your invitation code."))
                    } else {
                        ClientInvitationScanner { invitation in
                            code = invitation
                            presentsScanner = false
                        } onUnavailable: {
                            scannerUnavailable = true
                        }
                    }
                }
                .navigationTitle("Scan Invitation")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { presentsScanner = false }
                    }
                }
            }
        }
        .onDisappear { code = "" }
    }
}

struct SharedAppointmentRow: View {
    @Environment(\.calendar) private var calendar
    @Environment(\.locale) private var locale
    @Environment(\.timeZone) private var timeZone
    @Environment(\.appClock) private var appClock
    let appointment: SharedAppointment
    var names: [String] = []
    var businessName: String?

    var body: some View {
        VStack(alignment: .leading, spacing: SpacingTokens.tight) {
            Text(verbatim: dateAndTime)
                .font(Typography.recordTitle)
            let horseNames = names.formatted(.list(type: .and).locale(locale))
            if !horseNames.isEmpty {
                Text(verbatim: horseNames)
                    .font(.subheadline)
            }
            let detail = [appointment.location, businessName].compactMap { $0 }.joined(separator: " · ")
            if !detail.isEmpty {
                Text(verbatim: detail)
                    .font(Typography.recordMetadata)
                    .foregroundStyle(ColorTokens.textSecondary)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("client-appointment-\(appointment.id)")
    }

    private var dateAndTime: String {
        let appointmentZone = appointment.timeZoneIdentifier.flatMap(TimeZone.init(identifier:)) ?? timeZone
        let formatter = RecordDateFormatter(now: appClock.now(), calendar: calendar, locale: locale, timeZone: appointmentZone)
        let label = formatter.dateTime(appointment.date)
        guard appointmentZone != timeZone, let abbreviation = appointmentZone.abbreviation(for: appointment.date) else {
            return label
        }
        return "\(label) \(abbreviation)"
    }
}
