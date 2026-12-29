import SwiftUI
import Shimmer

struct FeedView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedFilter = "全部"
    @State private var searchText = ""

    private var allTags: [String] {
        var seen = Set<String>()
        var ordered: [String] = []
        for report in store.reports {
            for tag in report.tags where !seen.contains(tag) {
                seen.insert(tag)
                ordered.append(tag)
            }
        }
        return ordered
    }

    private var filterChips: [String] {
        ["全部", "未读", "已收藏"] + allTags
    }

    private var filteredReports: [ReportItem] {
        store.reports.filter { item in
            let matchesFilter: Bool
            switch selectedFilter {
            case "全部":
                matchesFilter = true
            case "未读":
                matchesFilter = !item.isRead
            case "已收藏":
                matchesFilter = item.isBookmarked
            default:
                matchesFilter = item.tags.contains(selectedFilter)
            }
            guard matchesFilter else { return false }

            let query = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
            guard !query.isEmpty else { return true }
            return item.title.lowercased().contains(query)
                || item.summary.lowercased().contains(query)
                || item.dimension.lowercased().contains(query)
                || item.tags.contains(where: { $0.lowercased().contains(query) })
        }
    }

    private var showFeaturedHero: Bool {
        selectedFilter == "全部" && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && !filteredReports.isEmpty
    }

    private var unreadCount: Int {
        store.reports.filter { !$0.isRead }.count
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EditorialTheme.paper.ignoresSafeArea()

                if !store.isConfigured && store.reports.isEmpty {
                    unconfiguredView
                } else {
                    mainFeed
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .automatic), prompt: "搜索标题、洞察摘要或主题")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("AI 深度思考")
                        .font(EditorialTheme.serif(17, weight: .bold))
                        .foregroundColor(EditorialTheme.ink)
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    connectionBadgeButton
                }
            }
            .navigationDestination(for: ReportItem.self) { report in
                ReportReaderView(report: report)
            }
        }
    }

    private var connectionBadgeButton: some View {
        Button {
            Haptics.light()
            Task { await store.refreshAll(silent: false) }
        } label: {
            HStack(spacing: 5) {
                if store.isLoading {
                    ProgressView()
                        .scaleEffect(0.75)
                } else {
                    Circle()
                        .fill(statusDotColor)
                        .frame(width: 7, height: 7)
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundColor(EditorialTheme.inkSecondary)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(EditorialTheme.surfaceSubtle)
            .clipShape(Capsule())
        }
        .disabled(!store.isConfigured || store.isLoading)
    }

    private var statusDotColor: Color {
        switch store.connectionState {
        case .connected: return EditorialTheme.success
        case .syncing: return EditorialTheme.accent
        case .offline: return .orange
        case .unconfigured: return EditorialTheme.inkMuted
        }
    }

    private var mastheadView: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(alignment: .firstTextBaseline) {
                Text("STRATEGIC BRIEFING")
                    .font(EditorialTheme.mono(10, weight: .bold))
                    .tracking(1.8)
                    .foregroundColor(EditorialTheme.accent)
                Spacer()
                if unreadCount > 0 {
                    Text("\(unreadCount) 期未读")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(EditorialTheme.inkMuted)
                } else if !store.reports.isEmpty {
                    Text("已全部读完")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(EditorialTheme.success)
                }
            }

            Text("每日战略内参")
                .font(EditorialTheme.serif(28, weight: .bold))
                .foregroundColor(EditorialTheme.ink)

            EditorialDivider()
                .padding(.top, 4)
        }
        .padding(.horizontal, 18)
        .padding(.top, 8)
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(filterChips, id: \.self) { chip in
                    let isSelected = selectedFilter == chip
                    Button {
                        Haptics.selection()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedFilter = chip
                        }
                    } label: {
                        Text(chip)
                            .font(.system(size: 13, weight: isSelected ? .semibold : .regular))
                            .padding(.horizontal, 13)
                            .padding(.vertical, 7)
                            .background(isSelected ? EditorialTheme.ink : EditorialTheme.surface)
                            .foregroundColor(isSelected ? EditorialTheme.paper : EditorialTheme.inkSecondary)
                            .clipShape(Capsule())
                            .overlay(
                                Capsule()
                                    .stroke(isSelected ? Color.clear : EditorialTheme.hairline, lineWidth: 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 4)
        }
    }

    private var mainFeed: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 16) {
                mastheadView

                if store.isOfflineMode {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.slash")
                            .font(.system(size: 12, weight: .semibold))
                        Text("离线阅读模式 · 正在展示本地缓存内参")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(EditorialTheme.accentSoft)
                    .foregroundColor(EditorialTheme.accent)
                    .cornerRadius(10)
                    .padding(.horizontal, 18)
                }

                filterBar

                if store.isLoading && store.reports.isEmpty {
                    VStack(spacing: 14) {
                        ForEach(0..<3, id: \.self) { _ in
                            EditorialSkeletonCard()
                        }
                    }
                    .padding(.horizontal, 18)
                } else if filteredReports.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 32, weight: .light))
                            .foregroundColor(EditorialTheme.inkMuted)
                        Text("暂无匹配的深度内参")
                            .font(.system(size: 15, weight: .medium))
                            .foregroundColor(EditorialTheme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 64)
                } else {
                    if showFeaturedHero, let hero = filteredReports.first {
                        NavigationLink(value: hero) {
                            FeaturedIssueCard(
                                report: hero,
                                isCached: store.cachedReportFiles.contains(hero.file)
                            )
                        }
                        .buttonStyle(.plain)
                        .contextMenu {
                            Button {
                                Task { await store.toggleBookmark(hero) }
                            } label: {
                                Label(hero.isBookmarked ? "取消收藏" : "收藏本期", systemImage: hero.isBookmarked ? "bookmark.slash" : "bookmark")
                            }
                        }
                        .padding(.horizontal, 18)

                        if filteredReports.count > 1 {
                            HStack {
                                Text("ARCHIVE · 往期内参")
                                    .font(EditorialTheme.mono(10, weight: .bold))
                                    .tracking(1.4)
                                    .foregroundColor(EditorialTheme.inkMuted)
                                Spacer()
                                Text("共 \(filteredReports.count - 1) 期")
                                    .font(.system(size: 11))
                                    .foregroundColor(EditorialTheme.inkMuted)
                            }
                            .padding(.horizontal, 18)
                            .padding(.top, 6)

                            ForEach(Array(filteredReports.dropFirst())) { item in
                                archiveRow(item)
                            }
                        }
                    } else {
                        ForEach(filteredReports) { item in
                            archiveRow(item)
                        }
                    }
                }
            }
            .padding(.bottom, 28)
        }
        .refreshable {
            await store.refreshAll(silent: false)
        }
    }

    private func archiveRow(_ item: ReportItem) -> some View {
        NavigationLink(value: item) {
            EditorialReportCard(
                report: item,
                isCached: store.cachedReportFiles.contains(item.file)
            )
        }
        .buttonStyle(.plain)
        .contextMenu {
            Button {
                Task { await store.toggleBookmark(item) }
            } label: {
                Label(item.isBookmarked ? "取消收藏" : "收藏本期", systemImage: item.isBookmarked ? "bookmark.slash" : "bookmark")
            }
        }
        .padding(.horizontal, 18)
    }

    private var unconfiguredView: some View {
        VStack(spacing: 18) {
            ZStack {
                RoundedRectangle(cornerRadius: 18, style: .continuous)
                    .fill(EditorialTheme.surface)
                    .frame(width: 68, height: 68)
                    .overlay(
                        RoundedRectangle(cornerRadius: 18, style: .continuous)
                            .stroke(EditorialTheme.hairline, lineWidth: 0.75)
                    )
                Image(systemName: "book.closed.fill")
                    .font(.system(size: 28))
                    .foregroundColor(EditorialTheme.accent)
            }

            VStack(spacing: 8) {
                Text("接入你的私人内参云端")
                    .font(EditorialTheme.serif(22, weight: .bold))
                    .foregroundColor(EditorialTheme.ink)
                Text("在 GitHub Secrets 中预置服务器地址与 Token 后，每次打包安装都将自动接入并同步，无需手动配置。")
                    .font(.system(size: 14))
                    .foregroundColor(EditorialTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .lineSpacing(4)
                    .padding(.horizontal, 36)
            }

            Button {
                store.selectedTab = 3
            } label: {
                Text("前往偏好设置")
                    .font(.system(size: 15, weight: .semibold))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(EditorialTheme.ink)
                    .foregroundColor(EditorialTheme.paper)
                    .clipShape(Capsule())
            }
            .padding(.top, 6)
        }
        .padding()
    }
}

