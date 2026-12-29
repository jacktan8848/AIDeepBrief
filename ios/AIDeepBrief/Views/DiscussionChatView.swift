import SwiftUI
import MarkdownUI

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

    private let quickPrompts = [
        "给出 30 天内可验证的 MVP 切入点",
        "用反方视角做一次压力测试",
        "拆解最容易踩的 3 个商业化陷阱"
    ]

    init(newContext: DiscussContext) {
        self.newContext = newContext
        self.existingDiscussionId = nil
    }

    init(existingDiscussionId: String) {
        self.newContext = nil
        self.existingDiscussionId = existingDiscussionId
    }

    var body: some View {
        ZStack {
            EditorialTheme.paper.ignoresSafeArea()

            VStack(spacing: 0) {
                contextStrip
                EditorialDivider()

                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(alignment: .leading, spacing: 24) {
                            if isLoading && messages.isEmpty {
                                HStack(spacing: 10) {
                                    ProgressView()
                                        .tint(EditorialTheme.accent)
                                    Text("正在连接战略顾问…")
                                        .font(.system(size: 14))
                                        .foregroundColor(EditorialTheme.inkSecondary)
                                }
                                .frame(maxWidth: .infinity)
                                .padding(.top, 52)
                            }

                            ForEach(messages) { msg in
                                BorderlessMemoMessage(message: msg) {
                                    store.showToastMessage("已复制到剪贴板", icon: "doc.on.doc")
                                }
                                .id(msg.id)
                            }

                            if isStreaming {
                                BorderlessMemoMessage(
                                    message: ChatMessage(
                                        id: "streaming",
                                        discussionId: discussion?.id,
                                        role: "assistant",
                                        content: streamingText.isEmpty ? "正在深度拆解中…" : streamingText,
                                        createdAt: ""
                                    ),
                                    isLiveStreaming: true
                                )
                                .id("streaming-anchor")
                            }

                            if let errorMessage {
                                HStack(alignment: .top, spacing: 8) {
                                    Image(systemName: "exclamationmark.circle.fill")
                                        .foregroundColor(EditorialTheme.danger)
                                    Text(errorMessage)
                                        .font(.system(size: 13))
                                        .foregroundColor(EditorialTheme.danger)
                                }
                                .padding(12)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(EditorialTheme.danger.opacity(0.08))
                                .cornerRadius(10)
                            }

                            if !isStreaming && !messages.isEmpty && discussion != nil {
                                quickPromptStrip
                            }
                        }
                        .padding(.horizontal, 20)
                        .padding(.vertical, 20)
                    }
                    .onChange(of: messages.count) {
                        withAnimation(.easeOut(duration: 0.25)) {
                            proxy.scrollTo(messages.last?.id, anchor: .bottom)
                        }
                    }
                    .onChange(of: streamingText) {
                        proxy.scrollTo("streaming-anchor", anchor: .bottom)
                    }
                }

                EditorialDivider()
                inputBar
            }
        }
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .principal) {
                Text("战略顾问")
                    .font(EditorialTheme.serif(16, weight: .bold))
                    .foregroundColor(EditorialTheme.ink)
            }
            if newContext != nil {
                ToolbarItem(placement: .navigationBarLeading) {
                    Button("关闭") {
                        streamTask?.cancel()
                        dismiss()
                    }
                    .foregroundColor(EditorialTheme.inkSecondary)
                }
            }
        }
        .toolbar(.hidden, for: .tabBar)
        .task {
            await initializeConversation()
        }
        .onDisappear {
            streamTask?.cancel()
        }
    }

    @ViewBuilder
    private var contextStrip: some View {
        let sectionTitle = discussion?.sectionTitle ?? newContext?.sectionTitle ?? ""
        let subtitle: String = {
            if let disc = discussion {
                return disc.reportDate.isEmpty ? disc.reportTitle : "\(disc.reportDate) · \(disc.reportTitle)"
            }
            return newContext?.reportTitle ?? ""
        }()

        if !sectionTitle.isEmpty || !subtitle.isEmpty {
            HStack(spacing: 10) {
                Rectangle()
                    .fill(EditorialTheme.accent)
                    .frame(width: 2.5, height: 28)
                    .cornerRadius(2)

                VStack(alignment: .leading, spacing: 2) {
                    Text(sectionTitle)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundColor(EditorialTheme.ink)
                        .lineLimit(1)
                    Text(subtitle)
                        .font(.system(size: 11.5))
                        .foregroundColor(EditorialTheme.inkMuted)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 10)
            .background(EditorialTheme.paper)
        }
    }

    private var quickPromptStrip: some View {
        VStack(alignment: .leading, spacing: 10) {
            EditorialDivider()
                .padding(.bottom, 4)

            Text("继续追问")
                .font(EditorialTheme.mono(10, weight: .bold))
                .tracking(1.4)
                .foregroundColor(EditorialTheme.inkMuted)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(quickPrompts, id: \.self) { prompt in
                        Button {
                            Haptics.light()
                            sendMessage(prompt)
                        } label: {
                            Text(prompt)
                                .font(.system(size: 12.5, weight: .medium))
                                .foregroundColor(EditorialTheme.inkSecondary)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(EditorialTheme.paper)
                                .cornerRadius(9)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 9)
                                        .stroke(EditorialTheme.hairline, lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private var inputBar: some View {
        HStack(alignment: .bottom, spacing: 10) {
            TextField("继续追问你的业务场景…", text: $inputText, axis: .vertical)
                .font(.system(size: 15))
                .foregroundColor(EditorialTheme.ink)
                .lineLimit(1...5)
                .padding(.horizontal, 15)
                .padding(.vertical, 10)
                .background(EditorialTheme.surfaceSubtle)
                .cornerRadius(20)
                .disabled(isStreaming)

            if isStreaming {
                Button {
                    Haptics.light()
                    streamTask?.cancel()
                    isStreaming = false
                } label: {
                    Image(systemName: "stop.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(EditorialTheme.danger)
                }
            } else {
                let canSend = !inputText.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty && discussion != nil
                Button {
                    let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !trimmed.isEmpty else { return }
                    Haptics.light()
                    inputText = ""
                    sendMessage(trimmed)
                } label: {
                    Image(systemName: "arrow.up.circle.fill")
                        .font(.system(size: 32))
                        .foregroundColor(canSend ? EditorialTheme.ink : EditorialTheme.inkMuted.opacity(0.4))
                }
                .disabled(!canSend)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(EditorialTheme.paper)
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

// MARK: - Borderless Editorial Memo Message (Claude / Perplexity Native iOS Style)
private struct BorderlessMemoMessage: View {
    let message: ChatMessage
    var isLiveStreaming: Bool = false
    var onCopied: (() -> Void)? = nil

    @State private var copied = false

    var body: some View {
        if message.isUser {
            HStack {
                Spacer(minLength: 48)
                Text(message.content)
                    .font(.system(size: 14.5))
                    .foregroundColor(EditorialTheme.ink)
                    .lineSpacing(4)
                    .textSelection(.enabled)
                    .padding(.horizontal, 15)
                    .padding(.vertical, 11)
                    .background(EditorialTheme.surfaceSubtle)
                    .clipShape(
                        UnevenRoundedRectangle(
                            topLeadingRadius: 18,
                            bottomLeadingRadius: 18,
                            bottomTrailingRadius: 18,
                            topTrailingRadius: 5
                        )
                    )
            }
        } else {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    Circle()
                        .fill(EditorialTheme.accent)
                        .frame(width: 6, height: 6)
                    Text(isLiveStreaming ? "STRATEGIC MEMO · 推演中" : "STRATEGIC MEMO")
                        .font(EditorialTheme.mono(10, weight: .bold))
                        .tracking(1.4)
                        .foregroundColor(EditorialTheme.accent)
                    Spacer()
                }

                Markdown(message.content)
                    .markdownTheme(.gitHub)
                    .textSelection(.enabled)

                if !isLiveStreaming && !message.content.isEmpty {
                    HStack(spacing: 16) {
                        Button {
                            Haptics.light()
                            UIPasteboard.general.string = message.content
                            copied = true
                            onCopied?()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) {
                                copied = false
                            }
                        } label: {
                            Label(copied ? "已复制" : "复制全文", systemImage: copied ? "checkmark" : "doc.on.doc")
                                .font(.system(size: 11.5, weight: .medium))
                                .foregroundColor(EditorialTheme.inkMuted)
                        }
                        .buttonStyle(.plain)
                        Spacer()
                    }
                    .padding(.top, 2)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
