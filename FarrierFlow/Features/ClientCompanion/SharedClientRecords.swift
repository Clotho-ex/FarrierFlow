import Foundation
import CryptoKit
import ImageIO
import UniformTypeIdentifiers

nonisolated enum ClientSharingError: Error, Equatable { case unavailable, invalidResponse, syncRequired, invalidInvitation, rateLimited, changed }
nonisolated enum ClientInvitation {
    static func isValid(_ value: String) -> Bool {
        value.utf8.count == 104 && value.range(of: "^FF-[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\.[0-9a-fA-F]{64}$", options: .regularExpression) != nil
    }
}
nonisolated struct SharingCapabilities: Codable, Sendable {
    let protocolVersion: Int
    let invitationLifetimeDays: Int
    let ready: Bool
    let deletionCleanupVersion: Int
    var isSupported: Bool { ready && protocolVersion == 1 && deletionCleanupVersion == 1 }
}
nonisolated struct SharedConnection: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let businessName: String
}
nonisolated struct SharedHorseIdentity: Hashable, Sendable {
    let connectionID: UUID
    let horseID: UUID
    var key: String { "\(connectionID)/\(horseID)" }
}
nonisolated struct SharedPhotoIdentity: Hashable, Sendable {
    let summary: SharedVisitIdentity
    let assetID: UUID
}
nonisolated enum ClientCompanionRoute: Hashable, Sendable {
    case horse(SharedHorseIdentity), visit(SharedVisitIdentity), photo(SharedPhotoIdentity)
}
nonisolated struct SharedHorse: Codable, Identifiable, Hashable, Sendable {
    let connectionID: UUID
    let horseID: UUID
    let name: String
    let summaryCount: Int
    var id: String { "\(connectionID)/\(horseID)" }
}
nonisolated struct SharedAppointment: Codable, Identifiable, Hashable, Sendable {
    let connectionID: UUID
    let appointmentID: UUID
    let startDate: Double
    var timeZoneIdentifier: String? = nil
    let location: String?
    let horseIDs: [UUID]
    var id: String { "\(connectionID)/\(appointmentID)" }
    var date: Date { Date(timeIntervalSince1970: startDate) }
}
nonisolated struct SharedBooking: Codable, Hashable, Sendable {
    let appointmentID: UUID
    let startDate: Double
    var timeZoneIdentifier: String? = nil
    let location: String?
}
nonisolated struct SharedPhoto: Codable, Identifiable, Hashable, Sendable {
    let id: UUID
    let path: String
    let digest: String
    let byteCount: Int
    let pixelWidth: Int
    let pixelHeight: Int
    let createdAt: Double
    func validate(_ data: Data) throws {
        guard isValid, data.count == byteCount,
              SHA256.hash(data: data).map({ String(format: "%02x", $0) }).joined() == digest,
              let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetType(source) == UTType.jpeg.identifier as CFString,
              CGImageSourceGetCount(source) == 1, CGImageSourceGetStatus(source) == .statusComplete,
              let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.intValue == pixelWidth,
              (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.intValue == pixelHeight else {
            throw ClientSharingError.invalidResponse
        }
    }
    var isValid: Bool {
        let parts = path.split(separator: "/", omittingEmptySubsequences: false)
        return parts.count == 2 && UUID(uuidString: String(parts[0])) != nil &&
            parts[1] == Substring(id.uuidString.lowercased() + ".jpg") &&
            (1...8_388_608).contains(byteCount) && (1...2048).contains(pixelWidth) && (1...2048).contains(pixelHeight) &&
            digest.range(of: "^[0-9a-f]{64}$", options: .regularExpression) != nil && createdAt.isFinite
    }
}
nonisolated struct SharedSummaryHorse: Codable, Identifiable, Hashable, Sendable {
    let horseID: UUID
    let name: String
    let wasServiced: Bool
    let services: [String]
    let note: String?
    let photos: [SharedPhoto]
    let includesNextAppointment: Bool
    let nextAppointment: SharedBooking?
    var id: UUID { horseID }
}
nonisolated struct SharedVisitIdentity: Hashable, Sendable {
    let connectionID: UUID
    let visitID: UUID
    var key: String { "\(connectionID)/\(visitID)" }
}
nonisolated struct SharedVisitSummary: Codable, Identifiable, Hashable, Sendable {
    let connectionID: UUID
    let visitID: UUID
    let revisionID: UUID
    let businessName: String?
    let clientName: String?
    let startedAt: Double
    let location: String?
    let horses: [SharedSummaryHorse]
    var id: String { "\(connectionID)/\(visitID)" }
    var date: Date { Date(timeIntervalSince1970: startedAt) }
}
nonisolated struct SharedClientFeed: Codable, Sendable {
    let connections: [SharedConnection]
    let horses: [SharedHorse]
    let appointments: [SharedAppointment]
    let summaries: [SharedVisitSummary]
    let updatedAt: Double
    static let empty = Self(connections: [], horses: [], appointments: [], summaries: [], updatedAt: 0)
    func validate() throws {
        let connections = Set(connections.map(\.id))
        guard connections.count == self.connections.count, connections.count <= 200,
              horses.count <= 10_000, appointments.count <= 20_000, summaries.count <= 20,
              Set(horses.map(\.id)).count == horses.count,
              Set(appointments.map(\.id)).count == appointments.count, updatedAt.isFinite,
              horses.allSatisfy({ connections.contains($0.connectionID) && $0.summaryCount >= 0 }),
              appointments.allSatisfy({ appointment in appointment.startDate.isFinite && (appointment.timeZoneIdentifier.map { TimeZone(identifier: $0) != nil } ?? true) && connections.contains(appointment.connectionID) && !appointment.horseIDs.isEmpty &&
                  appointment.horseIDs.allSatisfy { id in horses.contains { $0.connectionID == appointment.connectionID && $0.horseID == id } } }) else {
            throw ClientSharingError.invalidResponse
        }
        for summary in summaries { try summary.validate() }
    }
}
nonisolated extension SharedVisitSummary {
    func validate() throws {
        guard startedAt.isFinite, !horses.isEmpty, horses.count <= 50, Set(horses.map(\.id)).count == horses.count,
              horses.allSatisfy({ $0.photos.count <= 100 && $0.services.count <= 5000 && ($0.note?.utf8.count ?? 0) <= 65536 &&
                  $0.photos.allSatisfy(\.isValid) && ($0.nextAppointment?.startDate.isFinite ?? true) && ($0.nextAppointment?.timeZoneIdentifier.map { TimeZone(identifier: $0) != nil } ?? true) }) else {
            throw ClientSharingError.invalidResponse
        }
    }
}
nonisolated struct SharedHistoryPage: Codable, Sendable {
    let summaries: [SharedVisitSummary]
    let hasMore: Bool
    let nextBefore: String?
    let nextBeforeVisitID: UUID?
}
nonisolated struct FarrierClientConnection: Codable, Identifiable, Sendable {
    let id: UUID
    let clientID: UUID
    let status: String
    let createdAt: Double
    let expiresAt: Double?
    let horseIDs: [UUID]
}
nonisolated struct FarrierInvitation: Codable, Identifiable, Sendable {
    let connectionID: UUID
    let code: String
    let expiresAt: Double
    var id: UUID { connectionID }
}
nonisolated struct SharedPublicationInput: Codable, Sendable {
    struct Photo: Codable, Sendable {
        let photoID: UUID
        let digest: String
        let byteCount: Int
        let pixelWidth: Int
        let pixelHeight: Int
    }
    struct Horse: Codable, Sendable {
        let horseID: UUID
        let note: String?
        let photos: [Photo]
        let nextAppointmentID: UUID?
        enum CodingKeys: String, CodingKey { case horseID, note, photos, nextAppointmentID }
        func encode(to encoder: any Encoder) throws {
            var c = encoder.container(keyedBy: CodingKeys.self)
            try c.encode(horseID, forKey: .horseID)
            try c.encode(note, forKey: .note)
            try c.encode(photos, forKey: .photos)
            try c.encode(nextAppointmentID, forKey: .nextAppointmentID)
        }
    }
    let connectionID: UUID
    let visitID: UUID
    let operationID: UUID
    let expectedRevisions: [String: Int64]
    let expectedPublicationVersion: Int64
    let includesNextAppointment: Bool
    let horses: [Horse]
}
nonisolated struct SharedPublicationStage: Codable, Sendable {
    struct Asset: Codable, Sendable {
        let photoID: UUID
        let id: UUID
        let path: String
        let digest: String
        let byteCount: Int
        let uploaded: Bool
    }
    let revisionID: UUID
    let expectedVersion: Int64
    let status: String
    let assets: [Asset]
}
nonisolated struct SharedPublicationReceipt: Codable, Sendable {
    let revisionID: UUID
    let version: Int64
    let publishedAt: Double
}
nonisolated struct SharedPublicationListing: Codable, Identifiable, Sendable {
    let visitID: UUID
    let version: Int64
    let revisionID: UUID
    let startedAt: Double
    let horseNames: [String]
    var id: UUID { visitID }
}

nonisolated struct SharedPublicationState: Codable, Sendable { let version: Int64 }
