import SwiftUI

struct ContentView: View {
    @StateObject private var tg = TelegramService.shared
    @StateObject private var dl = FastDownloadManager.shared
    @StateObject private var api = VDriveApiService.shared

    @State private var selectedTab: AppTab = .live
    @State private var playerItem: PlayerLaunchItem?
    @Namespace private var tabNamespace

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
        HStack(spacing: 2) {
            ForEach(AppTab.allCases) { tab in
                let active = (tab == selectedTab)
                Button {
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.78)) {
                        selectedTab = tab
                    }
                } label: {
                    VStack(spacing: 4) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 17, weight: active ? .semibold : .regular))
                            .scaleEffect(active ? 1.06 : 1.0)
                        Text(tab.title)
                            .font(.system(size: 10, weight: active ? .semibold : .medium))
                            .lineLimit(1)
                            .minimumScaleFactor(0.8)
                    }
                    .foregroundColor(active ? VDriveTheme.accent : VDriveTheme.textDim)
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 8)
                    .background(
                        ZStack {
                            if active {
                                RoundedRectangle(cornerRadius: 16, style: .continuous)
                                    .fill(VDriveTheme.accent.opacity(0.16))
                                    .overlay(
                                        RoundedRectangle(cornerRadius: 16, style: .continuous)
                                            .stroke(VDriveTheme.accent.opacity(0.45), lineWidth: 0.8)
                                    )
                                    .matchedGeometryEffect(id: "activeTab", in: tabNamespace)
                            }
                        }
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(5)
        .background(
            RoundedRectangle(cornerRadius: 22, style: .continuous)
                .fill(Color(red: 0.07, green: 0.07, blue: 0.09).opacity(0.92))
                .background(.ultraThinMaterial, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 22, style: .continuous)
                        .stroke(
                            LinearGradient(
                                colors: [Color.white.opacity(0.24), Color.white.opacity(0.06)],
                                startPoint: .top,
                                endPoint: .bottom
                            ),
                            lineWidth: 0.8
                        )
                )
                .shadow(color: .black.opacity(0.55), radius: 16, y: 6)
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 6)
    }
}
