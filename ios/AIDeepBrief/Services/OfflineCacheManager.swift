import Foundation

final class OfflineCacheManager {
    static let shared = OfflineCacheManager()

    let cacheRoot: URL
    private let fm = FileManager.default
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private init() {
        let caches = fm.urls(for: .cachesDirectory, in: .userDomainMask).first!
        cacheRoot = caches.appendingPathComponent("AIDeepBriefCache", isDirectory: true)
        try? fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
    }

    func localURL(for relativePath: String) -> URL {
        let cleaned = relativePath.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
        return cacheRoot.appendingPathComponent(cleaned)
    }

    func isFileCached(_ relativePath: String) -> Bool {
        fm.fileExists(atPath: localURL(for: relativePath).path)
    }

    func saveRawFile(_ data: Data, relativePath: String) throws -> URL {
        let target = localURL(for: relativePath)
        try fm.createDirectory(at: target.deletingLastPathComponent(), withIntermediateDirectories: true)
        try data.write(to: target, options: .atomic)
        return target
    }

    func saveReportsCache(_ response: ReportsResponse) {
        if let data = try? encoder.encode(response) {
            _ = try? saveRawFile(data, relativePath: "meta/reports_cache.json")
        }
    }

    func loadReportsCache() -> ReportsResponse? {
        let url = localURL(for: "meta/reports_cache.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(ReportsResponse.self, from: data)
    }

    func saveNotesCache(_ notes: [NoteItem]) {
        if let data = try? encoder.encode(notes) {
            _ = try? saveRawFile(data, relativePath: "meta/notes_cache.json")
        }
    }

    func loadNotesCache() -> [NoteItem] {
        let url = localURL(for: "meta/notes_cache.json")
        guard let data = try? Data(contentsOf: url),
              let notes = try? decoder.decode([NoteItem].self, from: data) else {
            return []
        }
        return notes
    }

    func saveDiscussionsCache(_ discussions: [DiscussionSummary]) {
        if let data = try? encoder.encode(discussions) {
            _ = try? saveRawFile(data, relativePath: "meta/discussions_cache.json")
        }
    }

    func loadDiscussionsCache() -> [DiscussionSummary] {
        let url = localURL(for: "meta/discussions_cache.json")
        guard let data = try? Data(contentsOf: url),
              let list = try? decoder.decode([DiscussionSummary].self, from: data) else {
            return []
        }
        return list
    }

    func saveDiscussionDetail(_ detail: DiscussionDetail) {
        if let data = try? encoder.encode(detail) {
            _ = try? saveRawFile(data, relativePath: "meta/discussion_\(detail.id).json")
        }
    }

    func loadDiscussionDetail(id: String) -> DiscussionDetail? {
        let url = localURL(for: "meta/discussion_\(id).json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? decoder.decode(DiscussionDetail.self, from: data)
    }

    func cachedReportFiles() -> Set<String> {
        let reportsDir = cacheRoot.appendingPathComponent("reports", isDirectory: true)
        guard let files = try? fm.contentsOfDirectory(atPath: reportsDir.path) else {
            return []
        }
        return Set(files.filter { $0.hasSuffix(".html") }.map { "reports/\($0)" })
    }

    func cacheSizeBytes() -> Int64 {
        guard let enumerator = fm.enumerator(
            at: cacheRoot,
            includingPropertiesForKeys: [.fileSizeKey],
            options: [.skipsHiddenFiles]
        ) else {
            return 0
        }
        var total: Int64 = 0
        for case let fileURL as URL in enumerator {
            if let values = try? fileURL.resourceValues(forKeys: [.fileSizeKey]),
               let size = values.fileSize {
                total += Int64(size)
            }
        }
        return total
    }

    func clearAll() {
        try? fm.removeItem(at: cacheRoot)
        try? fm.createDirectory(at: cacheRoot, withIntermediateDirectories: true)
    }
}
