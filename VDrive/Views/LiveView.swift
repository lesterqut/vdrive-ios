import SwiftUI
import UIKit

struct LiveView: View {
    @ObservedObject var tg: TelegramService
    @ObservedObject var dl: FastDownloadManager
    let onPlay: (PlayerLaunchItem) -> Void

    @State private var directURL = ""
    @State private var directName = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                header

                // 25-connection HTTP fast downloader
                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Fast URL Download (25x)")
                                .font(.subheadline.bold())
                                .foregroundColor(VDriveTheme.textPrimary)
                            Spacer()
                            Button("Paste & Go") {
                                if let clip = UIPasteboard.general.string?.trimmingCharacters(in: .whitespacesAndNewlines),
                                   let u = URL(string: clip), u.scheme?.hasPrefix("http") == true {
                                    let name = u.lastPathComponent.isEmpty ? "video.mp4" : u.lastPathComponent
                                    dl.enqueueHTTPDownload(title: name, fileName: name, urlString: u.absoluteString)
                                }
                            }
                            .font(.caption.bold())
                            .foregroundColor(VDriveTheme.accent)
                        }

                        TextField("https://... direct file link", text: $directURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .darkInput()

                        HStack(spacing: 8) {
                            TextField("File name (optional)", text: $directName)
                                .darkInput()
                            Button("Download") {
                                guard let u = URL(string: directURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
                                let trimmed = directName.trimmingCharacters(in: .whitespacesAndNewlines)
                                let name = trimmed.isEmpty ? (u.lastPathComponent.isEmpty ? "video.mp4" : u.lastPathComponent) : trimmed
                                dl.enqueueHTTPDownload(title: name, fileName: name, urlString: u.absoluteString)
                                directURL = ""
                                directName = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(VDriveTheme.accent)
                        }
                    }
                }

                if tg.activeDownloads.isEmpty && dl.downloads.isEmpty {
                    GlassCard {
                        VStack(spacing: 8) {
                            Text("No active transfers")
                                .font(.headline)
                                .foregroundColor(VDriveTheme.textPrimary)
                            Text("Forward a file to Saved Messages in Telegram, or paste any direct URL above.")
                                .font(.caption)
                                .foregroundColor(VDriveTheme.textDim)
                                .multilineTextAlignment(.center)
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 10)
                    }
                }

                // Active Telegram downloads
                ForEach(Array(tg.activeDownloads.values), id: \.id) { item in
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Image(systemName: "paperplane.fill")
                                    .foregroundColor(VDriveTheme.accent)
                                Text(item.fileName)
                                    .font(.subheadline.bold())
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
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 5)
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

                // HTTP downloads (active, paused, completed)
                ForEach(dl.downloads) { item in
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(item.title)
                                    .font(.subheadline.bold())
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(item.status.rawValue.capitalized)
                                    .font(.caption.bold())
                                    .foregroundColor(statusColor(item.status))
                            }

                            if item.totalBytes > 0 {
                                ProgressView(value: item.progress)
                                    .tint(VDriveTheme.accentWarm)
                            }

                            HStack {
                                Text("\(Formatters.bytes(item.downloadedBytes)) / \(Formatters.bytes(item.totalBytes))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(VDriveTheme.textDim)
                                if item.status == .downloading {
                                    Text("• \(Formatters.speed(item.speedBytesPerSec))")
                                        .font(.caption.monospacedDigit().bold())
                                        .foregroundColor(VDriveTheme.success)
                                }
                                Spacer()

                                if item.status == .downloading {
                                    Button("Pause") { dl.pauseDownload(id: item.id) }
                                        .font(.caption.bold())
                                        .foregroundColor(VDriveTheme.accent)
                                } else if item.status == .paused || item.status == .failed {
                                    Button("Resume") { dl.startHTTPDownload(id: item.id) }
                                        .font(.caption.bold())
                                        .foregroundColor(VDriveTheme.accent)
                                } else if item.status == .completed, let path = item.localPath, item.isVideo {
                                    Button("Play") {
                                        onPlay(PlayerLaunchItem(title: item.title, url: URL(fileURLWithPath: path), resumeKey: item.fileName))
                                    }
                                    .font(.caption.bold())
                                    .foregroundColor(VDriveTheme.accent)
                                }

                                Button {
                                    dl.removeDownload(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundColor(VDriveTheme.danger)
                                }
                            }

                            if let err = item.errorMessage {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundColor(VDriveTheme.danger)
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }

    private func statusColor(_ status: DownloadStatus) -> Color {
        switch status {
        case .completed: return VDriveTheme.success
        case .downloading: return VDriveTheme.accent
        case .failed: return VDriveTheme.danger
        default: return VDriveTheme.textDim
        }
    }

    private var header: some View {
        HStack {
            Text("vdrive")
                .font(.title.bold())
                .foregroundColor(VDriveTheme.textPrimary)
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(tg.authStep == .ready ? VDriveTheme.success : VDriveTheme.accentWarm)
                    .frame(width: 8, height: 8)
                Text(tg.authStep == .ready ? "TG Ready" : "TG Offline")
                    .font(.caption)
                    .foregroundColor(VDriveTheme.textDim)
            }
        }
    }
}
