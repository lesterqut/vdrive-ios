import SwiftUI

struct LiveView: View {
    @ObservedObject var tg: TelegramService
    @ObservedObject var dl: FastDownloadManager
    let onPlay: (PlayerLaunchItem) -> Void

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                header

                if tg.activeDownloads.isEmpty && dl.downloads.filter({ $0.status == .downloading }).isEmpty {
                    GlassCard {
                        VStack(spacing: 10) {
                            Image(systemName: "bolt.horizontal.circle")
                                .font(.system(size: 40))
                                .foregroundColor(VDriveTheme.accent)
                            Text("No active live transfers")
                                .font(.headline)
                                .foregroundColor(VDriveTheme.textPrimary)
                            Text("Start a movie or file download in Library (Telegram) or Drive, and tap Watch Live to stream instantly while it downloads at full speed.")
                                .font(.subheadline)
                                .foregroundColor(VDriveTheme.textDim)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 14)
                    }
                }

                ForEach(Array(tg.activeDownloads.values), id: \.id) { item in
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            HStack {
                                Image(systemName: "paperplane.fill")
                                    .foregroundColor(VDriveTheme.accent)
                                Text(item.fileName)
                                    .font(.headline)
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(Formatters.speed(tg.fileSpeeds[item.fileId] ?? 0))
                                    .font(.caption.monospacedDigit().bold())
                                    .foregroundColor(VDriveTheme.success)
                            }

                            ProgressView(value: item.progress)
                                .tint(VDriveTheme.accent)

                            HStack {
                                Text("\(Formatters.bytes(item.downloadedBytes)) / \(Formatters.bytes(item.totalBytes))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(VDriveTheme.textDim)
                                Spacer()
                                Button {
                                    if let url = LocalStreamServer.shared.streamURL(forTgFileId: item.fileId, fileName: item.fileName) {
                                        onPlay(PlayerLaunchItem(title: item.fileName, url: url, resumeKey: "tg_\(item.fileId)"))
                                    }
                                } label: {
                                    Label("Watch Live", systemImage: "play.fill")
                                        .font(.caption.bold())
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(VDriveTheme.accent))
                                        .foregroundColor(.black)
                                }

                                Button {
                                    tg.cancelDownload(fileId: item.fileId)
                                } label: {
                                    Image(systemName: "xmark.circle.fill")
                                        .foregroundColor(VDriveTheme.danger)
                                }
                            }
                        }
                    }
                }

                ForEach(dl.downloads.filter { $0.status == .downloading }) { item in
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "bolt.fill")
                                    .foregroundColor(VDriveTheme.accentWarm)
                                Text(item.title)
                                    .font(.headline)
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(Formatters.speed(item.speedBytesPerSec))
                                    .font(.caption.monospacedDigit().bold())
                                    .foregroundColor(VDriveTheme.success)
                            }
                            ProgressView(value: item.progress)
                                .tint(VDriveTheme.accentWarm)
                            HStack {
                                Text("\(Formatters.bytes(item.downloadedBytes)) / \(Formatters.bytes(item.totalBytes))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(VDriveTheme.textDim)
                                Spacer()
                                Button("Pause") {
                                    dl.pauseDownload(id: item.id)
                                }
                                .font(.caption.bold())
                                .foregroundColor(VDriveTheme.accent)
                            }
                        }
                    }
                }
            }
            .padding()
            .padding(.bottom, 84)
        }
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text("vdrive")
                    .font(.largeTitle.bold())
                    .foregroundColor(VDriveTheme.textPrimary)
                Text("Superfast Telegram & Cloud Streamer")
                    .font(.caption)
                    .foregroundColor(VDriveTheme.textDim)
            }
            Spacer()
            Circle()
                .fill(tg.authStep == .ready ? VDriveTheme.success : VDriveTheme.accentWarm)
                .frame(width: 10, height: 10)
        }
    }
}
