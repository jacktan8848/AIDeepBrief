import Foundation
import SwiftUI

@MainActor
final class AppStore: ObservableObject {
    private enum Keys {
        static let serverURL = "ai_brief_server_url"
        static let accessToken = "ai_brief_access_token"
        static let reminderEnabled = "ai_brief_reminder_enabled"
        static let reminderHour = "ai_brief_reminder_hour"
        static let reminderMinute = "ai_brief_reminder_minute"
        static let assetsVersion = "ai_brief_assets_version"
    }

    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: Keys.serverURL) }
    }
    @Published var accessToken: String {
        didSet { UserDefaults.standard.set(accessToken, forKey: Keys.accessToken) }
    }
    @Published var reminderEnabled: Bool {
        didSet { UserDefaults.standard.set(reminderEnabled, forKey: Keys.reminderEnabled) }
    }
    @Published var reminderHour: Int {
        didSet { UserDefaults.standard.set(reminderHour, forKey: Keys.reminderHour) }
    }
    @Published var reminderMinute: Int {
        didSet { UserDefaults.standard.set(reminderMinute, forKey: Keys.reminderMinute) }
    }

    @Published var reports: [ReportItem] = []
    @Published var notes: [NoteItem] = []
    @Published var discussions: [DiscussionSummary] = []
    @Published var cachedReportFiles: Set<String> = []
    @Published var isLoading = false
    @Published var isOfflineMode = false
    @Published var errorMessage: String?
    @Published var selectedTab = 0

    let cache = OfflineCacheManager.shared
    private var lastAssetsVersion: String {
        get { UserDefaults.standard.string(forKey: Keys.assetsVersion) ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: Keys.assetsVersion) }
    }

    var isConfigured: Bool {
        !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty &&
        !accessToken.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    var apiClient: APIClient {
        APIClient(baseURL: serverURL, token: accessToken)
    }

    init() {
        let ud = UserDefaults.standard
        self.serverURL = ud.string(forKey: Keys.serverURL) ?? ""
        self.accessToken = ud.string(forKey: Keys.accessToken) ?? ""
        self.reminderEnabled = ud.bool(forKey: Keys.reminderEnabled)
        let savedHour = ud.object(forKey: Keys.reminderHour) as? Int
        let savedMinute = ud.object(forKey: Keys.reminderMinute) as? Int
        self.reminderHour = savedHour ?? 9
        self.reminderMinute = savedMinute ?? 5

        // Load offline cache immediately for instant startup
        if let cached = cache.loadReportsCache() {
            self.reports = cached.reports
        }
        self.notes = cache.loadNotesCache()
        self.discussions = cache.loadDiscussionsCache()
        self.cachedReportFiles = cache.cachedReportFiles()
    }

    func bootstrap() async {
        if reminderEnabled {
            _ = await NotificationManager.shared.scheduleDailyReminder(hour: reminderHour, minute: reminderMinute)
        }
        guard isConfigured else { return }
        await refreshAll()
    }

    func refreshAll() async {
        guard isConfigured else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        do {
            async let reportsTask = apiClient.fetchReports()
            async let notesTask = apiClient.fetchNotes()
            async let discussionsTask = apiClient.fetchDiscussions()

            let (reportsRes, fetchedNotes, fetchedDiscussions) = try await (reportsTask, notesTask, discussionsTask)
            reports = reportsRes.reports
            notes = fetchedNotes
            discussions = fetchedDiscussions
            isOfflineMode = false

            cache.saveReportsCache(reportsRes)
            cache.saveNotesCache(fetchedNotes)
            cache.saveDiscussionsCache(fetchedDiscussions)

            if reportsRes.assetsVersion != lastAssetsVersion || !cache.isFileCached("assets/style.css") {
                await syncStaticAssets(version: reportsRes.assetsVersion)
            }
            // Auto-cache the latest 3 reports in the background for offline commute reading
            await autoCacheLatestReports(count: 3)
        } catch {
            isOfflineMode = true
            errorMessage = error.localizedDescription
        }
    }

    private func syncStaticAssets(version: String) async {
        for asset in ["assets/style.css", "assets/app.js"] {
            if let data = try? await apiClient.fetchRawContent(relativePath: asset) {
                _ = try? cache.saveRawFile(data, relativePath: asset)
            }
        }
        lastAssetsVersion = version
    }

    private func autoCacheLatestReports(count: Int) async {
        for item in reports.prefix(count) {
            if !cache.isFileCached(item.file) {
                if let data = try? await apiClient.fetchRawContent(relativePath: item.file) {
                    _ = try? cache.saveRawFile(data, relativePath: item.file)
                }
            }
        }
        cachedReportFiles = cache.cachedReportFiles()
    }

    func ensureReportCached(_ report: ReportItem) async throws -> URL {
        if !cache.isFileCached("assets/style.css"), isConfigured {
            await syncStaticAssets(version: lastAssetsVersion)
        }
        if cache.isFileCached(report.file) {
            // Opportunistically refresh in background when online? Keep fast instant open from cache.
            return cache.localURL(for: report.file)
        }
        let data = try await apiClient.fetchRawContent(relativePath: report.file)
        let localURL = try cache.saveRawFile(data, relativePath: report.file)
        cachedReportFiles = cache.cachedReportFiles()
        return localURL
    }

    func cacheAllReports() async -> (cached: Int, failed: Int) {
        guard isConfigured else { return (0, reports.count) }
        await syncStaticAssets(version: lastAssetsVersion)
        var okCount = 0
        var failCount = 0
        for item in reports {
            do {
                let data = try await apiClient.fetchRawContent(relativePath: item.file)
                _ = try cache.saveRawFile(data, relativePath: item.file)
                okCount += 1
            } catch {
                failCount += 1
            }
        }
        cachedReportFiles = cache.cachedReportFiles()
        return (okCount, failCount)
    }

    func markAsRead(_ report: ReportItem) async {
        guard !report.isRead else { return }
        if let idx = reports.firstIndex(where: { $0.file == report.file }) {
            reports[idx].isRead = true
            persistReportsCacheSnapshot()
        }
        guard isConfigured else { return }
        _ = try? await apiClient.updateReportState(reportFile: report.file, isRead: true)
    }

    func toggleBookmark(_ report: ReportItem) async {
        let nextValue = !report.isBookmarked
        if let idx = reports.firstIndex(where: { $0.file == report.file }) {
            reports[idx].isBookmarked = nextValue
            persistReportsCacheSnapshot()
        }
        guard isConfigured else { return }
        _ = try? await apiClient.updateReportState(reportFile: report.file, isBookmarked: nextValue)
    }

    func addNote(reportFile: String, quote: String, note: String, sectionTitle: String = "") async throws -> NoteItem {
        let created = try await apiClient.createNote(
            reportFile: reportFile,
            quote: quote,
            note: note,
            sectionTitle: sectionTitle
        )
        notes.insert(created, at: 0)
        cache.saveNotesCache(notes)
        if let idx = reports.firstIndex(where: { $0.file == reportFile }) {
            reports[idx].noteCount += 1
            persistReportsCacheSnapshot()
        }
        return created
    }

    func deleteNote(_ note: NoteItem) async {
        notes.removeAll { $0.id == note.id }
        cache.saveNotesCache(notes)
        if let idx = reports.firstIndex(where: { $0.file == note.reportFile }) {
            reports[idx].noteCount = max(0, reports[idx].noteCount - 1)
            persistReportsCacheSnapshot()
        }
        guard isConfigured else { return }
        try? await apiClient.deleteNote(id: note.id)
    }

    func refreshDiscussions() async {
        guard isConfigured else { return }
        if let list = try? await apiClient.fetchDiscussions() {
            discussions = list
            cache.saveDiscussionsCache(list)
        }
    }

    func deleteDiscussion(_ summary: DiscussionSummary) async {
        discussions.removeAll { $0.id == summary.id }
        cache.saveDiscussionsCache(discussions)
        if let idx = reports.firstIndex(where: { $0.file == summary.reportFile }) {
            reports[idx].discussionCount = max(0, reports[idx].discussionCount - 1)
            persistReportsCacheSnapshot()
        }
        guard isConfigured else { return }
        try? await apiClient.deleteDiscussion(id: summary.id)
    }

    func notesForReport(_ reportFile: String) -> [NoteItem] {
        notes.filter { $0.reportFile == reportFile }
    }

    func reportTitle(for reportFile: String) -> String {
        reports.first(where: { $0.file == reportFile })?.title ?? reportFile
    }

    func clearCache() {
        cache.clearAll()
        cachedReportFiles = []
        lastAssetsVersion = ""
    }

    private func persistReportsCacheSnapshot() {
        let snapshot = ReportsResponse(
            dimensionsRotation: [],
            assetsVersion: lastAssetsVersion,
            reports: reports
        )
        cache.saveReportsCache(snapshot)
    }
}
