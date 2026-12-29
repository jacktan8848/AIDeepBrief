import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore

    @State private var showServerEditor = false
    @State private var isCachingAll = false
    @State private var cacheSizeText = "0 KB"
    @State private var reminderTime: Date = Calendar.current.date(from: DateComponents(hour: 9, minute: 5)) ?? Date()

    private var lastSyncLabel: String {
        guard let date = store.lastSyncedAt else { return "尚未同步" }
        let formatter = RelativeDateTimeFormatter()
        formatter.locale = Locale(identifier: "zh_CN")
        formatter.unitsStyle = .short
        return formatter.localizedString(for: date, relativeTo: Date())
    }

    private var cacheProgress: Double {
        guard !store.reports.isEmpty else { return 0 }
        return min(1.0, Double(store.cachedReportFiles.count) / Double(store.reports.count))
    }

    var body: some View {
        NavigationStack {
            ZStack {
                EditorialTheme.paper.ignoresSafeArea()

                List {
                    // 1. Zero-config Cloud Status Card
                    Section {
                        VStack(alignment: .leading, spacing: 12) {
                            HStack(spacing: 10) {
                                Circle()
                                    .fill(statusColor)
                                    .frame(width: 9, height: 9)

                                VStack(alignment: .leading, spacing: 2) {
                                    Text(store.connectionState.label)
                                        .font(.system(size: 15, weight: .semibold))
                                        .foregroundColor(EditorialTheme.ink)
                                    Text("上次自动同步：\(lastSyncLabel)")
                                        .font(.system(size: 12))
                                        .foregroundColor(EditorialTheme.inkMuted)
                                }

                                Spacer()

                                Button {
                                    Haptics.light()
                                    Task {
                                        await store.refreshAll(silent: false)
                                        refreshCacheSize()
                                    }
                                } label: {
                                    if store.isLoading {
                                        ProgressView()
                                            .scaleEffect(0.8)
                                    } else {
                                        Text("立即同步")
                                            .font(.system(size: 12.5, weight: .semibold))
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(EditorialTheme.surfaceSubtle)
                                            .foregroundColor(EditorialTheme.ink)
                                            .clipShape(Capsule())
                                    }
                                }
                                .buttonStyle(.plain)
                                .disabled(!store.isConfigured || store.isLoading)
                            }

                            if store.hasBuildPreset {
                                HStack(spacing: 6) {
                                    Image(systemName: "checkmark.shield.fill")
                                        .font(.system(size: 11))
                                        .foregroundColor(EditorialTheme.success)
                                    Text("已通过构建预置自动接入云端，安装即用、切回前台自动同步")
                                        .font(.system(size: 11.5))
                                        .foregroundColor(EditorialTheme.inkSecondary)
                                }
                                .padding(.horizontal, 10)
                                .padding(.vertical, 7)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .background(EditorialTheme.success.opacity(0.08))
                                .cornerRadius(8)
                            }
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(EditorialTheme.surface)

                        DisclosureGroup(
                            isExpanded: $showServerEditor,
                            content: {
                                TextField("https://brief.yourdomain.com", text: $store.serverURL)
                                    .font(.system(size: 14))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .keyboardType(.URL)
                                    .onSubmit {
                                        Task { await store.refreshAll(silent: false) }
                                    }

                                SecureField("访问 Token (APP_ACCESS_TOKEN)", text: $store.accessToken)
                                    .font(.system(size: 14))
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .onSubmit {
                                        Task { await store.refreshAll(silent: false) }
                                    }

                                HStack {
                                    Button("保存并自动同步") {
                                        Haptics.light()
                                        Task {
                                            await store.refreshAll(silent: false)
                                            if store.connectionState.isConnected {
                                                withAnimation { showServerEditor = false }
                                            }
                                        }
                                    }
                                    .font(.system(size: 14, weight: .semibold))
                                    .foregroundColor(EditorialTheme.accent)
                                    .disabled(!store.isConfigured || store.isLoading)

                                    Spacer()

                                    if store.hasBuildPreset {
                                        Button("恢复内置预置") {
                                            Task { await store.restoreBuildPreset() }
                                        }
                                        .font(.system(size: 13))
                                        .foregroundColor(EditorialTheme.inkSecondary)
                                    }
                                }
                            },
                            label: {
                                Label("高级：切换服务器或 Token", systemImage: "server.rack")
                                    .font(.system(size: 14))
                                    .foregroundColor(EditorialTheme.inkSecondary)
                            }
                        )
                        .listRowBackground(EditorialTheme.surface)
                    } header: {
                        Text("云端同步")
                    }

                    // 2. Reading Reminder
                    Section {
                        Toggle("每日内参推送提醒", isOn: $store.reminderEnabled)
                            .tint(EditorialTheme.accent)
                            .onChange(of: store.reminderEnabled) { enabled in
                                Task {
                                    if enabled {
                                        let ok = await NotificationManager.shared.scheduleDailyReminder(
                                            hour: store.reminderHour,
                                            minute: store.reminderMinute
                                        )
                                        if !ok {
                                            store.reminderEnabled = false
                                        } else {
                                            store.showToastMessage("已开启每日 \(String(format: "%02d:%02d", store.reminderHour, store.reminderMinute)) 提醒", icon: "bell.fill")
                                        }
                                    } else {
                                        NotificationManager.shared.cancelDailyReminder()
                                    }
                                }
                            }
                            .listRowBackground(EditorialTheme.surface)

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
                                .listRowBackground(EditorialTheme.surface)
                        }
                    } header: {
                        Text("阅读习惯")
                    } footer: {
                        Text("本地定时通知，每天上午 9:05 准时提醒，自签名证书 100% 稳定可用。")
                    }

                    // 3. Offline Reading Cache
                    Section {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text("离线内参覆盖")
                                    .font(.system(size: 14.5))
                                    .foregroundColor(EditorialTheme.ink)
                                Spacer()
                                Text("\(store.cachedReportFiles.count) / \(store.reports.count) 期 · \(cacheSizeText)")
                                    .font(EditorialTheme.mono(12, weight: .medium))
                                    .foregroundColor(EditorialTheme.inkMuted)
                            }
                            ProgressView(value: cacheProgress)
                                .tint(EditorialTheme.accent)
                        }
                        .padding(.vertical, 4)
                        .listRowBackground(EditorialTheme.surface)

                        Button {
                            Haptics.light()
                            Task {
                                isCachingAll = true
                                let (ok, fail) = await store.cacheAllReports()
                                refreshCacheSize()
                                store.showToastMessage(
                                    fail == 0 ? "已离线缓存全部 \(ok) 期深度内参" : "已缓存 \(ok) 期，\(fail) 期失败",
                                    icon: fail == 0 ? "arrow.down.circle.fill" : "exclamationmark.triangle",
                                    isError: fail > 0
                                )
                                isCachingAll = false
                            }
                        } label: {
                            HStack {
                                Label(isCachingAll ? "正在下载全部内参…" : "一键缓存全部历史内参", systemImage: "arrow.down.doc")
                                    .foregroundColor(EditorialTheme.ink)
                                Spacer()
                                if isCachingAll {
                                    ProgressView()
                                }
                            }
                        }
                        .disabled(isCachingAll || !store.isConfigured || store.reports.isEmpty)
                        .listRowBackground(EditorialTheme.surface)

                        Button("清空本地缓存", role: .destructive) {
                            Haptics.warning()
                            store.clearCache()
                            refreshCacheSize()
                        }
                        .listRowBackground(EditorialTheme.surface)
                    } header: {
                        Text("离线阅读")
                    }

                    // 4. About
                    Section {
                        HStack {
                            Text("版本")
                                .foregroundColor(EditorialTheme.ink)
                            Spacer()
                            Text("v2.0.0 · Editorial Edition")
                                .font(EditorialTheme.mono(12, weight: .medium))
                                .foregroundColor(EditorialTheme.inkMuted)
                        }
                        .listRowBackground(EditorialTheme.surface)
                    } header: {
                        Text("关于")
                    }
                }
                .scrollContentBackground(.hidden)
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) {
                    Text("偏好设置")
                        .font(EditorialTheme.serif(17, weight: .bold))
                        .foregroundColor(EditorialTheme.ink)
                }
            }
            .onAppear {
                reminderTime = Calendar.current.date(
                    from: DateComponents(hour: store.reminderHour, minute: store.reminderMinute)
                ) ?? Date()
                refreshCacheSize()
                if !store.isConfigured {
                    showServerEditor = true
                }
            }
        }
    }

    private var statusColor: Color {
        switch store.connectionState {
        case .connected: return EditorialTheme.success
        case .syncing: return EditorialTheme.accent
        case .offline: return .orange
        case .unconfigured: return EditorialTheme.inkMuted
        }
    }

    private func refreshCacheSize() {
        let bytes = store.cache.cacheSizeBytes()
        cacheSizeText = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
    }
}
