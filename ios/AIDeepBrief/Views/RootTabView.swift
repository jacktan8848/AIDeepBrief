import SwiftUI

struct RootTabView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        TabView(selection: $store.selectedTab) {
            FeedView()
                .tabItem {
                    Label("内参", systemImage: "newspaper")
                }
                .tag(0)

            NotesAndBookmarksView()
                .tabItem {
                    Label("收藏灵感", systemImage: "bookmark")
                }
                .tag(1)

            DiscussionsListView()
                .tabItem {
                    Label("深度讨论", systemImage: "bubble.left.and.bubble.right")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label("设置", systemImage: "gearshape")
                }
                .tag(3)
        }
    }
}
