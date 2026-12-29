import SwiftUI

struct ReportReaderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    let report: ReportItem

    @AppStorage("reader_paper_theme") private var savedPaperRaw: String = ""
    @AppStorage("reader_font_size") private var readerFontSize: Double = 16.0

    @StateObject private var webController = ReportWebController()
    @State private var localHTMLURL: URL?
    @State private var isLoadingHTML = true
    @State private var loadError: String?
    @State private var scrollProgress: Double = 0.0
    @State private var showTypographyPanel = false

    @State private var activeDiscussContext: DiscussContext?
    @State private var showNoteEditor = false
    @State private var pendingQuote = ""
    @State private var showNotesDrawer = false

    private var activePaperTheme: ReaderPaperTheme {
        if let explicit = ReaderPaperTheme(rawValue: savedPaperRaw) {
            return explicit
        }
        return colorScheme == .dark ? .dark : .warm
    }

    private var liveReport: ReportItem {
        store.reports.first(where: { $0.file == report.file }) ?? report
    }

    private var reportNotes: [NoteItem] {
        store.notesForReport(report.file)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            activePaperTheme.swatchBackground.ignoresSafeArea()

            VStack(spacing: 0) {
                // Ultra-thin 2pt Live Reading Progress Bar
                GeometryReader { geo in
                    ZStack(alignment: .leading) {
                        Rectangle()
                            .fill(EditorialTheme.hairline.opacity(0.6))
                        Rectangle()
                            .fill(EditorialTheme.accent)
                            .frame(width: max(0, geo.size.width * scrollProgress))
                            .animation(.easeOut(duration: 0.12), value: scrollProgress)
                    }
                }
                .frame(height: 2)

                ZStack {
                    if let htmlURL = localHTMLURL {
                        ReportWebView(
                            fileURL: htmlURL,
                            readAccessURL: store.cache.cacheRoot,
                            paperTheme: activePaperTheme,
                            fontSize: readerFontSize,
                            highlightQuotes: reportNotes.map { $0.quote }.filter { !$0.isEmpty },
                            controller: webController,
                            onScrollProgress: { ratio in
                                scrollProgress = ratio
                            }
                        ) { ctx in
                            let normalized = DiscussContext(
                                reportDate: ctx.reportDate.isEmpty ? liveReport.date : ctx.reportDate,
                                reportTitle: ctx.reportTitle.isEmpty ? liveReport.title : ctx.reportTitle,
                                reportFile: ctx.reportFile.isEmpty ? liveReport.file : ctx.reportFile,
                                sectionTitle: ctx.sectionTitle,
                                sectionSummary: ctx.sectionSummary.isEmpty ? liveReport.summary : ctx.sectionSummary,
                                userQuestion: ctx.userQuestion
                            )
                            activeDiscussContext = normalized
                        }
                        .ignoresSafeArea(edges: .bottom)
                    } else if isLoadingHTML {
                        VStack(spacing: 12) {
                            ProgressView()
                                .tint(EditorialTheme.accent)
                            Text("正在排版内参正文…")
                                .font(.system(size: 14))
                                .foregroundColor(EditorialTheme.inkSecondary)
                        }
                    } else if let error = loadError {
                        VStack(spacing: 14) {
                            Image(systemName: "exclamationmark.triangle")
                                .font(.system(size: 32, weight: .light))
                                .foregroundColor(EditorialTheme.accent)
                            Text("无法加载日报正文")
                                .font(EditorialTheme.serif(18, weight: .bold))
                                .foregroundColor(EditorialTheme.ink)
                            Text(error)
                                .font(.caption)
                                .foregroundColor(EditorialTheme.inkSecondary)
                                .multilineTextAlignment(.center)
                                .padding(.horizontal, 28)
                            Button("重试加载") {
                                Task { await loadReport() }
                            }
                            .font(.system(size: 14, weight: .semibold))
                            .padding(.horizontal, 20)
                            .padding(.vertical, 10)
                            .background(EditorialTheme.ink)
                            .foregroundColor(EditorialTheme.paper)
                            .clipShape(Capsule())
                        }
                        .padding()
                    }
                }
            }

            if showTypographyPanel {
                Color.black.opacity(0.01)
                    .ignoresSafeArea()
                    .onTapGesture {
                        withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                            showTypographyPanel = false
                        }
                    }

                typographyPanel
                    .padding(.horizontal, 16)
                    .padding(.bottom, 74)
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }

            if localHTMLURL != nil {
                floatingReaderDock
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Text(liveReport.issueLabel)
                        .font(EditorialTheme.mono(12, weight: .bold))
                        .foregroundColor(EditorialTheme.accent)
                    if scrollProgress > 0.01 {
                        Text("· \(Int(scrollProgress * 100))%")
                            .font(EditorialTheme.mono(11.5, weight: .medium))
                            .foregroundColor(EditorialTheme.inkMuted)
                    }
                }
            }
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    Haptics.light()
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        showTypographyPanel.toggle()
                    }
                } label: {
                    Text("Aa")
                        .font(EditorialTheme.serif(15, weight: .bold))
                        .foregroundColor(showTypographyPanel ? EditorialTheme.accent : EditorialTheme.ink)
                }

                Button {
                    Task { await store.toggleBookmark(liveReport) }
                } label: {
                    Image(systemName: liveReport.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 14.5, weight: .medium))
                        .foregroundColor(liveReport.isBookmarked ? EditorialTheme.accent : EditorialTheme.ink)
                        .symbolEffect(.bounce, value: liveReport.isBookmarked)
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task {
            await loadReport()
            await store.markAsRead(liveReport)
        }
        .sheet(item: $activeDiscussContext) { ctx in
            NavigationStack {
                DiscussionChatView(newContext: ctx)
            }
        }
        .sheet(isPresented: $showNoteEditor) {
            NoteEditorSheet(
                reportFile: liveReport.file,
                initialQuote: pendingQuote
            ) {
                webController.applyHighlights(store.notesForReport(liveReport.file).map { $0.quote })
            }
        }
        .sheet(isPresented: $showNotesDrawer) {
            ReportNotesDrawerView(report: liveReport) {
                pendingQuote = ""
                showNotesDrawer = false
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) {
                    showNoteEditor = true
                }
            }
        }
    }

    // MARK: - Aa Typography & 4-Paper Theme Drawer
    private var typographyPanel: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text("阅读排版")
                    .font(.system(size: 13.5, weight: .semibold))
                    .foregroundColor(EditorialTheme.ink)
                Spacer()
                Button("完成") {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.86)) {
                        showTypographyPanel = false
                    }
                }
                .font(.system(size: 12.5, weight: .medium))
                .foregroundColor(EditorialTheme.accent)
            }

            HStack(spacing: 8) {
                ForEach(ReaderPaperTheme.allCases) { theme in
                    let isSelected = activePaperTheme == theme
                    Button {
                        Haptics.selection()
                        savedPaperRaw = theme.rawValue
                    } label: {
                        Text(theme.label)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .medium))
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 10)
                            .background(theme.swatchBackground)
                            .foregroundColor(theme.swatchInk)
                            .cornerRadius(10)
                            .overlay(
                                RoundedRectangle(cornerRadius: 10)
                                    .stroke(isSelected ? EditorialTheme.accent : EditorialTheme.hairline, lineWidth: isSelected ? 1.8 : 0.75)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }

            HStack(spacing: 12) {
                Button {
                    Haptics.selection()
                    readerFontSize = max(13.5, readerFontSize - 1.0)
                } label: {
                    Text("A-")
                        .font(.system(size: 14, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(EditorialTheme.surfaceSubtle)
                        .foregroundColor(EditorialTheme.ink)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)

                Text("\(Int(readerFontSize))pt")
                    .font(EditorialTheme.mono(12.5, weight: .semibold))
                    .foregroundColor(EditorialTheme.inkSecondary)
                    .frame(width: 48)

                Button {
                    Haptics.selection()
                    readerFontSize = min(21.0, readerFontSize + 1.0)
                } label: {
                    Text("A+")
                        .font(.system(size: 15, weight: .semibold))
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(EditorialTheme.surfaceSubtle)
                        .foregroundColor(EditorialTheme.ink)
                        .cornerRadius(10)
                }
                .buttonStyle(.plain)
            }
        }
        .padding(16)
        .background(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(EditorialTheme.surface)
                .shadow(color: Color.black.opacity(0.18), radius: 24, x: 0, y: 10)
        )
        .overlay(
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .stroke(EditorialTheme.hairline, lineWidth: 0.75)
        )
    }

    // MARK: - Dark Floating Frosted Glass Dock
    private var floatingReaderDock: some View {
        HStack(spacing: 4) {
            dockButton(icon: "highlighter", label: "摘录") {
                Haptics.light()
                Task {
                    pendingQuote = await webController.getSelectedText()
                    showNoteEditor = true
                }
            }

            dockButton(
                icon: "note.text",
                label: reportNotes.isEmpty ? "笔记" : "笔记 \(reportNotes.count)"
            ) {
                Haptics.light()
                showNotesDrawer = true
            }

            Rectangle()
                .fill(Color.white.opacity(0.16))
                .frame(width: 1, height: 16)
                .padding(.horizontal, 4)

            Button {
                Haptics.light()
                activeDiscussContext = DiscussContext(
                    reportDate: liveReport.date,
                    reportTitle: liveReport.title,
                    reportFile: liveReport.file,
                    sectionTitle: "全文深度讨论",
                    sectionSummary: liveReport.summary,
                    userQuestion: ""
                )
            } label: {
                HStack(spacing: 5) {
                    Image(systemName: "text.bubble.fill")
                        .font(.system(size: 12))
                    Text("战略深聊")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 8.5)
                .background(Color(red: 0.886, green: 0.616, blue: 0.282))
                .foregroundColor(Color(red: 0.086, green: 0.078, blue: 0.071))
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6.5)
        .background(
            Capsule()
                .fill(Color(red: 0.095, green: 0.088, blue: 0.078).opacity(0.92))
                .shadow(color: Color.black.opacity(0.24), radius: 20, x: 0, y: 10)
        )
        .overlay(
            Capsule()
                .stroke(Color.white.opacity(0.12), lineWidth: 0.75)
        )
        .padding(.bottom, 14)
    }

    private func dockButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 12.5, weight: .medium))
                Text(label)
                    .font(.system(size: 12.5, weight: .medium))
            }
            .foregroundColor(Color(red: 0.96, green: 0.95, blue: 0.92).opacity(0.9))
            .padding(.horizontal, 11)
            .padding(.vertical, 8.5)
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
    }

    private func loadReport() async {
        isLoadingHTML = true
        loadError = nil
        do {
            localHTMLURL = try await store.ensureReportCached(liveReport)
        } catch {
            loadError = error.localizedDescription
        }
        isLoadingHTML = false
    }
}

