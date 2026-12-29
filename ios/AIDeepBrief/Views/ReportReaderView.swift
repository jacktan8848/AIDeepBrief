import SwiftUI

struct ReportReaderView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.colorScheme) private var colorScheme

    let report: ReportItem

    @StateObject private var webController = ReportWebController()
    @State private var localHTMLURL: URL?
    @State private var isLoadingHTML = true
    @State private var loadError: String?

    @State private var activeDiscussContext: DiscussContext?
    @State private var showNoteEditor = false
    @State private var pendingQuote = ""
    @State private var showNotesDrawer = false

    private var liveReport: ReportItem {
        store.reports.first(where: { $0.file == report.file }) ?? report
    }

    private var reportNotes: [NoteItem] {
        store.notesForReport(report.file)
    }

    var body: some View {
        ZStack(alignment: .bottom) {
            EditorialTheme.paper.ignoresSafeArea()

            if let htmlURL = localHTMLURL {
                ReportWebView(
                    fileURL: htmlURL,
                    readAccessURL: store.cache.cacheRoot,
                    isDark: colorScheme == .dark,
                    highlightQuotes: reportNotes.map { $0.quote }.filter { !$0.isEmpty },
                    controller: webController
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

                floatingReaderDock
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
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                HStack(spacing: 6) {
                    Text(liveReport.issueLabel)
                        .font(EditorialTheme.mono(12, weight: .bold))
                        .foregroundColor(EditorialTheme.accent)
                    Text("·")
                        .foregroundColor(EditorialTheme.inkMuted)
                    Text(liveReport.date)
                        .font(.system(size: 12, weight: .medium))
                        .foregroundColor(EditorialTheme.inkSecondary)
                }
            }
            ToolbarItem(placement: .navigationBarTrailing) {
                Button {
                    Task { await store.toggleBookmark(liveReport) }
                } label: {
                    Image(systemName: liveReport.isBookmarked ? "bookmark.fill" : "bookmark")
                        .font(.system(size: 15, weight: .medium))
                        .foregroundColor(liveReport.isBookmarked ? EditorialTheme.accent : EditorialTheme.ink)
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
                .fill(EditorialTheme.hairline)
                .frame(width: 1, height: 18)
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
                HStack(spacing: 6) {
                    Image(systemName: "text.bubble.fill")
                        .font(.system(size: 13))
                    Text("战略深聊")
                        .font(.system(size: 13, weight: .semibold))
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 9)
                .background(EditorialTheme.ink)
                .foregroundColor(EditorialTheme.paper)
                .clipShape(Capsule())
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            Capsule()
                .fill(EditorialTheme.surface.opacity(0.96))
                .shadow(color: Color.black.opacity(0.12), radius: 18, x: 0, y: 8)
        )
        .overlay(
            Capsule()
                .stroke(EditorialTheme.hairline, lineWidth: 0.75)
        )
        .padding(.bottom, 14)
    }

    private func dockButton(icon: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: icon)
                    .font(.system(size: 13, weight: .medium))
                Text(label)
                    .font(.system(size: 13, weight: .medium))
            }
            .foregroundColor(EditorialTheme.ink)
            .padding(.horizontal, 12)
            .padding(.vertical, 9)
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
                            .listRowBackground(EditorialTheme.surface)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                let target = notes[idx]
                                Task { await store.deleteNote(target) }
                            }
                        }
                    }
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
