import CryptoKit
import Foundation
import Supabase

nonisolated protocol ClientSharingTransport: Sendable {
    func capabilities() async throws -> SharingCapabilities
    func feed() async throws -> SharedClientFeed
    func claim(_ code: String) async throws
    func leave(_ connection: UUID) async throws
    func history(_ horse: SharedHorse, before: String?, visit: UUID?) async throws -> SharedHistoryPage
    func summary(_ identity: SharedVisitIdentity) async throws -> SharedVisitSummary?
    func photo(_ photo: SharedPhoto) async throws -> Data
    func connections(workspace: UUID, client: UUID) async throws -> [FarrierClientConnection]
    func invite(workspace: UUID, client: UUID, horses: [UUID]) async throws -> FarrierInvitation
    func revoke(_ connection: UUID) async throws
    func publicationState(connection: UUID, visit: UUID) async throws -> SharedPublicationState
    func publications(_ connection: UUID) async throws -> [SharedPublicationListing]
    func unpublish(_ listing: SharedPublicationListing, connection: UUID) async throws
    func stage(_ input: SharedPublicationInput) async throws -> SharedPublicationStage
    func upload(_ asset: SharedPublicationStage.Asset, data: Data) async throws
    func verify(_ asset: SharedPublicationStage.Asset, manifest: SharedPublicationInput.Photo) async throws
    func finalize(_ revision: UUID) async throws -> SharedPublicationReceipt
    func abandon(_ revision: UUID) async throws
    func cleanup(_ workspace: UUID) async throws
}

