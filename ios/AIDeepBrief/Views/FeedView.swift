import SwiftUI
import Shimmer

struct FeedView: View {
    @EnvironmentObject private var store: AppStore
    @State private var selectedFilter: FeedFilter = .all
    @State private var searchText = ""
    @State private var showSearch = false

    enum FeedFilter: String, CaseIterable, Identifiable {
        case all = "全部"
        case unread = "未读"
        case bookmarked = "已收藏"
        var id: String { rawValue }
    }

    private var filteredReports: [ReportItem] {
        store.reports.filter { item in
            let matchesFilter: Bool
            switch selectedFilter {
            case .all:
                matchesFilter = true
            case .unread:
                matchesFilter = !item.isRead
            case .bookmarked:
                matchesFilter = item.isBookmarked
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
        selectedFilter == .all
            && searchText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !filteredReports.isEmpty
    }

    private var unreadCount: Int {
        store.reports.filter { !$0.isRead }.count
    }

    private var formattedTodayDate: String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "MMM d · EEEE"
        return formatter.string(from: Date()).uppercased()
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
            .toolbar(.hidden, for: .navigationBar)
            .navigationDestination(for: ReportItem.self) { report in
                ReportReaderView(report: report)
            }
        }
    }

    // MARK: - Editorial Newspaper Masthead
    private var mastheadHeader: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(alignment: .center) {
                Text(formattedTodayDate)
                    .font(EditorialTheme.mono(10.5, weight: .bold))
                    .tracking(1.6)
                    .foregroundColor(EditorialTheme.accent)

                Spacer()

                Button {
                    Haptics.light()
                    Task { await store.refreshAll(silent: false) }
                } label: {
                    HStack(spacing: 5) {
                        if store.isLoading {
                            ProgressView()
                                .scaleEffect(0.65)
                        } else {
                            Circle()
                                .fill(statusDotColor)
                                .frame(width: 6, height: 6)
                        }
                        Text(syncStatusText)
                            .font(.system(size: 11.5, weight: .medium))
                            .foregroundColor(EditorialTheme.inkMuted)
                    }
                }
                .buttonStyle(.plain)
                .disabled(!store.isConfigured || store.isLoading)
            }

            HStack(alignment: .bottom) {
                Text("AI 深度思考")
                    .font(EditorialTheme.serif(29, weight: .bold))
                    .foregroundColor(EditorialTheme.ink)

                Spacer()

                Button {
                    Haptics.light()
                    withAnimation(.easeInOut(duration: 0.2)) {
                        showSearch.toggle()
                        if !showSearch { searchText = "" }
                    }
                } label: {
                    Image(systemName: showSearch ? "xmark" : "magnifyingglass")
                        .font(.system(size: 14, weight: .medium))
                        .foregroundColor(EditorialTheme.inkSecondary)
                        .frame(width: 32, height: 32)
                        .background(EditorialTheme.surfaceSubtle)
                        .clipShape(Circle())
                }
                .buttonStyle(.plain)
            }
            .padding(.top, 4)

            if showSearch {
                HStack(spacing: 8) {
                    Image(systemName: "magnifyingglass")
                        .font(.system(size: 13))
                        .foregroundColor(EditorialTheme.inkMuted)
                    TextField("搜索标题、洞察或主题…", text: $searchText)
                        .font(.system(size: 14))
                        .foregroundColor(EditorialTheme.ink)
                    if !searchText.isEmpty {
                        Button {
                            searchText = ""
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .font(.system(size: 13))
                                .foregroundColor(EditorialTheme.inkMuted)
                        }
                    }
                }
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(EditorialTheme.surfaceSubtle)
                .cornerRadius(10)
                .padding(.top, 12)
                .transition(.opacity.combined(with: .move(edge: .top)))
            }

            // Minimal Underline Filter Tabs (No pill clutter)
            HStack(spacing: 24) {
                ForEach(FeedFilter.allCases) { filter in
                    let isSelected = selectedFilter == filter
                    Button {
                        Haptics.selection()
                        withAnimation(.easeInOut(duration: 0.18)) {
                            selectedFilter = filter
                        }
                    } label: {
                        VStack(spacing: 8) {
                            HStack(spacing: 4) {
                                Text(filter.rawValue)
                                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                                    .foregroundColor(isSelected ? EditorialTheme.ink : EditorialTheme.inkMuted)
                                if filter == .unread && unreadCount > 0 {
                                    Text("\(unreadCount)")
                                        .font(EditorialTheme.mono(10.5, weight: .bold))
                                        .foregroundColor(EditorialTheme.accent)
                                }
                            }
                            Rectangle()
                                .fill(isSelected ? EditorialTheme.ink : Color.clear)
                                .frame(height: 2)
                        }
                    }
                    .buttonStyle(.plain)
                }
                Spacer()
            }
            .padding(.top, 16)

