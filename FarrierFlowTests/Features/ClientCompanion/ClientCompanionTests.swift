import Foundation
import Testing
@testable import FarrierFlow

@Suite("Horse Owner companion", .serialized) @MainActor
struct ClientCompanionTests {
    @Test func establishedBusinessKeepsFarrierMode() throws {
        let name = "ClientRole-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = AppExperienceModel(preferences: defaults)
        model.resolve(hasBusiness: true)
        #expect(model.role == .farrier)
        model.choose(.horseOwner)
        let reopened = AppExperienceModel(preferences: defaults)
        reopened.resolve(hasBusiness: true)
        #expect(reopened.role == .horseOwner)
        #expect(defaults.bool(forKey: "backupSync.explicitlySignedOut") == false)
    }
    @Test func newInstallOffersBothRoles() throws {
        let name = "ClientRole-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = AppExperienceModel(preferences: defaults)
        model.resolve(hasBusiness: false)
        #expect(model.role == nil)
    }
    @Test func invitationValidationDoesNotAcceptURLsOrExtraText() {
        let code = "FF-\(UUID().uuidString)." + String(repeating: "a", count: 64)
        #expect(ClientInvitation.isValid(code))
        #expect(!ClientInvitation.isValid("https://example.com/" + code))
        #expect(!ClientInvitation.isValid(code + " extra"))
        #expect(!ClientInvitation.isValid("FF-short"))
    }
    @Test func compositeHorseIDsKeepBusinessesSeparate() {
        let horse = UUID()
        #expect(SharedHorse(connectionID: UUID(), horseID: horse, name: "Milo", summaryCount: 0).id !=
                SharedHorse(connectionID: UUID(), horseID: horse, name: "Milo", summaryCount: 0).id)
    }
    @Test func publicationEncodesExplicitNullOptIns() throws {
        let choice = SharedPublicationInput.Horse(horseID: UUID(), note: nil, photos: [], nextAppointmentID: nil)
        let json = try #require(JSONSerialization.jsonObject(with: JSONEncoder().encode(choice)) as? [String: Any])
        #expect(json["note"] is NSNull)
        #expect(json["nextAppointmentID"] is NSNull)
        #expect(json.count == 4)
    }
    @Test func photoPathsAndBoundsAreStrict() {
        let id = UUID(), path = "\(UUID().uuidString.lowercased())/\(id.uuidString.lowercased()).jpg"
        let photo = SharedPhoto(id: id, path: path, digest: String(repeating: "a", count: 64), byteCount: 100,
                                pixelWidth: 100, pixelHeight: 100, createdAt: 0)
        #expect(photo.isValid)
        #expect(!SharedPhoto(id: id, path: "../" + path, digest: photo.digest, byteCount: 100,
                            pixelWidth: 100, pixelHeight: 100, createdAt: 0).isValid)
    }
}

