import SwiftUI

struct ContentView: View {
    @StateObject private var tg = TelegramService.shared
    @StateObject private var dl = FastDownloadManager.shared
    @StateObject private var api = VDriveApiService.shared

    @State private var selectedTab: AppTab = .live
    @State private var playerItem: PlayerLaunchItem?

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                VDriveTheme.bg.ignoresSafeArea()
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

            dockedTabBar
        }
        .background(VDriveTheme.bg.ignoresSafeArea())
        .fullScreenCover(item: $playerItem) { item in
            PlayerScreen(item: item)
        }
        .preferredColorScheme(.dark)
    }

    private var dockedTabBar: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(VDriveTheme.border)
                .frame(height: 0.6)

            HStack(spacing: 0) {
                ForEach(AppTab.allCases) { tab in
                    let active = (tab == selectedTab)
                    Button {
                        selectedTab = tab
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 16, weight: active ? .semibold : .regular))
                            Text(tab.title)
                                .font(.system(size: 10, weight: active ? .semibold : .regular))
                                .lineLimit(1)
                                .minimumScaleFactor(0.8)
                        }
                        .foregroundColor(active ? VDriveTheme.accent : VDriveTheme.textDim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 8)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 4)
            .background(VDriveTheme.surface)
        }
    }
}
