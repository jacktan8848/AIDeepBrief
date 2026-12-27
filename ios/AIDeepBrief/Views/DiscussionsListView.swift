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
            Group {
                if filtered.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "bubble.left.and.bubble.right")
                            .font(.system(size: 46))
                            .foregroundColor(.secondary)
                        Text("还没有深度讨论记录")
                            .font(.headline)
                        Text("阅读日报时点击任意「💬 开启深度讨论」按钮，即可随时与你的 AI 战略顾问多轮深聊。")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 32)
                    }
                } else {
                    List {
                        ForEach(filtered) { disc in
                            NavigationLink {
                                DiscussionChatView(existingDiscussionId: disc.id)
                            } label: {
                                VStack(alignment: .leading, spacing: 6) {
                                    Text(disc.title)
                                        .font(.headline)
                                        .lineLimit(2)
                                    Text(disc.reportTitle)
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                        .lineLimit(1)
                                    HStack {
                                        if !disc.reportDate.isEmpty {
                                            Text(disc.reportDate)
                                        }
                                        Text("· \(disc.messageCount) 条消息")
                                        Spacer()
                                    }
                                    .font(.caption2)
                                    .foregroundColor(.secondary)
                                }
                                .padding(.vertical, 4)
                            }
                        }
                        .onDelete { offsets in
                            for idx in offsets {
                                let target = filtered[idx]
                                Task { await store.deleteDiscussion(target) }
                            }
                        }
                    }
                }
            }
            .navigationTitle("深度讨论")
            .searchable(text: $searchText, prompt: "搜索历史讨论")
            .refreshable {
                await store.refreshDiscussions()
            }
        }
    }
}
