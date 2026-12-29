import SwiftUI

@main
struct AIDeepBriefApp: App {
    @StateObject private var store = AppStore()
    @Environment(\.scenePhase) private var scenePhase

    init() {
        EditorialTheme.configureGlobalAppearance()
    }

    var body: some Scene {
        WindowGroup {
            RootTabView()
                .environmentObject(store)
                .tint(EditorialTheme.accent)
                .task {
                    await store.bootstrap()
                }
                .onChange(of: scenePhase) { newPhase in
                    if newPhase == .active {
                        Task {
                            await store.refreshIfStale(minInterval: 60)
                        }
                    }
                }
                .onOpenURL { url in
                    Task {
                        await store.handleDeepLink(url)
                    }
                }
        }
    }
}
