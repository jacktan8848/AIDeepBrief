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
        ZStack {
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
            } else if isLoadingHTML {
                VStack(spacing: 12) {
                    ProgressView()
                    Text("正在加载内参正文…")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                }
            } else if let error = loadError {
                VStack(spacing: 14) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundColor(.orange)
                    Text("无法加载日报正文")
                        .font(.headline)
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal)
                    Button("重试") {
                        Task { await loadReport() }
                    }
                    .buttonStyle(.borderedProminent)
                }
                .padding()
            }
        }
        .navigationTitle(liveReport.issueLabel)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .navigationBarTrailing) {
                Button {
                    Task {
                        pendingQuote = await webController.getSelectedText()
                        showNoteEditor = true
                    }
                } label: {
                    Image(systemName: "highlighter")
                }

                Button {
                    showNotesDrawer = true
                } label: {
                    Image(systemName: reportNotes.isEmpty ? "note.text" : "note.text.badge.plus")
                }

                Button {
                    Task { await store.toggleBookmark(liveReport) }
                } label: {
                    Image(systemName: liveReport.isBookmarked ? "bookmark.fill" : "bookmark")
                        .foregroundColor(liveReport.isBookmarked ? .orange : .accentColor)
                }

                Button {
                    activeDiscussContext = DiscussContext(
                        reportDate: liveReport.date,
                        reportTitle: liveReport.title,
                        reportFile: liveReport.file,
                        sectionTitle: "全文深度讨论",
                        sectionSummary: liveReport.summary,
                        userQuestion: ""
                    )
                } label: {
                    Image(systemName: "bubble.left.and.text.bubble.right.fill")
                }
            }
        }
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
            Group {
                if notes.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "highlighter")
                            .font(.largeTitle)
                            .foregroundColor(.secondary)
                        Text("本期还没有灵感速记")
                            .foregroundColor(.secondary)
                        Text("阅读时选中任意句子，点右上角高亮图标即可记录创业灵感。")
                            .font(.caption)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(notes) { item in
                            VStack(alignment: .leading, spacing: 8) {
                                if !item.quote.isEmpty {
                                    Text("「\(item.quote)」")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .padding(8)
                                        .frame(maxWidth: .infinity, alignment: .leading)
                                        .background(Color.yellow.opacity(0.16))
                                        .cornerRadius(8)
                                }
                                if !item.note.isEmpty {
                                    Text(item.note)
                                        .font(.body)
                                }
                            }
                            .padding(.vertical, 4)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                let target = notes[idx]
                                Task { await store.deleteNote(target) }
                            }
                        }
                    }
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
                }
            }
        }
    }
}
