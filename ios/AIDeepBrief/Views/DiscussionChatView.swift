import SwiftUI

struct DiscussionChatView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private let newContext: DiscussContext?
    private let existingDiscussionId: String?

    @State private var discussion: DiscussionDetail?
    @State private var messages: [ChatMessage] = []
    @State private var inputText = ""
    @State private var isStreaming = false
    @State private var streamingText = ""
    @State private var isLoading = false
    @State private var errorMessage: String?
    @State private var streamTask: Task<Void, Never>?

    init(newContext: DiscussContext) {
        self.newContext = newContext
        self.existingDiscussionId = nil
    }

    init(existingDiscussionId: String) {
        self.newContext = nil
        self.existingDiscussionId = existingDiscussionId
    }

    var body: some View {
        VStack(spacing: 0) {
            if let disc = discussion {
                contextBanner(disc)
            } else if let ctx = newContext {
                VStack(alignment: .leading, spacing: 4) {
                    Text(ctx.sectionTitle)
                        .font(.subheadline.bold())
                        .lineLimit(1)
                    Text(ctx.reportTitle)
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color(.secondarySystemBackground))
            }

            Divider()

            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if isLoading && messages.isEmpty {
                            HStack {
                                Spacer()
                                ProgressView("正在准备战略顾问对话…")
                                Spacer()
                            }
                            .padding(.top, 40)
                        }

                        ForEach(messages) { msg in
                            MessageBubble(message: msg)
                                .id(msg.id)
                        }

                        if isStreaming {
                            MessageBubble(
                                message: ChatMessage(
                                    id: "streaming",
                                    discussionId: discussion?.id,
                                    role: "assistant",
                                    content: streamingText.isEmpty ? "正在深度思考中…" : streamingText,
                                    createdAt: ""
                                ),
                                isLiveStreaming: true
                            )
                            .id("streaming-anchor")
                        }

                        if let errorMessage {
                            Text(errorMessage)
                                .font(.caption)
                                .foregroundColor(.red)
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(Color.red.opacity(0.08))
                                .cornerRadius(10)
                        }
                    }
                    .padding(16)
                }
                .onChange(of: messages.count) { _ in
                    withAnimation {
                        proxy.scrollTo(messages.last?.id, anchor: .bottom)
                    }
                }
                .onChange(of: streamingText) { _ in
                    proxy.scrollTo("streaming-anchor", anchor: .bottom)
                }
            }

            Divider()

            inputBar
        }
        .navigationTitle("AI 深度讨论")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            if newContext != nil {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") {
                        streamTask?.cancel()
                        dismiss()
                    }
                }
            }
        }
        .task {
            await initializeConversation()
        }
        .onDisappear {
            streamTask?.cancel()
        }
    }

    private func contextBanner(_ disc: DiscussionDetail) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(disc.sectionTitle)
                .font(.subheadline.bold())
                .lineLimit(1)
            Text("\(disc.reportDate) · \(disc.reportTitle)")
                .font(.caption)
                .foregroundColor(.secondary)
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(.secondarySystemBackground))
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("继续追问或抛出你的业务场景…", text: $inputText, axis: .vertical)
                .lineLimit(1...5)
                .padding(.horizontal, 12)
                .padding(.vertical, 9)
                .background(Color(.secondarySystemBackground))
                .cornerRadius(18)
                .disabled(isStreaming)

            if isStreaming {
                Button {
                    streamTask?.cancel()
                    isStreaming = false
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 30))
                        .foregroundColor(.red)
                }
            } else {
                Button {
                    let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    inputText = ""
                    sendMessage(trimmed)
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 30))
                        .foregroundColor(
                            inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
                            ? .secondary
                            : .accentColor
                        )
                }
                .disabled(inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || discussion == nil)
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 10)
        .background(Color(.systemBackground))
    }

    private func initializeConversation() async {
        guard discussion == nil else { return }
        isLoading = true
        errorMessage = nil
        defer { isLoading = false }

        if let existingId = existingDiscussionId {
            if let cached = store.cache.loadDiscussionDetail(id: existingId) {
                discussion = cached
                messages = cached.messages
            }
            do {
                let fresh = try await store.apiClient.fetchDiscussion(id: existingId)
                discussion = fresh
                messages = fresh.messages
                store.cache.saveDiscussionDetail(fresh)
            } catch {
                if discussion == nil {
                    errorMessage = error.localizedDescription
                }
            }
            return
        }

        if let ctx = newContext {
            do {
                let created = try await store.apiClient.createDiscussion(context: ctx)
                discussion = created
                messages = created.messages
                store.cache.saveDiscussionDetail(created)
                await store.refreshDiscussions()

                let opener: String
                if !ctx.userQuestion.isEmpty {
                    opener = ctx.userQuestion
                } else {
                    opener = "请围绕「\(ctx.sectionTitle)」展开四段式战略拆解，并结合我软件开发×设计创业者的基因给出可落地的现实抓手。"
                }
                sendMessage(opener)
            } catch {
                errorMessage = error.localizedDescription
            }
        }
    }

    private func sendMessage(_ text: String) {
        guard let discId = discussion?.id else { return }
        errorMessage = nil

        let localUserMsg = ChatMessage(
            id: UUID().uuidString,
            discussionId: discId,
            role: "user",
            content: text,
            createdAt: ""
        )
        messages.append(localUserMsg)
        streamingText = ""
        isStreaming = true

        streamTask = Task {
            do {
                let stream = store.apiClient.streamDiscussionMessage(discussionId: discId, content: text)
                for try await delta in stream {
                    streamingText += delta
                }
                let finalReply = streamingText.trimmingCharacters(in: .whitespacesAndNewlines)
                if !finalReply.isEmpty {
                    messages.append(
                        ChatMessage(
                            id: UUID().uuidString,
                            discussionId: discId,
                            role: "assistant",
                            content: finalReply,
                            createdAt: ""
                        )
                    )
                }
                streamingText = ""
                isStreaming = false

                // Persist refreshed server copy into offline cache
                if let updated = try? await store.apiClient.fetchDiscussion(id: discId) {
                    discussion = updated
                    messages = updated.messages
                    store.cache.saveDiscussionDetail(updated)
                }
                await store.refreshDiscussions()
            } catch {
                isStreaming = false
                if !Task.isCancelled {
                    errorMessage = error.localizedDescription
                }
            }
        }
    }
}

private struct MessageBubble: View {
    let message: ChatMessage
    var isLiveStreaming: Bool = false

    @State private var copied = false

    var body: some View {
        HStack {
            if message.isUser { Spacer(minLength: 42) }

            VStack(alignment: .leading, spacing: 6) {
                markdownText(message.content)
                    .font(.body)
                    .foregroundColor(message.isUser ? .white : .primary)
                    .textSelection(.enabled)

                if !message.isUser && !isLiveStreaming && !message.content.isEmpty {
                    HStack {
                        Spacer()
                        Button {
                            UIPasteboard.general.string = message.content
                            copied = true
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                copied = false
                            }
                        } label: {
                            Label(copied ? "已复制" : "复制", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.caption2)
                                .foregroundColor(.secondary)
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 11)
            .background(message.isUser ? Color.accentColor : Color(.secondarySystemBackground))
            .cornerRadius(16)

            if !message.isUser { Spacer(minLength: 18) }
        }
    }

    @ViewBuilder
    private func markdownText(_ content: String) -> some View {
        if let attr = try? AttributedString(
            markdown: content,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        ) {
            Text(attr)
        } else {
            Text(content)
        }
    }
}