// MARK: - Featured Latest Issue Card
private struct FeaturedIssueCard: View {
    let report: ReportItem
    let isCached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 8) {
                Text("LATEST ISSUE")
                    .font(EditorialTheme.mono(10, weight: .bold))
                    .tracking(1.4)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(EditorialTheme.accent)
                    .foregroundColor(.white)
                    .cornerRadius(4)

                Text(report.issueLabel)
                    .font(EditorialTheme.mono(11, weight: .bold))
                    .foregroundColor(EditorialTheme.accent)

                Text("·")
                    .foregroundColor(EditorialTheme.inkMuted)

                Text(report.date)
                    .font(.system(size: 12))
                    .foregroundColor(EditorialTheme.inkMuted)

                Spacer()

                if !report.isRead {
                    Circle()
                        .fill(EditorialTheme.accent)
                        .frame(width: 8, height: 8)
                }
                if report.isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 12))
                        .foregroundColor(EditorialTheme.accent)
                }
            }

            Text(report.title)
                .font(EditorialTheme.serif(22, weight: .bold))
                .foregroundColor(EditorialTheme.ink)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)

            Text(report.summary)
                .font(.system(size: 14.5))
                .foregroundColor(EditorialTheme.inkSecondary)
                .lineSpacing(5)
                .lineLimit(4)
                .multilineTextAlignment(.leading)

            EditorialDivider()

            HStack(spacing: 8) {
                if !report.dimension.isEmpty {
                    Text(report.dimension)
                        .font(.system(size: 11, weight: .medium))
                        .foregroundColor(EditorialTheme.editorialNavy)
                        .padding(.horizontal, 8)
                        .padding(.vertical, 4)
                        .background(EditorialTheme.editorialNavy.opacity(0.09))
                        .cornerRadius(5)
                        .lineLimit(1)
                }

                Spacer()

                HStack(spacing: 10) {
                    if isCached {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 11))
                            .foregroundColor(EditorialTheme.success.opacity(0.85))
                    }
                    if report.noteCount > 0 {
                        Label("\(report.noteCount)", systemImage: "highlighter")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(EditorialTheme.inkMuted)
                    }
                    if report.discussionCount > 0 {
                        Label("\(report.discussionCount)", systemImage: "text.bubble")
                            .font(.system(size: 11, weight: .medium))
                            .foregroundColor(EditorialTheme.inkMuted)
                    }
                    Text("阅读全文 →")
                        .font(.system(size: 12, weight: .semibold))
                        .foregroundColor(EditorialTheme.accent)
                }
            }
        }
        .padding(20)
        .background(EditorialTheme.surface)
        .cornerRadius(16)
        .overlay(
            RoundedRectangle(cornerRadius: 16)
                .stroke(EditorialTheme.hairline, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.045), radius: 14, x: 0, y: 6)
    }
}

