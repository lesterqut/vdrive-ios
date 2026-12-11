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
                        VStack(spacing: 4) {
                            Image(systemName: tab.icon)
                                .font(.system(size: 17, weight: active ? .semibold : .regular))
                            Text(tab.title)
                                .font(.system(size: 11, weight: active ? .semibold : .regular))
                                .lineLimit(1)
                        }
                        .foregroundColor(active ? VDriveTheme.accent : VDriveTheme.textDim)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(.horizontal, 8)
            .background(VDriveTheme.surface)
        }
    }
}
