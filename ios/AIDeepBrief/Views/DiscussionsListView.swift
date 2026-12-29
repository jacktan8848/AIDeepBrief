import SwiftUI

struct DiscussionsListView: View {
    @EnvironmentObject private var store: AppStore
    @State private var searchText = ""

    private var filtered: [DiscussionSummary] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return store.discussions }
        return store.discussions.filter {
            $0.title.lowercased().contains(q)
                || $0.sectionTitle.lowercased().contains(q)
                || $0.reportTitle.lowercased().contains(q)
        }
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EditorialTheme.paper.ignoresSafeArea()

                if filtered.isEmpty {
                    VStack(spacing: 14) {
                        Image(systemName: "text.bubble")
                            .font(.system(size: 34, weight: .light))
                            .foregroundColor(EditorialTheme.inkMuted)
                        Text("还没有战略对话记录")
                            .font(EditorialTheme.serif(18, weight: .semibold))
                            .foregroundColor(EditorialTheme.ink)
                        Text("阅读内参时点底部「战略深聊」或文中任意讨论按钮，即可随时与你的 AI 战略顾问多轮深聊。")
                            .font(.system(size: 13.5))
                            .foregroundColor(EditorialTheme.inkSecondary)
                            .multilineTextAlignment(.center)
                            .lineSpacing(4)
                            .padding(.horizontal, 36)
                    }
                } else {
                    List {
                        ForEach(filtered) { disc in
                            NavigationLink {
                                DiscussionChatView(existingDiscussionId: disc.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 8) {
                                    HStack(spacing: 6) {
                                        if !disc.reportDate.isEmpty {
                                            Text(disc.reportDate)
                                                .font(EditorialTheme.mono(11, weight: .semibold))
                                                .foregroundColor(EditorialTheme.accent)
                                            Text("·")
                                                .foregroundColor(EditorialTheme.inkMuted)
                                        }
                                        Text("\(disc.messageCount) 条对话")
                                            .font(.system(size: 11.5))
                                            .foregroundColor(EditorialTheme.inkMuted)
                                        Spacer()
                                    }

                                    Text(disc.title)
                                        .font(EditorialTheme.serif(16.5, weight: .semibold))
                                        .foregroundColor(EditorialTheme.ink)
                                        .lineLimit(2)

                                    HStack(spacing: 5) {
                                        Image(systemName: "doc.text")
                                            .font(.system(size: 10.5))
                                        Text(disc.reportTitle)
                                            .lineLimit(1)
                                    }
                                    .font(.system(size: 12))
                                    .foregroundColor(EditorialTheme.inkSecondary)
                                }
                                .padding(.vertical, 6)
                            }
                            .listRowBackground(EditorialTheme.surface)
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                let target = filtered[idx]
                                Task { await store.deleteDiscussion(target) }
                            }
                        }
                    }
                    .scrollContentBackground(.hidden)
                    .refreshable {
                        await store.refreshDiscussions()
                    }
                }
            }
            .navigationBarTitleDisplayMode(.inline)
            .searchable(text: $searchText, prompt: "搜索历史战略对话")
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("战略对话")
                        .font(EditorialTheme.serif(17, weight: .bold))
                        .foregroundColor(EditorialTheme.ink)
                }
            }
        }
    }
}