nonisolated struct SupabaseClientSharingTransport: ClientSharingTransport {
    let client: SupabaseClient
    let configuration: SupabaseConfiguration
    private static let bucket = "farrierflow-shared"
    private struct Empty: Encodable {}
    private struct WorkspaceClient: Encodable { let p_workspace: UUID; let p_client: UUID }
    private struct Connection: Encodable { let p_connection: UUID }
    private struct Revision: Encodable { let p_revision: UUID }
    private func rpc<T: Decodable, P: Encodable>(_ name: String, _ params: P) async throws -> T {
        try Task.checkCancellation()
        let response = try await client.rpc(name, params: params).execute()
        try Task.checkCancellation()
        guard response.data.count <= 16_777_216 else { throw ClientSharingError.invalidResponse }
        return try JSONDecoder().decode(T.self, from: response.data)
    }
    func capabilities() async throws -> SharingCapabilities { try await rpc("ff_sharing_capabilities", Empty()) }
    func feed() async throws -> SharedClientFeed {
        let feed: SharedClientFeed = try await rpc("ff_client_feed", Empty())
        try feed.validate()
        return feed
    }
    func claim(_ code: String) async throws {
        guard ClientInvitation.isValid(code) else { throw ClientSharingError.invalidInvitation }
        struct Params: Encodable { let p_code: String }
        struct Result: Decodable { let status: String; let connectionID: UUID? }
        let result: Result = try await rpc("ff_client_claim", Params(p_code: code))
        guard result.status == "joined", result.connectionID != nil else {
            if result.status == "rateLimited" { throw ClientSharingError.rateLimited }
            throw ClientSharingError.invalidInvitation
        }
    }
    func leave(_ connection: UUID) async throws {
        _ = try await client.rpc("ff_client_leave", params: Connection(p_connection: connection)).execute()
    }
    func history(_ horse: SharedHorse, before: String?, visit: UUID?) async throws -> SharedHistoryPage {
        struct Params: Encodable {
            let p_connection: UUID; let p_horse: UUID; let p_before: String?; let p_before_visit: UUID?; let p_limit = 10
            enum CodingKeys: String, CodingKey { case p_connection, p_horse, p_before, p_before_visit, p_limit }
            func encode(to encoder: any Encoder) throws {
                var c = encoder.container(keyedBy: CodingKeys.self)
                try c.encode(p_connection, forKey: .p_connection); try c.encode(p_horse, forKey: .p_horse)
                try c.encode(p_before, forKey: .p_before); try c.encode(p_before_visit, forKey: .p_before_visit)
                try c.encode(p_limit, forKey: .p_limit)
            }
        }
        // Cursor strings remain exact, including beyond floating-point precision.
        let page: SharedHistoryPage = try await rpc("ff_client_history", Params(p_connection: horse.connectionID,
            p_horse: horse.horseID, p_before: before, p_before_visit: visit))
        guard page.summaries.count <= 10, !page.hasMore || (page.nextBefore != nil && page.nextBeforeVisitID != nil) else {
            throw ClientSharingError.invalidResponse
        }
        for summary in page.summaries {
            try summary.validate()
            guard summary.connectionID == horse.connectionID, summary.horses.contains(where: { $0.horseID == horse.horseID }) else {
                throw ClientSharingError.invalidResponse
            }
        }
        return page
    }
    func summary(_ identity: SharedVisitIdentity) async throws -> SharedVisitSummary? {
        struct Params: Encodable { let p_connection: UUID; let p_visit: UUID }
        let result: SharedVisitSummary? = try await rpc("ff_client_summary", Params(p_connection: identity.connectionID, p_visit: identity.visitID))
        if let result {
            try result.validate()
            guard result.id == identity.key else { throw ClientSharingError.invalidResponse }
        }
        return result
    }
    func photo(_ photo: SharedPhoto) async throws -> Data {
        guard photo.isValid else { throw ClientSharingError.invalidResponse }
        let session = try await client.auth.session
        var request = URLRequest(url: configuration.url.appending(path: "storage/v1/object/authenticated/\(Self.bucket)/\(photo.path)"))
        request.cachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        request.setValue("Bearer \(session.accessToken)", forHTTPHeaderField: "Authorization")
        request.setValue(configuration.publishableKey, forHTTPHeaderField: "apikey")
        request.setValue("no-store", forHTTPHeaderField: "Cache-Control")
        let settings = URLSessionConfiguration.ephemeral
        settings.urlCache = nil
        settings.requestCachePolicy = .reloadIgnoringLocalAndRemoteCacheData
        let network = URLSession(configuration: settings)
        defer { network.invalidateAndCancel() }
        let (data, response) = try await network.data(for: request)
        try Task.checkCancellation()
        guard (response as? HTTPURLResponse)?.statusCode == 200, data.count == photo.byteCount,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == photo.digest else {
            throw ClientSharingError.invalidResponse
        }
        return data
    }
    func connections(workspace: UUID, client: UUID) async throws -> [FarrierClientConnection] {
        try await rpc("ff_share_connections", WorkspaceClient(p_workspace: workspace, p_client: client))
    }
    func invite(workspace: UUID, client: UUID, horses: [UUID]) async throws -> FarrierInvitation {
        struct Params: Encodable { let p_workspace: UUID; let p_client: UUID; let p_horses: [UUID] }
        let result: FarrierInvitation = try await rpc("ff_share_invite", Params(p_workspace: workspace, p_client: client, p_horses: horses))
        guard ClientInvitation.isValid(result.code), result.expiresAt.isFinite else { throw ClientSharingError.invalidResponse }
        return result
    }
    func revoke(_ connection: UUID) async throws {
        _ = try await client.rpc("ff_share_revoke", params: Connection(p_connection: connection)).execute()
    }
    func publicationState(connection: UUID, visit: UUID) async throws -> SharedPublicationState {
        struct Params: Encodable { let p_connection: UUID; let p_visit: UUID }
        let state: SharedPublicationState = try await rpc("ff_share_publication_state", Params(p_connection: connection, p_visit: visit))
        guard state.version >= 0 else { throw ClientSharingError.invalidResponse }
        return state
    }
    func publications(_ connection: UUID) async throws -> [SharedPublicationListing] {
        try await rpc("ff_share_publications", Connection(p_connection: connection))
    }
    func unpublish(_ listing: SharedPublicationListing, connection: UUID) async throws {
        struct Params: Encodable { let p_connection: UUID; let p_visit: UUID; let p_version: Int64 }
        _ = try await client.rpc("ff_share_unpublish", params: Params(p_connection: connection, p_visit: listing.visitID, p_version: listing.version)).execute()
    }
    func stage(_ input: SharedPublicationInput) async throws -> SharedPublicationStage {
        struct Params: Encodable { let p_input: SharedPublicationInput }
        return try await rpc("ff_share_stage", Params(p_input: input))
    }
    func upload(_ asset: SharedPublicationStage.Asset, data: Data) async throws {
        guard data.count == asset.byteCount, SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == asset.digest,
              asset.path.split(separator: "/").count == 2,
              UUID(uuidString: String(asset.path.split(separator: "/")[0])) != nil,
              asset.path.hasSuffix("/\(asset.id.uuidString.lowercased()).jpg") else { throw ClientSharingError.invalidResponse }
        let receipt = try await client.storage.from(Self.bucket).upload(asset.path, data: data,
            options: FileOptions(cacheControl: "0", contentType: "image/jpeg", upsert: false))
        guard receipt.fullPath == "\(Self.bucket)/\(asset.path)" else { throw ClientSharingError.invalidResponse }
    }
    func verify(_ asset: SharedPublicationStage.Asset, manifest: SharedPublicationInput.Photo) async throws {
        let descriptor = SharedPhoto(id: asset.id, path: asset.path, digest: manifest.digest, byteCount: manifest.byteCount,
            pixelWidth: manifest.pixelWidth, pixelHeight: manifest.pixelHeight, createdAt: 0)
        let data = try await photo(descriptor)
        try descriptor.validate(data)
    }
    func finalize(_ revision: UUID) async throws -> SharedPublicationReceipt { try await rpc("ff_share_finalize", Revision(p_revision: revision)) }
    func abandon(_ revision: UUID) async throws { _ = try await client.rpc("ff_share_abandon", params: Revision(p_revision: revision)).execute() }
    func cleanup(_ workspace: UUID) async throws {
        struct Params: Encodable { let p_workspace: UUID }
        let paths: [String] = try await rpc("ff_share_cleanup", Params(p_workspace: workspace))
        guard paths.count <= 100, paths.allSatisfy({ path in
            let parts = path.split(separator: "/", omittingEmptySubsequences: false)
            return parts.count == 2 && parts[0] == Substring(workspace.uuidString.lowercased()) &&
                parts[1].hasSuffix(".jpg") && UUID(uuidString: String(parts[1].dropLast(4))) != nil
        }) else { throw ClientSharingError.invalidResponse }
        if !paths.isEmpty { _ = try await client.storage.from(Self.bucket).remove(paths: paths) }
    }
}
