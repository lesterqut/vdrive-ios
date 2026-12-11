import SwiftUI

struct ContentView: View {
    @StateObject private var tg = TelegramService.shared
    @StateObject private var dl = FastDownloadManager.shared
    @StateObject private var api = VDriveApiService.shared

    @State private var selectedTab: AppTab = .live
    @State private var playerItem: PlayerLaunchItem?

    var body: some View {
        ZStack(alignment: .bottom) {
            VDriveTheme.bg.ignoresSafeArea()

            Group {
                switch selectedTab {
                case .live:
                    LiveView(tg: tg, dl: dl) { playerItem = $0 }
                case .library:
                    TelegramLibraryView(tg: tg) { playerItem = $0 }
                case .files:
                    FilesView(dl: dl) { playerItem = $0 }
                case .drive:
                    BotDriveView(api: api, dl: dl) { playerItem = $0 }
                case .activity:
                    ActivityView(dl: dl) { playerItem = $0 }
                case .tools:
                    ToolsView(dl: dl)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            liquidTabBar
        }
        .fullScreenCover(item: $playerItem) { item in
            PlayerScreen(item: item)
        }
        .preferredColorScheme(.dark)
    }

    private var liquidTabBar: some View {
        HStack(spacing: 4) {
            ForEach(AppTab.allCases) { tab in
                let active = (tab == selectedTab)
                Button {
                    withAnimation(.spring(response: 0.32, dampingFraction: 0.78)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 3) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 16, weight: active ? .bold : .medium))
                        Text(tab.title)
                            .font(.system(size: 10, weight: active ? .bold : .medium))
                    }
                    .foregroundColor(active ? .black : VDriveTheme.textDim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        Group {
                            if active {
                                Capsule().fill(Color.white)
                            }
                        }
                    )
                }
            }
        }
        .padding(6)
        .background(
            Capsule()
                .fill(.ultraThinMaterial)
                .overlay(
                    Capsule().stroke(Color.white.opacity(0.22), lineWidth: 0.8)
                )
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 8)
    }
}