            EditorialDivider()
        }
        .padding(.horizontal, 20)
        .padding(.top, 10)
    }

    private var syncStatusText: String {
        switch store.connectionState {
        case .connected: return "已同步"
        case .syncing: return "同步中"
        case .offline: return "离线缓存"
        case .unconfigured: return "未连接"
        }
    }

    private var statusDotColor: Color {
        switch store.connectionState {
        case .connected: return EditorialTheme.success
        case .syncing: return EditorialTheme.accent
        case .offline: return .orange
        case .unconfigured: return EditorialTheme.inkMuted
        }
    }

    // MARK: - Main Borderless Feed
    private var mainFeed: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 0) {
                mastheadHeader

                if store.isOfflineMode {
                    HStack(spacing: 8) {
                        Image(systemName: "wifi.slash")
                            .font(.system(size: 11.5, weight: .semibold))
                        Text("离线模式 · 正在展示本地缓存内参")
                            .font(.system(size: 12, weight: .medium))
                        Spacer()
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(EditorialTheme.accentSoft)
                    .foregroundColor(EditorialTheme.accent)
                    .cornerRadius(8)
                    .padding(.horizontal, 20)
                    .padding(.top, 14)
                }

                if store.isLoading && store.reports.isEmpty {
                    VStack(spacing: 0) {
                        ForEach(0..<4, id: \.self) { _ in
                            BorderlessSkeletonRow()
                            EditorialDivider().padding(.horizontal, 20)
                        }
                    }
                    .padding(.top, 12)
                } else if filteredReports.isEmpty {
                    VStack(spacing: 10) {
                        Image(systemName: "doc.text.magnifyingglass")
                            .font(.system(size: 30, weight: .light))
                            .foregroundColor(EditorialTheme.inkMuted)
                        Text("暂无匹配的深度内参")
                            .font(.system(size: 14.5, weight: .medium))
                            .foregroundColor(EditorialTheme.inkSecondary)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.top, 72)
                } else {
                    if showFeaturedHero, let hero = filteredReports.first {
                        NavigationLink(value: hero) {
                            GlurHeroCoverCard(
                                report: hero,
                                onToggleBookmark: {
                                    Task { await store.toggleBookmark(hero) }
                                }
                            )
                        }
                        .buttonStyle(.plain)
                        .padding(.horizontal, 20)
                        .padding(.top, 18)
                        .padding(.bottom, 22)

                        if filteredReports.count > 1 {
                            HStack {
                                Text("ARCHIVE · 往期精选")
                                    .font(EditorialTheme.mono(10.5, weight: .bold))
                                    .tracking(1.6)
                                    .foregroundColor(EditorialTheme.inkMuted)
                                Spacer()
                            }
                            .padding(.horizontal, 20)
                            .padding(.bottom, 4)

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
            .padding(.bottom, 32)
        }
        .refreshable {
            await store.refreshAll(silent: false)
        }
    }

    private func archiveRow(_ item: ReportItem) -> some View {
        VStack(spacing: 0) {
            NavigationLink(value: item) {
                BorderlessReportRow(
                    report: item,
                    onToggleBookmark: {
                        Task { await store.toggleBookmark(item) }
                    }
                )
            }
            .buttonStyle(.plain)
            .contextMenu {
                Button {
                    Task { await store.toggleBookmark(item) }
                } label: {
                    Label(item.isBookmarked ? "取消收藏" : "收藏本期", systemImage: item.isBookmarked ? "bookmark.slash" : "bookmark")
                }
                if !item.isRead {
                    Button {
                        Task { await store.markAsRead(item) }
                    } label: {
                        Label("标为已读", systemImage: "checkmark.circle")
                    }
                }
            }

            EditorialDivider()
                .padding(.horizontal, 20)
        }
    }

    private var unconfiguredView: some View {
        VStack(spacing: 18) {
            Image(systemName: "book.closed")
                .font(.system(size: 34, weight: .light))
                .foregroundColor(EditorialTheme.accent)

            VStack(spacing: 8) {
                Text("接入你的私人内参云端")
                    .font(EditorialTheme.serif(22, weight: .bold))
                    .foregroundColor(EditorialTheme.ink)
                Text("前往偏好设置填入云端凭证，即可自动同步每日深度内参。")
                    .font(.system(size: 14))
                    .foregroundColor(EditorialTheme.inkSecondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 36)
            }

            Button {
                store.selectedTab = 3
            } label: {
                Text("前往偏好设置")
                    .font(.system(size: 14.5, weight: .semibold))
                    .padding(.horizontal, 24)
                    .padding(.vertical, 12)
                    .background(EditorialTheme.ink)
                    .foregroundColor(EditorialTheme.paper)
                    .clipShape(Capsule())
            }
        }
        .padding()
    }
}

// MARK: - Glur Progressive-Blur Hero Cover Card
private struct GlurHeroCoverCard: View {
    let report: ReportItem
    let onToggleBookmark: () -> Void

    var body: some View {
        ZStack(alignment: .bottomLeading) {
            // 1. Generative Architectural Editorial Cover Artwork + Progressive Blur
            ZStack {
                ArchitecturalCoverArtwork(issue: report.issue)
                ArchitecturalCoverArtwork(issue: report.issue)
                    .blur(radius: 16, opaque: true)
                    .mask(
                        LinearGradient(
                            stops: [
                                .init(color: .clear, location: 0.34),
                                .init(color: .black.opacity(0.65), location: 0.62),
                                .init(color: .black, location: 0.84)
                            ],
                            startPoint: .top,
                            endPoint: .bottom
                        )
                    )
            }

            // 2. Soft Editorial Dark Gradient Scrim for Crisp Typography
            LinearGradient(
                stops: [
                    .init(color: Color.black.opacity(0.06), location: 0.0),
                    .init(color: Color.black.opacity(0.18), location: 0.42),
                    .init(color: Color.black.opacity(0.74), location: 0.75),
                    .init(color: Color.black.opacity(0.92), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )

            // 3. Foreground Editorial Overlay
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("\(report.issueLabel) · 头版内参")
                        .font(EditorialTheme.mono(10.5, weight: .bold))
                        .tracking(1.3)
                        .foregroundColor(Color(red: 0.96, green: 0.80, blue: 0.56))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(.ultraThinMaterial.opacity(0.55))
                        .background(Color.black.opacity(0.25))
                        .cornerRadius(6)

                    Spacer()

                    Button(action: onToggleBookmark) {
                        Image(systemName: report.isBookmarked ? "bookmark.fill" : "bookmark")
                            .font(.system(size: 13.5, weight: .semibold))
                            .foregroundColor(report.isBookmarked ? Color(red: 0.93, green: 0.70, blue: 0.36) : .white.opacity(0.88))
                            .symbolEffect(.bounce, value: report.isBookmarked)
                            .frame(width: 32, height: 32)
                            .background(Color.black.opacity(0.28))
                            .clipShape(Circle())
                    }
                    .buttonStyle(.plain)
                }

                Spacer()

                Text(report.title)
                    .font(EditorialTheme.serif(21, weight: .bold))
                    .foregroundColor(.white)
                    .lineSpacing(4)
                    .multilineTextAlignment(.leading)
                    .lineLimit(3)

                HStack(spacing: 8) {
                    Text(report.dimension.isEmpty ? report.date : "\(report.dimension) · \(report.date)")
                        .font(.system(size: 12))
                        .foregroundColor(.white.opacity(0.72))
                        .lineLimit(1)

                    Spacer()

                    Text("阅读全文 →")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundColor(Color(red: 0.95, green: 0.75, blue: 0.44))
                }
                .padding(.top, 12)
            }
            .padding(18)
        }
        .frame(height: 272)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .shadow(color: Color.black.opacity(0.16), radius: 18, x: 0, y: 10)
    }
}

private struct ArchitecturalCoverArtwork: View {
    let issue: Int

    private var palette: (Color, Color, Color) {
        let palettes: [(Color, Color, Color)] = [
            (Color(red: 0.10, green: 0.13, blue: 0.18), Color(red: 0.11, green: 0.10, blue: 0.09), Color(red: 0.24, green: 0.15, blue: 0.08)),
            (Color(red: 0.13, green: 0.11, blue: 0.10), Color(red: 0.09, green: 0.14, blue: 0.16), Color(red: 0.22, green: 0.14, blue: 0.07)),
            (Color(red: 0.11, green: 0.12, blue: 0.15), Color(red: 0.16, green: 0.12, blue: 0.10), Color(red: 0.20, green: 0.14, blue: 0.09))
        ]
        return palettes[abs(issue) % palettes.count]
    }

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [palette.0, palette.1, palette.2],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )

            RadialGradient(
                colors: [Color(red: 0.886, green: 0.616, blue: 0.282).opacity(0.45), .clear],
                center: UnitPoint(x: 0.76, y: 0.22),
                startRadius: 8,
                endRadius: 190
            )

            Canvas { context, size in
                let center = CGPoint(x: size.width * 0.74, y: size.height * 0.28)
                // Architectural concentric rings & axis hairlines
                for radius in [48.0, 82.0, 118.0] {
                    let rect = CGRect(x: center.x - radius, y: center.y - radius, width: radius * 2, height: radius * 2)
                    context.stroke(Path(ellipseIn: rect), with: .color(.white.opacity(0.11)), lineWidth: 0.7)
                }
                var hLine = Path()
                hLine.move(to: CGPoint(x: 0, y: center.y))
                hLine.addLine(to: CGPoint(x: size.width, y: center.y))
                context.stroke(hLine, with: .color(.white.opacity(0.08)), lineWidth: 0.6)

                var vLine = Path()
                vLine.move(to: CGPoint(x: center.x, y: 0))
                vLine.addLine(to: CGPoint(x: center.x, y: size.height))
                context.stroke(vLine, with: .color(.white.opacity(0.08)), lineWidth: 0.6)

                // Interlocking minimalist geometric prisms matching App Icon
                let goldPrism = hexagonPath(center: CGPoint(x: center.x - 16, y: center.y), radius: 42)
                context.stroke(goldPrism, with: .color(Color(red: 0.886, green: 0.616, blue: 0.282).opacity(0.75)), lineWidth: 1.6)

                let ivoryPrism = hexagonPath(center: CGPoint(x: center.x + 16, y: center.y + 8), radius: 36)
                context.stroke(ivoryPrism, with: .color(Color(red: 0.96, green: 0.95, blue: 0.92).opacity(0.55)), lineWidth: 1.2)
            }
        }
    }

    private func hexagonPath(center: CGPoint, radius: CGFloat) -> Path {
        var path = Path()
        for i in 0..<6 {
            let angle = CGFloat(i) * (.pi / 3) - (.pi / 2)
            let pt = CGPoint(x: center.x + radius * cos(angle), y: center.y + radius * sin(angle))
            if i == 0 { path.move(to: pt) } else { path.addLine(to: pt) }
        }
        path.closeSubpath()
        return path
    }
}