@Suite("Client private session and memory lifecycle", .serialized) @MainActor
struct ClientCompanionLifecycleTests {
    @Test func clientSignOutDoesNotChangeFarrierPreferenceOrBindBusiness() async throws {
        let name = "ClientLifecycle-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        defaults.set(true, forKey: "backupSync.explicitlySignedOut")
        let model = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(),
                                         authentication: ClientCompanionFixtureAuthentication())
        model.activate()
        await model.foreground()
        #expect(model.isConnected && model.feed.horses.count == 2)
        await model.signOut()
        #expect(model.feed.horses.isEmpty && model.photos.isEmpty && model.histories.isEmpty)
        #expect(defaults.bool(forKey: "backupSync.explicitlySignedOut"))
        #expect(defaults.bool(forKey: "clientCompanion.explicitlySignedOut"))
    }
    @Test func delayedFeedCannotRepopulateAfterBackgroundOrSignOut() async throws {
        let name = "ClientEpoch-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let transport = try ClientCompanionFixtureTransport()
        let model = ClientCompanionModel(preferences: defaults, transport: transport, authentication: ClientCompanionFixtureAuthentication())
        model.activate()
        await model.foreground()
        await transport.setFeedDelay(true)
        let request = Task { await model.refresh() }
        for _ in 0..<1000 {
            if await transport.feedDelay != nil { break }
            await Task.yield()
        }
        #expect(await transport.feedDelay != nil)
        model.suspend()
        await model.signOut()
        await transport.releaseFeed()
        await request.value
        #expect(model.feed.horses.isEmpty && !model.active && model.photos.isEmpty)
    }
    @Test func openingAppointmentsDuringAnotherRefreshQueuesOneFreshFeed() async throws {
        let name = "ClientRefresh-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let transport = try ClientCompanionFixtureTransport()
        let model = ClientCompanionModel(preferences: defaults, transport: transport,
            authentication: ClientCompanionFixtureAuthentication())
        model.activate()
        await model.foreground()

        let before = await transport.feedCalls
        await transport.setFeedDelay(true)
        let inFlight = Task { await model.refresh() }
        for _ in 0..<1000 {
            if await transport.feedDelay != nil { break }
            await Task.yield()
        }
        #expect(await transport.feedDelay != nil)
        await model.refresh()
        await model.refresh()
        #expect(await transport.feedCalls == before + 1)
        #expect(model.feed.appointments.count == 1)

        await transport.releaseFeed()
        await inFlight.value
        #expect(await transport.feedCalls == before + 2)
        #expect(model.feed.appointments.count == 1)
    }

    @Test func historyAndImagesAreReauthorizedOnRefreshAndClearedOnLock() async throws {
        let name = "ClientMemory-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let transport = try ClientCompanionFixtureTransport()
        let model = ClientCompanionModel(preferences: defaults, transport: transport, authentication: ClientCompanionFixtureAuthentication())
        model.activate()
        await model.foreground()
        let horse = try #require(model.feed.horses.first)
        await model.loadHistory(horse)
        let photo = try #require(model.histories[horse.id]?.summaries.first?.horses.first?.photos.first)
        await model.loadPhoto(photo)
        #expect(model.photos[photo.path] != nil)
        await model.refresh()
        #expect(model.photos[photo.path] != nil && model.histories[horse.id] != nil)
        await model.loadHistory(horse)
        model.suspend()
        #expect(model.histories.isEmpty && model.feed.connections.isEmpty)
    }

    @Test func interruptedRefreshPurgesPrivateDataButKeepsTheRouteForRetry() async throws {
        let name = "ClientRefreshRecovery-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let transport = try ClientCompanionFixtureTransport()
        let model = ClientCompanionModel(preferences: defaults, transport: transport,
            authentication: ClientCompanionFixtureAuthentication())
        model.activate()
        await model.foreground()

        let horse = try #require(model.feed.horses.first)
        await model.loadHistory(horse)
        let summary = try #require(model.histories[horse.id]?.summaries.first)
        let visit = SharedVisitIdentity(connectionID: summary.connectionID, visitID: summary.visitID)
        let photo = try #require(summary.horses.first?.photos.first)
        await model.loadSummary(visit)
        await model.loadPhoto(photo)
        #expect(model.openSummaries[visit.key] != nil && model.photos[photo.path] != nil)
        let originalNavigation = model.navigationResetID

        await transport.failNextFeed(with: URLError(.networkConnectionLost))
        await model.refresh()
        #expect(model.isConnected && !model.hasLoadedFeed)
        #expect(model.isRecoveringSharedRecords)
        #expect(model.navigationResetID == originalNavigation)
        #expect(model.feed.horses.isEmpty && model.histories.isEmpty)
        #expect(model.openSummaries.isEmpty && model.photos.isEmpty)
        await model.loadSummary(visit)
        await model.loadPhoto(photo)
        #expect(model.openSummaries.isEmpty && model.photos.isEmpty)

        await model.refresh()
        #expect(model.hasLoadedFeed && model.message == nil)
        #expect(!model.isRecoveringSharedRecords)
        let authorizedHorse = try #require(model.feed.horses.first { $0.id == horse.id })
        await model.loadHistory(authorizedHorse)
        await model.loadSummary(visit)
        await model.loadPhoto(photo)
        #expect(model.navigationResetID == originalNavigation)
        #expect(model.histories[horse.id] != nil && model.openSummaries[visit.key] != nil)
        #expect(model.photos[photo.path] != nil)

        await transport.failNextFeed(with: ClientSharingError.invalidResponse)
        await model.refresh()
        #expect(model.navigationResetID != originalNavigation)
        #expect(!model.isRecoveringSharedRecords)
        #expect(!model.hasLoadedFeed && model.feed.horses.isEmpty)
        #expect(model.histories.isEmpty && model.openSummaries.isEmpty && model.photos.isEmpty)
    }
    @Test func appleExchangeSurvivesClearedContentButExplicitSignOutCancelsItsNonce() async throws {
        let name = "ClientApple-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let auth = ClientChallengeAuthentication()
        let model = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(), authentication: auth)
        model.activate(); await model.foreground()
        _ = try #require(model.prepareAppleSignIn())
        model.suspend()
        await model.completeAppleSignIn(Data("synthetic-token".utf8))
        #expect(await auth.signInCount == 1)
        #expect(model.isConnected && !model.active && model.feed.horses.isEmpty)
        model.activate(); await model.foreground()
        _ = try #require(model.prepareAppleSignIn())
        await model.signOut()
        await model.completeAppleSignIn(Data("late-token".utf8))
        #expect(await auth.signInCount == 1)
        #expect(!model.isConnected && model.feed.horses.isEmpty)
    }
    @Test func foregroundRetryCannotReactivateAnInactiveLibrary() async throws {
        let name = "ClientInactive-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        let model = ClientCompanionModel(preferences: defaults, transport: try ClientCompanionFixtureTransport(), authentication: ClientCompanionFixtureAuthentication())
        model.activate()
        await model.foreground()
        #expect(!model.feed.horses.isEmpty)
        model.suspend()
        await model.foreground()
        #expect(!model.active && model.feed.horses.isEmpty)
    }
    @Test func successfulPollPreservesOlderPagesOpenSummaryAndVerifiedPhoto() async throws {
        let name = "ClientPaging-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let transport = try ClientCompanionFixtureTransport(); await transport.setHistoryCount(25)
        let model = ClientCompanionModel(preferences: defaults, transport: transport, authentication: ClientCompanionFixtureAuthentication())
        model.activate(); await model.foreground()
        let horse = try #require(model.feed.horses.first)
        await model.loadHistory(horse); await model.loadHistory(horse, more: true); await model.loadHistory(horse, more: true)
        let older = try #require(model.histories[horse.id]?.summaries.last)
        let identity = SharedVisitIdentity(connectionID: older.connectionID, visitID: older.visitID)
        await model.loadSummary(identity)
        let photo = try #require(older.horses.first?.photos.first); await model.loadPhoto(photo)
        #expect(model.histories[horse.id]?.summaries.count == 25 && model.photos[photo.path] != nil)
        await model.refresh()
        #expect(model.histories[horse.id]?.summaries.count == 25)
        #expect(model.openSummaries[identity.key] != nil && model.photos[photo.path] != nil)
        try await transport.leave(horse.connectionID); await model.refresh()
        #expect(model.histories.isEmpty && model.openSummaries.isEmpty && model.photos.isEmpty)
    }
    @Test func clearCancelsAnActualManualPhotoRequest() async throws {
        let name = "ClientPhotoCancellation-\(UUID())"
        let defaults = try #require(UserDefaults(suiteName: name)); defer { defaults.removePersistentDomain(forName: name) }
        let transport = try ClientCompanionFixtureTransport()
        let model = ClientCompanionModel(preferences: defaults, transport: transport, authentication: ClientCompanionFixtureAuthentication())
        model.activate(); await model.foreground()
        let photo = try #require(model.feed.summaries.first?.horses.first?.photos.first)
        await transport.setPhotoDelay(true)
        let request = Task { await model.loadPhoto(photo) }
        for _ in 0..<1000 { if await transport.photoDelay != nil { break }; await Task.yield() }
        #expect(await transport.photoDelay != nil)
        model.session?.sessionWasInvalidated()
        await transport.releasePhoto(); await request.value
        #expect(await transport.photoWasCancelled)
        #expect(model.photos.isEmpty)
    }
    @Test func corruptDerivativeCannotBeRendered() async throws {
        let transport = try ClientCompanionFixtureTransport()
        let feed = try await transport.feed()
        let photo = try #require(feed.summaries.first?.horses.first?.photos.first)
        let bytes = try await transport.photo(photo)
        try photo.validate(bytes)
        #expect(throws: ClientSharingError.invalidResponse) { try photo.validate(Data("invalid".utf8)) }
        let forged = SharedPhoto(id: photo.id, path: photo.path, digest: photo.digest, byteCount: photo.byteCount,
                                 pixelWidth: 2048, pixelHeight: 2048, createdAt: photo.createdAt)
        #expect(throws: ClientSharingError.invalidResponse) { try forged.validate(bytes) }
    }
}

private actor ClientChallengeAuthentication: CloudAccountAuthentication {
    let id = UUID()
    private var signedIn = false
    private(set) var signInCount = 0
    func currentAccountID() async throws -> UUID {
        guard signedIn else { throw AppleSignInServiceError.notSignedIn }
        return id
    }
    func signIn(identityToken: Data, challenge: AppleSignInChallenge) async throws -> UUID { signedIn = true; signInCount += 1; return id }
    func signOut() async throws { signedIn = false }
}
