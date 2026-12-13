import Foundation
import Observation

@MainActor @Observable
final class ClientAccountDeletionModel {
    private(set) var challenge: AppleSignInChallenge?
    private(set) var preparing = false
    private(set) var failed = false
    private var accountID: UUID?
    func prepare(_ client: ClientCompanionModel) async {
        guard !preparing, let id = client.session?.accountID ?? client.deletion?.intent?.accountID,
              let deletion = client.deletion else { failed = true; return }
        preparing = true
        defer { preparing = false }
        do {
            try await deletion.prepareWorkspace(accountID: id)
            try Task.checkCancellation()
            accountID = id
            challenge = try deletion.prepare(accountID: id)
            failed = false
        } catch { failed = true }
    }
    func submit(_ client: ClientCompanionModel, token: Data, code: Data) async {
        guard let challenge, let accountID, let session = client.session, let deletion = client.deletion else { failed = true; return }
        self.challenge = nil
        do {
            try await session.authenticateForDeletion(identityToken: token, challenge: challenge, expectedAccountID: accountID)
            await deletion.submit(identityToken: token, authorizationCode: code)
            await finish(client)
        } catch { failed = true }
    }
    func submitWithoutApple(_ client: ClientCompanionModel) async {
        guard challenge != nil else { return }
        challenge = nil
        await client.deletion?.submitWithoutApple()
        await finish(client)
    }
    private func finish(_ client: ClientCompanionModel) async {
        guard let state = client.deletion?.state, state == .pending || state == .complete else { failed = true; return }
        client.clear()
        if !(await client.completeDeletionSessionCleanup()) { failed = true }
    }
    func cancel(_ client: ClientCompanionModel) {
        challenge = nil
        client.deletion?.cancelWorkspacePreparation()
        guard client.deletion?.state == .awaitingApple || client.deletion?.state == .unconfirmed else { return }
        do {
            try client.deletion?.cancelAuthorization()
            if client.deletion?.isFenced != true {
                Task { [weak client] in
                    guard let client, client.active else { return }
                    await client.foreground()
                }
            }
        }
        catch { failed = true }
    }
}
