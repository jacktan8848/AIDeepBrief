import SwiftUI

struct NotesAndBookmarksView: View {
    @EnvironmentObject private var store: AppStore
    @State private var segment = 0

    private var bookmarkedReports: [ReportItem] {
        store.reports.filter { $0.isBookmarked }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EditorialTheme.paper.ignoresSafeArea()

                VStack(spacing: 0) {
                    editorialSegmentControl
                        .padding(.horizontal, 18)
                        .padding(.vertical, 12)

                    EditorialDivider()

                    if segment == 0 {
                        bookmarksList
                    } else {
                        notesList
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("收藏与摘录")
                        .font(EditorialTheme.serif(17, weight: .bold))
                        .foregroundColor(EditorialTheme.ink)
                }
            }
            .navigationDestination(for: ReportItem.self) { report in
                ReportReaderView(report: report)
            }
        }
    }

    private var editorialSegmentControl: some View {
        HStack(spacing: 0) {
            segmentButton(title: "收藏内参", count: bookmarkedReports.count, tag: 0)
            segmentButton(title: "高亮摘录", count: store.notes.count, tag: 1)
        }
        .padding(3)
        .background(EditorialTheme.surfaceSubtle)
        .cornerRadius(10)
    }

    private func segmentButton(title: String, count: Int, tag: Int) -> some View {
        let isSelected = segment == tag
        return Button {
            Haptics.selection()
            withAnimation(.easeInOut(duration: 0.18)) {
                segment = tag
            }
        } label: {
            HStack(spacing: 5) {
                Text(title)
                    .font(.system(size: 13.5, weight: isSelected ? .semibold : .medium))
                Text("\(count)")
                    .font(EditorialTheme.mono(11, weight: .bold))
                    .foregroundColor(isSelected ? EditorialTheme.accent : EditorialTheme.inkMuted)
            }
            .frame(maxWidth: .infinity)
            .padding(.vertical, 8)
            .background(isSelected ? EditorialTheme.surface : Color.clear)
            .foregroundColor(isSelected ? EditorialTheme.ink : EditorialTheme.inkSecondary)
            .cornerRadius(8)
            .shadow(color: isSelected ? Color.black.opacity(0.06) : .clear, radius: 4, x: 0, y: 1)
        }
        .buttonStyle(.plain)
    }

    private var bookmarksList: some View {
        Group {
            if bookmarkedReports.isEmpty {
                VStack(spacing: 12) {
                    Spacer()
                    Image(systemName: "bookmark")
                        .font(.system(size: 34, weight: .light))
                        .foregroundColor(EditorialTheme.inkMuted)
                    Text("暂无收藏的内参")
                        .font(EditorialTheme.serif(17, weight: .semibold))
                        .foregroundColor(EditorialTheme.ink)
                    Text("长按首页卡片或在阅读页右上角即可收藏值得反复重读的内参。")
                        .font(.system(size: 13))
                        .foregroundColor(EditorialTheme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Spacer()
                }
            } else {
                List {
                    ForEach(bookmarkedReports) { report in
                        NavigationLink(value: report) {
                            VStack(alignment: .leading, spacing: 7) {
                                HStack(spacing: 6) {
                                    Text(report.issueLabel)
                                        .font(EditorialTheme.mono(11, weight: .bold))
                                        .foregroundColor(EditorialTheme.accent)
                                    Text("·")
                                        .foregroundColor(EditorialTheme.inkMuted)
                                    Text(report.date)
                                        .font(.system(size: 12))
                                        .foregroundColor(EditorialTheme.inkMuted)
                                }
                                Text(report.title)
                                    .font(EditorialTheme.serif(16.5, weight: .semibold))
                                    .foregroundColor(EditorialTheme.ink)
                                    .lineLimit(2)
                                Text(report.summary)
                                    .font(.system(size: 13))
                                    .foregroundColor(EditorialTheme.inkSecondary)
                                    .lineLimit(2)
                            }
                            .padding(.vertical, 8)
                        }
                        .listRowBackground(EditorialTheme.paper)
                        .listRowSeparatorTint(EditorialTheme.hairline)
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable {
                    await store.refreshAll(silent: false)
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
                        .font(.system(size: 34, weight: .light))
                        .foregroundColor(EditorialTheme.inkMuted)
                    Text("暂无高亮摘录")
                        .font(EditorialTheme.serif(17, weight: .semibold))
                        .foregroundColor(EditorialTheme.ink)
                    Text("阅读内参时选中精彩句子，点击底部「摘录」即可保存灵感并在原文高亮。")
                        .font(.system(size: 13))
                        .foregroundColor(EditorialTheme.inkSecondary)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 36)
                    Spacer()
                }
            } else {
                List {
                    ForEach(store.notes) { item in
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
                            HStack(spacing: 5) {
                                Image(systemName: "doc.text")
                                Text(store.reportTitle(for: item.reportFile))
                                    .lineLimit(1)
                            }
                            .font(.system(size: 11.5))
                            .foregroundColor(EditorialTheme.inkMuted)
                        }
                        .padding(.vertical, 8)
                        .listRowBackground(EditorialTheme.paper)
                        .listRowSeparatorTint(EditorialTheme.hairline)
                    }
                    .onDelete { offsets in
                        for idx in offsets {
                            let target = store.notes[idx]
                            Task { await store.deleteNote(target) }
                        }
                    }
                }
                .listStyle(.plain)
                .scrollContentBackground(.hidden)
                .refreshable {
                    await store.refreshAll(silent: false)
                }
            }
        }
    }
}