// MARK: - Borderless Editorial Archive Row (No card box, max 3 visual anchors)
private struct BorderlessReportRow: View {
    let report: ReportItem
    let onToggleBookmark: () -> Void

    private var shortDate: String {
        let parts = report.date.split(separator: "-")
        if parts.count == 3 {
            return "\(parts[1])月\(parts[2])日"
        }
        return report.date
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            // Anchor 1: Minimal Eyebrow Metadata
            HStack(spacing: 6) {
                if !report.isRead {
                    Circle()
                        .fill(EditorialTheme.accent)
                        .frame(width: 6, height: 6)
                }

                Text(report.issueLabel)
                    .font(EditorialTheme.mono(11, weight: .bold))
                    .foregroundColor(report.isRead ? EditorialTheme.inkMuted : EditorialTheme.accent)

                Text("·")
                    .foregroundColor(EditorialTheme.inkMuted)

                Text(shortDate)
                    .font(.system(size: 12))
                    .foregroundColor(EditorialTheme.inkMuted)

                if !report.dimension.isEmpty {
                    Text("· \(report.dimension)")
                        .font(.system(size: 12))
                        .foregroundColor(EditorialTheme.inkMuted)
                        .lineLimit(1)
                }

                Spacer()

                Button(action: onToggleBookmark) {
                    Image(systemName: report.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 12.5))
                        .foregroundColor(report.isBookmarked ? EditorialTheme.accent : EditorialTheme.inkMuted.opacity(0.55))
                        .symbolEffect(.bounce, value: report.isBookmarked)
                        .padding(.leading, 8)
                }
                .buttonStyle(.plain)
            }

            // Anchor 2: Strong Serif Editorial Headline
            Text(report.title)
                .font(EditorialTheme.serif(18, weight: .bold))
                .foregroundColor(report.isRead ? EditorialTheme.ink.opacity(0.76) : EditorialTheme.ink)
                .lineSpacing(3.5)
                .multilineTextAlignment(.leading)
                .lineLimit(3)

            // Anchor 3: Clean 2-Line Lead
            Text(report.summary)
                .font(.system(size: 13.5))
                .foregroundColor(EditorialTheme.inkSecondary)
                .lineSpacing(4)
                .multilineTextAlignment(.leading)
                .lineLimit(2)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .contentShape(Rectangle())
    }
}

// MARK: - Borderless Shimmer Skeleton Row
private struct BorderlessSkeletonRow: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            RoundedRectangle(cornerRadius: 3)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(width: 140, height: 12)
            RoundedRectangle(cornerRadius: 4)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(height: 19)
            RoundedRectangle(cornerRadius: 4)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(width: 230, height: 19)
            RoundedRectangle(cornerRadius: 3)
                .fill(EditorialTheme.surfaceSubtle)
                .frame(height: 13)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 18)
        .shimmering()
    }
}