// MARK: - Editorial Archive Card
private struct EditorialReportCard: View {
    let report: ReportItem
    let isCached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if !report.isRead {
                    Circle()
                        .fill(EditorialTheme.accent)
                        .frame(width: 7, height: 7)
                }

                Text(report.issueLabel)
                    .font(EditorialTheme.mono(11, weight: .bold))
                    .foregroundColor(EditorialTheme.editorialNavy)

                Text("·")
                    .foregroundColor(EditorialTheme.inkMuted)

                Text(report.date)
                    .font(.system(size: 12))
                    .foregroundColor(EditorialTheme.inkMuted)

                if !report.dimension.isEmpty {
                    Text("· \(report.dimension)")
                        .font(.system(size: 12))
                        .foregroundColor(EditorialTheme.inkMuted)
                        .lineLimit(1)
                }

                Spacer()

                if isCached {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.system(size: 11))
                        .foregroundColor(EditorialTheme.success.opacity(0.75))
                }
                if report.isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.system(size: 11))
                        .foregroundColor(EditorialTheme.accent)
                }
            }

            Text(report.title)
                .font(EditorialTheme.serif(17.5, weight: .semibold))
                .foregroundColor(EditorialTheme.ink)
                .lineSpacing(3)
                .multilineTextAlignment(.leading)
                .lineLimit(3)

            Text(report.summary)
                .font(.system(size: 13.5))
                .foregroundColor(EditorialTheme.inkSecondary)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .lineLimit(2)

            HStack(spacing: 6) {
                ForEach(report.tags.prefix(3), id: \.self) { tag in
                    Text(tag)
                        .font(.system(size: 11, weight: .medium))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .background(EditorialTheme.surfaceSubtle)
                        .foregroundColor(EditorialTheme.inkSecondary)
                        .cornerRadius(5)
                }

                Spacer()

                if report.noteCount > 0 {
                    Label("\(report.noteCount)", systemImage: "highlighter")
                        .font(.system(size: 11))
                        .foregroundColor(EditorialTheme.inkMuted)
                }
                if report.discussionCount > 0 {
                    Label("\(report.discussionCount)", systemImage: "text.bubble")
                        .font(.system(size: 11))
                        .foregroundColor(EditorialTheme.inkMuted)
                }
            }
        }
        .padding(16)
        .background(EditorialTheme.surface)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(EditorialTheme.hairline, lineWidth: 0.75)
        )
    }
}

// MARK: - Skeleton Loader using SwiftUI-Shimmer
private struct EditorialSkeletonCard: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                RoundedRectangle(cornerRadius: 4)
                    .fill(EditorialTheme.surfaceSubtle)
                    .frame(width: 68, height: 14)
                RoundedRectangle(cornerRadius: 4)
                    .fill(EditorialTheme.surfaceSubtle)
                    .frame(width: 84, height: 14)
                Spacer()
            }
            RoundedRectangle(cornerRadius: 5)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(height: 20)
            RoundedRectangle(cornerRadius: 5)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(width: 220, height: 20)
            RoundedRectangle(cornerRadius: 4)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(height: 14)
            RoundedRectangle(cornerRadius: 4)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(width: 180, height: 14)
        }
        .padding(18)
        .background(EditorialTheme.surface)
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(EditorialTheme.hairline, lineWidth: 0.75)
        )
        .shimmering()
    }
}
