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
            LazyVStack(alignment: .leading, spacing: 12) {
                header

                // Minimal 25-connection HTTP downloader
                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Text("URL Download")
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
                            .foregroundColor(VDriveTheme.textPrimary)
                            .buttonStyle(.plain)
                        }

                        TextField("https://...", text: $directURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .darkInput()

                        HStack(spacing: 10) {
                            TextField("File name (optional)", text: $directName)
                                .darkInput()
                            Button {
                                guard let u = URL(string: directURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
                                let trimmed = directName.trimmingCharacters(in: .whitespacesAndNewlines)
                                let name = trimmed.isEmpty ? (u.lastPathComponent.isEmpty ? "video.mp4" : u.lastPathComponent) : trimmed
                                dl.enqueueHTTPDownload(title: name, fileName: name, urlString: u.absoluteString)
                                directURL = ""
                                directName = ""
                            } label: {
                                Text("Download")
                                    .font(.caption.bold())
                                    .fixedSize()
                                    .padding(.horizontal, 14)
                                    .padding(.vertical, 10)
                                    .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
                                    .foregroundColor(.black)
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if tg.activeDownloads.isEmpty && dl.downloads.isEmpty {
                    GlassCard {
                        Text("No active transfers.")
                            .font(.subheadline)
                            .foregroundColor(VDriveTheme.textDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                // Active Telegram downloads
                ForEach(Array(tg.activeDownloads.values), id: \.id) { item in
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(item.fileName)
                                .font(.subheadline.bold())
                                .foregroundColor(VDriveTheme.textPrimary)
                                .lineLimit(2)

                            ProgressView(value: item.progress)
                                .tint(.white)

                            HStack(spacing: 8) {
                                let spd = tg.fileSpeeds[item.fileId] ?? 0
                                let rem = max(0, item.totalBytes - item.downloadedBytes)
                                Text("\(Formatters.bytes(item.downloadedBytes)) / \(Formatters.bytes(item.totalBytes))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(VDriveTheme.textDim)
                                Spacer()
                                Text("\(Formatters.speed(spd)) • \(Formatters.eta(remainingBytes: rem, speedBytesPerSec: spd))")
                                    .font(.caption.monospacedDigit().bold())
                                    .foregroundColor(VDriveTheme.textPrimary)
                            }

                            HStack(spacing: 10) {
                                Button {
                                    if let url = LocalStreamServer.shared.streamURL(forTgFileId: item.fileId, fileName: item.fileName) {
                                        onPlay(PlayerLaunchItem(title: item.fileName, url: url, resumeKey: "tg_\(item.fileId)"))
                                    }
                                } label: {
                                    Label("Stream", systemImage: "play.fill")
                                        .font(.caption.bold())
                                        .fixedSize()
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 6)
                                        .background(Capsule().fill(Color.white))
                                        .foregroundColor(.black)
                                }
                                .buttonStyle(.plain)

                                Spacer()

                                Button {
                                    tg.cancelDownload(fileId: item.fileId)
                                } label: {
                                    Text("Cancel")
                                        .font(.caption.bold())
                                        .foregroundColor(VDriveTheme.textDim)
                                        .padding(.horizontal, 10)
                                        .padding(.vertical, 6)
                                        .background(Capsule().stroke(VDriveTheme.border, lineWidth: 0.8))
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                // HTTP downloads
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
                                    .foregroundColor(VDriveTheme.textDim)
                            }

                            if item.totalBytes > 0 {
                                ProgressView(value: item.progress)
                                    .tint(.white)
                            }

                            HStack {
                                Text("\(Formatters.bytes(item.downloadedBytes)) / \(Formatters.bytes(item.totalBytes))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(VDriveTheme.textDim)
                                Spacer()
                                if item.status == .downloading {
                                    let rem = max(0, item.totalBytes - item.downloadedBytes)
                                    Text("\(Formatters.speed(item.speedBytesPerSec)) • \(Formatters.eta(remainingBytes: rem, speedBytesPerSec: item.speedBytesPerSec))")
                                        .font(.caption.monospacedDigit().bold())
                                        .foregroundColor(VDriveTheme.textPrimary)
                                }
                            }

                            HStack(spacing: 12) {
                                if item.status == .downloading {
                                    Button("Pause") { dl.pauseDownload(id: item.id) }
                                        .font(.caption.bold())
                                        .foregroundColor(VDriveTheme.textPrimary)
                                        .buttonStyle(.plain)
                                } else if item.status == .paused || item.status == .failed {
                                    Button("Resume") { dl.startHTTPDownload(id: item.id) }
                                        .font(.caption.bold())
                                        .foregroundColor(VDriveTheme.textPrimary)
                                        .buttonStyle(.plain)
                                } else if item.status == .completed, let path = item.localPath, item.isVideo {
                                    Button("Play") {
                                        onPlay(PlayerLaunchItem(title: item.title, url: URL(fileURLWithPath: path), resumeKey: item.fileName))
                                    }
                                    .font(.caption.bold())
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .buttonStyle(.plain)
                                }

                                Spacer()

                                Button {
                                    dl.removeDownload(id: item.id)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.caption)
                                        .foregroundColor(VDriveTheme.textDim)
                                }
                                .buttonStyle(.plain)
                            }

                            if let err = item.errorMessage {
                                Text(err)
                                    .font(.caption2)
                                    .foregroundColor(VDriveTheme.textDim)
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var header: some View {
        HStack {
            Text("VDrive")
                .font(.title.bold())
                .foregroundColor(VDriveTheme.textPrimary)
            Spacer()
            HStack(spacing: 6) {
                Circle()
                    .fill(tg.authStep == .ready ? Color.white : Color(white: 0.35))
                    .frame(width: 7, height: 7)
                Text(tg.authStep == .ready ? "TG Ready" : "TG Offline")
                    .font(.caption)
                    .foregroundColor(VDriveTheme.textDim)
            }
        }
    }
}
