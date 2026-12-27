import SwiftUI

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

    var body: some View {
        NavigationStack {
            Group {
                if !store.isConfigured && store.reports.isEmpty {
                    unconfiguredView
                } else {
                    mainList
                }
            }
            .navigationTitle("AI 深度思考")
            .searchable(text: $searchText, prompt: "搜索标题、摘要或标签")
            .toolbar {
                ToolbarItem(placement: .navigationBarTrailing) {
                    if store.isLoading {
                        ProgressView()
                    } else {
                        Button {
                            Task { await store.refreshAll() }
                        } label: {
                            Image(systemName: "arrow.clockwise")
                        }
                        .disabled(!store.isConfigured)
                    }
                }
            }
        }
    }

    private var unconfiguredView: some View {
        VStack(spacing: 16) {
            Image(systemName: "sparkles.rectangle.stack")
                .font(.system(size: 52))
                .foregroundColor(.accentColor)
            Text("连接你的私人云服务器")
                .font(.title3.bold())
            Text("填写云服务器域名与访问 Token 后，即可自动同步每日上午 9:00 生成的 AI 战略内参并离线阅读。")
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 32)
            Button("前往设置配置") {
                store.selectedTab = 3
            }
            .buttonStyle(.borderedProminent)
            .padding(.top, 4)
        }
        .padding()
    }

    private var mainList: some View {
        ScrollView {
            LazyVStack(spacing: 14) {
                if store.isOfflineMode {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.slash")
                        Text("当前处于离线模式，正在展示本地缓存内容")
                            .font(.caption)
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 10)
                    .background(Color.orange.opacity(0.14))
                    .foregroundColor(.orange)
                    .cornerRadius(10)
                    .padding(.horizontal)
                }

                // Filter Chips
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(filterChips, id: \.self) { chip in
                            Button {
                                selectedFilter = chip
                            } label: {
                                Text(chip)
                                    .font(.subheadline.weight(selectedFilter == chip ? .semibold : .regular))
                                    .padding(.horizontal, 12)
                                    .padding(.vertical, 6)
                                    .background(selectedFilter == chip ? Color.accentColor : Color(.secondarySystemBackground))
                                    .foregroundColor(selectedFilter == chip ? .white : .primary)
                                    .clipShape(Capsule())
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal)
                    .padding(.vertical, 2)
                }

                if filteredReports.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("暂无匹配的日报内参")
                            .foregroundColor(.secondary)
                    }
                    .padding(.top, 60)
                } else {
                    ForEach(filteredReports) { item in
                        NavigationLink(value: item) {
                            ReportCardView(
                                report: item,
                                isCached: store.cachedReportFiles.contains(item.file)
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal)
                    }
                }
            }
            .padding(.vertical, 10)
        }
        .refreshable {
            await store.refreshAll()
        }
        .navigationDestination(for: ReportItem.self) { report in
            ReportReaderView(report: report)
        }
    }
}

private struct ReportCardView: View {
    let report: ReportItem
    let isCached: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                if !report.isRead {
                    Circle()
                        .fill(Color.accentColor)
                        .frame(width: 8, height: 8)
                }
                Text(report.issueLabel)
                    .font(.caption.monospaced().bold())
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.12))
                    .foregroundColor(.accentColor)
                    .cornerRadius(4)

                Text(report.date)
                    .font(.caption)
                    .foregroundColor(.secondary)

                if !report.dimension.isEmpty {
                    Text("· \(report.dimension)")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }

                Spacer()

                if isCached {
                    Image(systemName: "arrow.down.circle.fill")
                        .font(.caption)
                        .foregroundColor(.green.opacity(0.8))
                }
                if report.isBookmarked {
                    Image(systemName: "bookmark.fill")
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            }

            Text(report.title)
                .font(.headline)
                .foregroundColor(.primary)
                .multilineTextAlignment(.leading)
                .lineLimit(3)

            Text(report.summary)
                .font(.subheadline)
                .foregroundColor(.secondary)
                .multilineTextAlignment(.leading)
                .lineLimit(3)

            HStack(spacing: 6) {
                ForEach(report.tags.prefix(3), id: \.self) { tag in
                    Text(tag)
                        .font(.caption2)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 3)
                        .background(Color(.tertiarySystemFill))
                        .foregroundColor(.secondary)
                        .cornerRadius(6)
                }

                Spacer()

                if report.noteCount > 0 {
                    Label("\(report.noteCount)", systemImage: "highlighter")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
                if report.discussionCount > 0 {
                    Label("\(report.discussionCount)", systemImage: "bubble.left")
                        .font(.caption2)
                        .foregroundColor(.secondary)
                }
            }
        }
        .padding(16)
        .background(Color(.secondarySystemGroupedBackground))
        .cornerRadius(14)
        .overlay(
            RoundedRectangle(cornerRadius: 14)
                .stroke(Color(.separator).opacity(0.35), lineWidth: 0.5)
        )
    }
}
