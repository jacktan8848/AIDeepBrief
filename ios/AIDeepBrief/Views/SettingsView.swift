import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var verifyStatus: String?
    @State private var isVerifying = false
    @State private var isCachingAll = false
    @State private var cacheFeedback: String?
    @State private var cacheSizeText = "0 KB"
    @State private var reminderTime: Date = Calendar.current.date(from: DateComponents(hour: 9, minute: 5)) ?? Date()

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("https://brief.yourdomain.com", text: $store.serverURL)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()
                        .keyboardType(.URL)

                    SecureField("访问 Token (APP_ACCESS_TOKEN)", text: $store.accessToken)
                        .textInputAutocapitalization(.never)
                        .autocorrectionDisabled()

                    Button {
                        Task { await testConnection() }
                    } label: {
                        HStack {
                            Text(isVerifying ? "正在测试连接…" : "测试连接并立即同步")
                            Spacer()
                            if isVerifying {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isVerifying || !store.isConfigured)

                    if let verifyStatus {
                        Text(verifyStatus)
                            .font(.caption)
                            .foregroundColor(verifyStatus.hasPrefix("✓") ? .green : .red)
                    }
                } header: {
                    Text("云服务器配置")
                } footer: {
                    Text("所有数据均存储在你的私人云服务器，Token 仅保存在本机。")
                }

                Section {
                    Toggle("每日阅读提醒", isOn: $store.reminderEnabled)
                        .onChange(of: store.reminderEnabled) { enabled in
                            Task {
                                if enabled {
                                    let ok = await NotificationManager.shared.scheduleDailyReminder(
                                        hour: store.reminderHour,
                                        minute: store.reminderMinute
                                    )
                                    if !ok {
                                        store.reminderEnabled = false
                                    }
                                } else {
                                    NotificationManager.shared.cancelDailyReminder()
                                }
                            }
                        }

                    if store.reminderEnabled {
                        DatePicker("提醒时间", selection: $reminderTime, displayedComponents: .hourAndMinute)
                            .onChange(of: reminderTime) { newDate in
                                let comps = Calendar.current.dateComponents([.hour, .minute], from: newDate)
                                store.reminderHour = comps.hour ?? 9
                                store.reminderMinute = comps.minute ?? 5
                                Task {
                                    _ = await NotificationManager.shared.scheduleDailyReminder(
                                        hour: store.reminderHour,
                                        minute: store.reminderMinute
                                    )
                                }
                            }
                    }
                } header: {
                    Text("本地通知提醒")
                } footer: {
                    Text("使用 iOS 本地定时通知，每天上午 9:05 准时提醒，自签名证书 100% 稳定可用。")
                }

                Section("离线阅读缓存") {
                    HStack {
                        Text("已缓存日报")
                        Spacer()
                        Text("\(store.cachedReportFiles.count) / \(store.reports.count) 篇")
                            .foregroundColor(.secondary)
                    }

                    HStack {
                        Text("缓存体积")
                        Spacer()
                        Text(cacheSizeText)
                            .foregroundColor(.secondary)
                    }

                    Button {
                        Task {
                            isCachingAll = true
                            cacheFeedback = nil
                            let (ok, fail) = await store.cacheAllReports()
                            refreshCacheSize()
                            cacheFeedback = fail == 0
                                ? "✓ 已离线缓存全部 \(ok) 篇内参"
                                : "已缓存 \(ok) 篇，\(fail) 篇失败"
                            isCachingAll = false
                        }
                    } label: {
                        HStack {
                            Text(isCachingAll ? "正在下载全部内参…" : "一键离线缓存全部内参")
                            Spacer()
                            if isCachingAll {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isCachingAll || !store.isConfigured || store.reports.isEmpty)

                    if let cacheFeedback {
                        Text(cacheFeedback)
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }

                    Button("清空本地缓存", role: .destructive) {
                        store.clearCache()
                        refreshCacheSize()
                        cacheFeedback = "缓存已清空"
                    }
                }

                Section("关于") {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text("v1.0.0（自用原生版）")
                            .foregroundColor(.secondary)
                    }
                }
            }
            .navigationTitle("设置")
            .onAppear {
                reminderTime = Calendar.current.date(
                    from: DateComponents(hour: store.reminderHour, minute: store.reminderMinute)
                ) ?? Date()
                refreshCacheSize()
            }
        }
    }

    private func testConnection() async {
        isVerifying = true
        verifyStatus = nil
        do {
            let res = try await store.apiClient.verifyConnection()
            let aiInfo = res.aiConfigured ? "AI 已就绪（\(res.model)）" : "未配置 AI_API_KEY"
            verifyStatus = "✓ 连接成功 · \(aiInfo)"
            await store.refreshAll()
            refreshCacheSize()
        } catch {
            verifyStatus = "✕ \(error.localizedDescription)"
        }
        isVerifying = false
    }

    private func refreshCacheSize() {
        let bytes = store.cache.cacheSizeBytes()
        cacheSizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
