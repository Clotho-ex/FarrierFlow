import Foundation
import Observation
import OSLog
import SwiftData

nonisolated final class VisitSummaryDocument: Identifiable, Sendable {
    let id = UUID()
    let url: URL
    private let directory: URL

    init(data: Data, root: URL = FileManager.default.temporaryDirectory) throws {
        directory = root.appending(path: "FarrierFlow-VisitSummary-\(UUID().uuidString)", directoryHint: .isDirectory)
        url = directory.appending(path: "Visit Summary.pdf")
        do {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true,
                attributes: [.protectionKey: FileProtectionType.complete])
            try data.write(to: url, options: [.atomic, .completeFileProtection])
        }
        catch { remove(); throw error }
    }

    func remove() {
        do {
            if FileManager.default.fileExists(atPath: directory.path) { try FileManager.default.removeItem(at: directory) }
        } catch {
            Logger(subsystem: "com.farrierflow.yusufcan.FarrierFlow", category: "VisitSummary")
                .error("Couldn’t remove temporary visit summary: \(error)")
        }
    }
    deinit { remove() }
}

nonisolated struct VisitSummaryDocumentWriter: Sendable {
    let root: URL
    init(root: URL = FileManager.default.temporaryDirectory) { self.root = root }

    func write(_ content: VisitSummaryPDFContent, fileStore: PhotographFileStore) async throws -> VisitSummaryDocument {
        let worker = Task.detached(priority: .userInitiated) {
            try Task.checkCancellation()
            let data = try VisitSummaryPDFRenderer().render(content, fileStore: fileStore)
            try Task.checkCancellation()
            let document = try VisitSummaryDocument(data: data, root: root)
            do { try Task.checkCancellation(); return document }
            catch { document.remove(); throw error }
        }
        return try await withTaskCancellationHandler { try await worker.value } onCancel: { worker.cancel() }
    }
}

@MainActor @Observable
final class VisitSummaryPreviewModel {
    private(set) var document: VisitSummaryDocument?
    private(set) var isPreparing = false
    private(set) var failure: VisitSummaryError?
    var alert: FeatureAlert?

    func prepare(_ request: VisitSummaryRequest, in container: ModelContainer, library: PhotographLibrary,
                 now: Date, calendar: Calendar, locale: Locale, writer: VisitSummaryDocumentWriter = .init()) async {
        guard !isPreparing else { return }
        clear()
        failure = nil
        isPreparing = true
        defer { isPreparing = false }
        do {
            try request.checkCurrent(in: container, library: library, now: now, locale: locale)
            let content = try request.content(calendar: calendar, locale: locale, reviewedAt: now)
            let prepared = try await writer.write(content, fileStore: library.fileStore)
            do {
                try Task.checkCancellation()
                try request.checkCurrent(in: container, library: library, now: now, locale: locale)
                document = prepared
            } catch { prepared.remove(); throw error }
        } catch is CancellationError { failure = nil }
        catch let error as VisitSummaryError { failure = error }
        catch { failure = .unavailable }
    }

    func prepareShare(_ request: VisitSummaryRequest, in container: ModelContainer, library: PhotographLibrary,
                      now: Date, locale: Locale) -> VisitSummaryDocument? {
        do {
            try request.checkCurrent(in: container, library: library, now: now, locale: locale)
            guard let document, FileManager.default.fileExists(atPath: document.url.path) else {
                throw VisitSummaryError.unavailable
            }
            return document
        } catch {
            failure = (error as? VisitSummaryError) ?? .unavailable
            clear()
            return nil
        }
    }

    func clear() { document?.remove(); document = nil }
}