private struct ReportNotesDrawerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let report: ReportItem
    let onAddNote: () -> Void

    private var notes: [NoteItem] {
        store.notesForReport(report.file)
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EditorialTheme.paper.ignoresSafeArea()

                if notes.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "highlighter")
                            .font(.system(size: 32, weight: .light))
                            .foregroundColor(EditorialTheme.inkMuted)
                        Text("本期还没有灵感速记")
                            .font(EditorialTheme.serif(17, weight: .semibold))
                            .foregroundColor(EditorialTheme.ink)
                        Text("阅读时选中任意句子，点底部「摘录」即可记录想法并自动高亮原文。")
                            .font(.system(size: 13.5))
                            .foregroundColor(EditorialTheme.inkSecondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 36)
                    }
                } else {
                    List {
                        ForEach(notes) { item in
                            VStack(alignment: .leading, spacing: 10) {
                                if !item.quote.isEmpty {
                                    HStack(alignment: .top, spacing: 10) {
                                        Rectangle()
                                            .fill(EditorialTheme.accent)
                                            .frame(width: 3)
                                            .cornerRadius(2)
                                        Text(item.quote)
                                            .font(.system(size: 13.5))
                                            .foregroundColor(EditorialTheme.inkSecondary)
                                            .lineSpacing(4)
                                    }
                                    .padding(10)
                                    .frame(maxWidth: .infinity, alignment: .leading)
                                    .background(EditorialTheme.highlightBg)
                                    .cornerRadius(8)
                                }
                                if !item.note.isEmpty {
                                    Text(item.note)
                                        .font(.system(size: 15))
                                        .foregroundColor(EditorialTheme.ink)
                                        .lineSpacing(4)
                                }
                            }
                            .padding(.vertical, 6)
                            .listRowBackground(EditorialTheme.paper)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                let target = notes[idx]
                                Task { await store.deleteNote(target) }
                            }
                        }
                    }
                    .listStyle(.plain)
                    .scrollContentBackground(.hidden)
                }
            }
            .navigationTitle("本期灵感速记")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") { dismiss() }
                }
                ToolbarItem(placement: .navigationBarTrailing) {
                    Button("记一条") { onAddNote() }
                        .fontWeight(.semibold)
                }
            }
        }
    }
}
