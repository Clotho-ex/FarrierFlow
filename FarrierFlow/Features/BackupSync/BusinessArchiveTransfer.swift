import Foundation

nonisolated struct BusinessArchiveTransfer: Sendable {
    let records: [SyncRecord]
    private let photoIDs: [UUID: UUID]

    static func importPlan(source: [SyncRecord], destination: [SyncRecord]) throws -> Self {
        guard let profile = destination.first, destination.count == 1, profile.kind == .businessProfile else {
            throw BusinessWorkspaceError.importRequiresEmptyBusiness
        }
        let previous = source.first { $0.kind == .businessProfile }
        if let oldCurrency = previous?.fields["currencyCode"], oldCurrency != profile.fields["currencyCode"] {
            throw BusinessWorkspaceError.differentCurrency
        }
        let operationalRecords = source.filter { $0.kind != .businessProfile }
        let newIDs = Dictionary(uniqueKeysWithValues: operationalRecords.map { ($0.id, UUID()) })
        var fields = profile.fields
        if case .integer(let previousNext) = previous?.fields["nextInvoiceNumber"],
           case .integer(let currentNext) = fields["nextInvoiceNumber"] {
            fields["nextInvoiceNumber"] = .integer(max(currentNext, previousNext))
        }
        let destinationProfile = SyncRecord(id: profile.id, kind: .businessProfile, fields: fields)
        let references: Set<String> = ["client", "currentBarn", "defaultService", "barn", "appointment",
            "horse", "plannedService", "visit", "visitHorse", "service", "billingHoldID", "invoice",
            "sourceVisit", "invoiceVisit", "sourceWorkItem"]
        let copied = try operationalRecords.map { record in
            guard let id = newIDs[record.id] else { throw BusinessWorkspaceError.archiveUnavailable }
            var fields = record.fields
            for (key, value) in record.fields where references.contains(key) {
                if case .string(let string) = value, let oldID = UUID(uuidString: string),
                   let newID = newIDs[oldID] {
                    fields[key] = .string(newID.uuidString.lowercased())
                }
            }
            return SyncRecord(id: id, kind: record.kind, fields: fields)
        }
        let photoSources = Set(operationalRecords.filter { $0.kind == .photograph }.map(\.id))
        let photos = newIDs.filter { photoSources.contains($0.key) }
        return Self(records: [destinationProfile] + copied, photoIDs: photos)
    }

    func stagePhotos(from source: PhotographFileStore) throws -> StagedArchivePhotos {
        guard !photoIDs.isEmpty else { return StagedArchivePhotos(directory: nil, ids: []) }
        let directory = try temporaryDirectory(purpose: "BusinessArchiveImport")
        do {
            for (original, copy) in photoIDs {
                guard try source.canonicalFileIsAvailable(for: original) else {
                    throw BusinessWorkspaceError.photoUnavailable
                }
                let path = directory.appending(path: PhotographConstants.filename(for: copy))
                try FileManager.default.copyItem(at: source.canonicalURL(for: original), to: path)
            }
            return StagedArchivePhotos(directory: directory, ids: Array(photoIDs.values))
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    static func export(records: [SyncRecord], history: [InvoiceHistoryArchive],
                       photos: PhotographFileStore) throws -> URL {
        let directory = try temporaryDirectory(purpose: "BusinessArchiveExport")
        let url = directory.appending(path: "FarrierFlow Business Archive.json")
        do {
            let encoder = JSONEncoder()
            encoder.dateEncodingStrategy = .iso8601
            let header = ExportHeader(records: records, savedInvoiceHistory: history.map {
                .init(savedAt: $0.capturedAt, invoiceIDs: $0.invoiceIDs, records: $0.records)
            })
            let data = try encoder.encode(header)
            // Append photos one at a time so exporting a large archive never loads
            // all of its JPEGs into memory at once.
            try Data(data.dropLast()).write(to: url, options: .completeFileProtectionUntilFirstUserAuthentication)
            let file = try FileHandle(forWritingTo: url)
            defer { try? file.close() }
            try file.seekToEnd()
            try file.write(contentsOf: Data(",\"photos\":[".utf8))
            var missing: [UUID] = []
            var first = true
            for record in records where record.kind == .photograph {
                guard try photos.canonicalFileIsAvailable(for: record.id) else {
                    missing.append(record.id)
                    continue
                }
                if !first { try file.write(contentsOf: Data(",".utf8)) }
                first = false
                let jpeg = try Data(contentsOf: photos.canonicalURL(for: record.id), options: .mappedIfSafe)
                try file.write(contentsOf: encoder.encode(ExportPhoto(id: record.id, jpeg: jpeg)))
            }
            try file.write(contentsOf: Data("],\"unavailablePhotoIDs\":".utf8))
            try file.write(contentsOf: encoder.encode(missing))
            try file.write(contentsOf: Data("}".utf8))
            try file.synchronize()
            return url
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
    }

    private struct ExportHeader: Encodable {
        let formatVersion = 1
        let records: [SyncRecord]
        let savedInvoiceHistory: [SavedInvoiceHistory]
    }

    private struct SavedInvoiceHistory: Encodable {
        let savedAt: Date
        let invoiceIDs: [UUID]
        let records: [SyncRecord]
    }

    private struct ExportPhoto: Encodable {
        let id: UUID
        let jpeg: Data
    }
}

nonisolated struct StagedArchivePhotos: Sendable {
    let directory: URL?
    let ids: [UUID]

    func install(in store: PhotographFileStore, tracking installed: inout [URL]) throws {
        guard let directory else { return }
        try store.prepareDirectories()
        for id in ids {
            let source = directory.appending(path: PhotographConstants.filename(for: id))
            let target = store.canonicalURL(for: id)
            try FileManager.default.moveItem(at: source, to: target)
            installed.append(target)
            try store.applyCompleteProtection(to: target)
        }
    }

    func remove() {
        if let directory { try? FileManager.default.removeItem(at: directory) }
    }
}

private nonisolated func temporaryDirectory(purpose: String) throws -> URL {
    let directory = FileManager.default.temporaryDirectory.appending(
        path: "\(purpose)-\(UUID())", directoryHint: .isDirectory)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
        attributes: [.protectionKey: FileProtectionType.completeUntilFirstUserAuthentication])
    return directory
}
