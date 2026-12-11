import SwiftUI

struct ActivityView: View {
    @ObservedObject var dl: FastDownloadManager
    let onPlay: (PlayerLaunchItem) -> Void

    @State private var directURL = ""
    @State private var directName = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Activity")
                    .font(.largeTitle.bold())
                    .foregroundColor(VDriveTheme.textPrimary)

                GlassCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("25-Connection Fast HTTP Downloader")
                            .font(.headline)
                            .foregroundColor(VDriveTheme.textPrimary)
                        TextField("Direct file / stream URL (https://...)", text: $directURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)
                        HStack {
                            TextField("File name (optional, e.g. movie.mp4)", text: $directName)
                                .textFieldStyle(.roundedBorder)
                            Button("Download") {
                                guard let u = URL(string: directURL.trimmingCharacters(in: .whitespacesAndNewlines)) else { return }
                                let name = directName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ? u.lastPathComponent : directName
                                dl.enqueueHTTPDownload(title: name, fileName: name.isEmpty ? "video.mp4" : name, urlString: u.absoluteString)
                                directURL = ""
                                directName = ""
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(VDriveTheme.accent)
                        }
                    }
                }

                ForEach(dl.downloads) { item in
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Text(item.title)
                                    .font(.headline)
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .lineLimit(1)
                                Spacer()
                                Text(item.status.rawValue.capitalized)
                                    .font(.caption.bold())
                                    .foregroundColor(statusColor(item.status))
                            }

                            if item.totalBytes > 0 {
                                ProgressView(value: item.progress)
                                    .tint(VDriveTheme.accent)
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
            .padding(.bottom, 84)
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
}
