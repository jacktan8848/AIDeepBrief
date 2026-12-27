import SwiftUI

struct NotesAndBookmarksView: View {
    @EnvironmentObject private var store: AppStore
    @State private var segment = 0

    private var bookmarkedReports: [ReportItem] {
        store.reports.filter { $0.isBookmarked }
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                Picker("视图", selection: $segment) {
                    Text("收藏内参 (\(bookmarkedReports.count))").tag(0)
                    Text("灵感速记 (\(store.notes.count))").tag(1)
                }
                .pickerStyle(.segmented)
                .padding(.horizontal)
                .padding(.vertical, 10)

                if segment == 0 {
                    bookmarksList
                } else {
                    notesList
                }
            }
            .navigationTitle("收藏与灵感")
            .navigationDestination(for: ReportItem.self) { report in
                ReportReaderView(report: report)
            }
        }
    }

    private var bookmarksList: some View {
        Group {
            if bookmarkedReports.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "bookmark")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary)
                    Text("暂无收藏的内参")
                        .foregroundColor(.secondary)
                    Spacer()
                }
            } else {
                List {
                    ForEach(bookmarkedReports) { report in
                        NavigationLink(value: report) {
                            VStack(alignment: .leading, spacing: 6) {
                                HStack {
                                    Text(report.issueLabel)
                                        .font(.caption.monospaced().bold())
                                        .foregroundColor(.accentColor)
                                    Text(report.date)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                }
                                Text(report.title)
                                    .font(.headline)
                                    .lineLimit(2)
                                Text(report.summary)
                                    .font(.caption)
                                    .foregroundColor(.secondary)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 4)
                        }
                    }
                }
                .refreshable {
                    await store.refreshAll()
                }
            }
        }
    }

    private var notesList: some View {
        Group {
            if store.notes.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "highlighter")
                        .font(.system(size: 44))
                        .foregroundColor(.secondary)
                    Text("暂无灵感速记")
                        .foregroundColor(.secondary)
                    Text("阅读日报时选中精彩段落，点右上角高亮图标即可记录想法。")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Spacer()
                }
            } else {
                List {
                    ForEach(store.notes) { item in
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
                            HStack {
                                Image(systemName: "doc.text")
                                Text(store.reportTitle(for: item.reportFile))
                                    .lineLimit(1)
                            }
                            .font(.caption2)
                            .foregroundColor(.secondary)
                        }
                        .padding(.vertical, 4)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            let target = store.notes[idx]
                            Task { await store.deleteNote(target) }
                        }
                    }
                }
                .refreshable {
                    await store.refreshAll()
                }
            }
        }
    }
}
