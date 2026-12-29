import SwiftUI
import PopupView

struct RootTabView: View {
    @EnvironmentObject private var store: AppStore

    var body: some View {
        TabView(selection: $store.selectedTab) {
            FeedView()
                .tabItem {
                    Label("内参", systemImage: "book.pages")
                }
                .tag(0)

            NotesAndBookmarksView()
                .tabItem {
                    Label("摘录", systemImage: "bookmark")
                }
                .tag(1)

            DiscussionsListView()
                .tabItem {
                    Label("对话", systemImage: "text.bubble")
                }
                .tag(2)

            SettingsView()
                .tabItem {
                    Label("偏好", systemImage: "slider.horizontal.3")
                }
                .tag(3)
        }
        .tint(EditorialTheme.accent)
        .popup(isPresented: $store.showToast) {
            if let toast = store.activeToast {
                EditorialToastView(toast: toast)
            }
        } customize: {
            $0
                .type(.floater(verticalPadding: 14, horizontalPadding: 16, useSafeAreaInset: true))
                .position(.top)
                .animation(.spring(response: 0.35, dampingFraction: 0.82))
                .autohideIn(2.2)
                .dragToDismiss(true)
                .closeOnTap(true)
        }
    }
}
