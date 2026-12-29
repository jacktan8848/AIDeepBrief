import Foundation
import SwiftUI

enum ConnectionState: Equatable {
    case unconfigured
    case syncing
    case connected(model: String)
    case offline(reason: String)

    var label: String {
        switch self {
        case .unconfigured:
            return "未连接"
        case .syncing:
            return "同步中…"
        case .connected(let model):
            return model.isEmpty ? "云端已连接" : "已连接 · \(model)"
        case .offline:
            return "离线模式"
        }
    }

    var isConnected: Bool {
        if case .connected = self { return true }
        return false
    }
}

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

    // Build-time injected defaults from GitHub Secrets / Codemagic env vars
    let presetServerURL: String
    let presetAccessToken: String

    var hasBuildPreset: Bool {
        !presetServerURL.isEmpty && !presetAccessToken.isEmpty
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
    @Published var connectionState: ConnectionState = .unconfigured
    @Published var lastSyncedAt: Date?
    @Published var activeToast: ToastMessage?
    @Published var showToast = false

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
        let bundledURL = Self.sanitizedInfoPlistValue(forKey: "DefaultServerURL")
        let bundledToken = Self.sanitizedInfoPlistValue(forKey: "DefaultAccessToken")
        self.presetServerURL = bundledURL
        self.presetAccessToken = bundledToken

        let ud = UserDefaults.standard
        let savedURL = (ud.string(forKey: Keys.serverURL) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let savedToken = (ud.string(forKey: Keys.accessToken) ?? "").trimmingCharacters(in: .whitespacesAndNewlines)

        // Zero-config: automatically fall back to build-time injected server credentials
        self.serverURL = savedURL.isEmpty ? bundledURL : savedURL
        self.accessToken = savedToken.isEmpty ? bundledToken : savedToken

        if savedURL.isEmpty && !bundledURL.isEmpty {
            ud.set(bundledURL, forKey: Keys.serverURL)
        }
        if savedToken.isEmpty && !bundledToken.isEmpty {
            ud.set(bundledToken, forKey: Keys.accessToken)
        }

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

        if !self.serverURL.isEmpty && !self.accessToken.isEmpty {
            self.connectionState = .syncing
        }
    }

    private static func sanitizedInfoPlistValue(forKey key: String) -> String {
        guard let raw = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            return ""
        }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty || (trimmed.hasPrefix("$(") && trimmed.hasSuffix(")")) {
            return ""
        }
        return trimmed
    }

    func showToastMessage(_ text: String, icon: String = "checkmark.circle.fill", isError: Bool = false) {
        activeToast = ToastMessage(icon: icon, text: text, isError: isError)
        showToast = true
    }

    func bootstrap() async {
        if reminderEnabled {
            _ = await NotificationManager.shared.scheduleDailyReminder(hour: reminderHour, minute: reminderMinute)
        }
        guard isConfigured else {
            connectionState = .unconfigured
            return
        }
        await refreshAll(silent: true)
    }

    func refreshIfStale(minInterval: TimeInterval = 60) async {
        guard isConfigured, !isLoading else { return }
        if let last = lastSyncedAt, Date().timeIntervalSince(last) < minInterval {
            return
        }
        await refreshAll(silent: true)
    }

    func handleDeepLink(_ url: URL) async {
        guard url.scheme?.lowercased() == "aideepbrief",
              url.host?.lowercased() == "config",
              let comps = URLComponents(url: url, resolvingAgainstBaseURL: false),
              let items = comps.queryItems else {
            return
        }
        let incomingURL = items.first(where: { $0.name == "url" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let incomingToken = items.first(where: { $0.name == "token" })?.value?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !incomingURL.isEmpty, !incomingToken.isEmpty else { return }

        serverURL = incomingURL
        accessToken = incomingToken
        Haptics.success()
        showToastMessage("云端配置已自动导入，正在同步…", icon: "icloud.and.arrow.down")
        await refreshAll(silent: false)
    }

    func restoreBuildPreset() async {
        guard hasBuildPreset else { return }
        serverURL = presetServerURL
        accessToken = presetAccessToken
        showToastMessage("已恢复内置云端配置", icon: "arrow.counterclockwise")
        await refreshAll(silent: false)
    }

    func refreshAll(silent: Bool = false) async {
        guard isConfigured else {
            connectionState = .unconfigured
            return
        }
        isLoading = true
        errorMessage = nil
        if !connectionState.isConnected {
            connectionState = .syncing
        }
        defer { isLoading = false }

        do {
            async let verifyTask = apiClient.verifyConnection()
            async let reportsTask = apiClient.fetchReports()
            async let notesTask = apiClient.fetchNotes()
            async let discussionsTask = apiClient.fetchDiscussions()

            let (verifyRes, reportsRes, fetchedNotes, fetchedDiscussions) = try await (
                verifyTask, reportsTask, notesTask, discussionsTask
            )

            reports = reportsRes.reports
            notes = fetchedNotes
            discussions = fetchedDiscussions
            isOfflineMode = false
            lastSyncedAt = Date()
            connectionState = .connected(model: verifyRes.aiConfigured ? verifyRes.model : "")

            cache.saveReportsCache(reportsRes)
            cache.saveNotesCache(fetchedNotes)
            cache.saveDiscussionsCache(fetchedDiscussions)

            if reportsRes.assetsVersion != lastAssetsVersion || !cache.isFileCached("assets/style.css") {
                await syncStaticAssets(version: reportsRes.assetsVersion)
            }
            // Auto-cache the latest 5 reports in the background for offline commute reading
            await autoCacheLatestReports(count: 5)

            if !silent {
                Haptics.success()
                showToastMessage("已同步 \(reports.count) 期深度内参", icon: "checkmark.icloud.fill")
            }
        } catch {
            isOfflineMode = true
            errorMessage = error.localizedDescription
            connectionState = .offline(reason: error.localizedDescription)
            if !silent {
                Haptics.warning()
                showToastMessage(error.localizedDescription, icon: "wifi.slash", isError: true)
            }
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
        Haptics.light()
        if let idx = reports.firstIndex(where: { $0.file == report.file }) {
            reports[idx].isBookmarked = nextValue
            persistReportsCacheSnapshot()
        }
        showToastMessage(
            nextValue ? "已收藏本期内参" : "已取消收藏",
            icon: nextValue ? "bookmark.fill" : "bookmark.slash"
        )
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
        Haptics.success()
        showToastMessage("灵感速记已云端保存", icon: "highlighter")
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
        showToastMessage("本地缓存已清空", icon: "trash")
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
