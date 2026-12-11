import AVFoundation
import SwiftUI

struct ToolsView: View {
    @ObservedObject var dl: FastDownloadManager
    @ObservedObject private var engine = VideoToolsEngine.shared

    @State private var selectedFile: LocalMediaFile?
    @State private var startSec: Double = 0
    @State private var endSec: Double = 30
    @State private var totalSec: Double = 60
    @State private var compressPreset: VideoCompressPreset = .medium
    @State private var resultBanner: String?

    private var videoFiles: [LocalMediaFile] {
        dl.localFiles.filter { $0.isVideo }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Video Tools")
                    .font(.largeTitle.bold())
                    .foregroundColor(VDriveTheme.textPrimary)

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Select Video from Files")
                            .font(.headline)
                            .foregroundColor(VDriveTheme.textPrimary)

                        if videoFiles.isEmpty {
                            Text("Download a video first to trim or compress it.")
                                .font(.caption)
                                .foregroundColor(VDriveTheme.textDim)
                        } else {
                            Picker("Video", selection: $selectedFile) {
                                Text("Choose video...").tag(Optional<LocalMediaFile>.none)
                                ForEach(videoFiles) { f in
                                    Text(f.name).tag(Optional(f))
                                }
                            }
                            .pickerStyle(.menu)
                            .tint(VDriveTheme.accent)
                            .onChange(of: selectedFile) { f in
                                if let f { loadDuration(for: f.url) }
                            }
                        }
                    }
                }

                if let file = selectedFile {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Cut / Trim for Status")
                                .font(.headline)
                                .foregroundColor(VDriveTheme.textPrimary)

                            Text("Start: \(Formatters.duration(Int(startSec)))  •  End: \(Formatters.duration(Int(endSec)))")
                                .font(.caption.monospacedDigit())
                                .foregroundColor(VDriveTheme.textDim)

                            Slider(value: $startSec, in: 0...max(1, totalSec - 1))
                                .tint(VDriveTheme.accent)
                            Slider(value: $endSec, in: min(totalSec, startSec + 1)...max(2, totalSec))
                                .tint(VDriveTheme.accentWarm)

                            Button("Export Trimmed Clip") {
                                Task {
                                    do {
                                        let out = try await engine.trimVideo(sourceURL: file.url, startSeconds: startSec, endSeconds: endSec)
                                        resultBanner = "Saved \(out.lastPathComponent)"
                                    } catch {
                                        resultBanner = error.localizedDescription
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(VDriveTheme.accent)
                            .disabled(engine.isProcessing)
                        }
                    }

                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Compress Video")
                                .font(.headline)
                                .foregroundColor(VDriveTheme.textPrimary)

                            Picker("Quality", selection: $compressPreset) {
                                ForEach(VideoCompressPreset.allCases) { p in
                                    Text(p.rawValue).tag(p)
                                }
                            }
                            .pickerStyle(.segmented)

                            Button("Compress Now") {
                                Task {
                                    do {
                                        let out = try await engine.compressVideo(sourceURL: file.url, preset: compressPreset)
                                        resultBanner = "Saved \(out.lastPathComponent)"
                                    } catch {
                                        resultBanner = error.localizedDescription
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(VDriveTheme.accentWarm)
                            .disabled(engine.isProcessing)
                        }
                    }
                }

                if engine.isProcessing {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 8) {
                            Text(engine.statusText)
                                .font(.subheadline)
                                .foregroundColor(VDriveTheme.textPrimary)
                            ProgressView(value: engine.progress)
                                .tint(VDriveTheme.accent)
                        }
                    }
                }

                if let resultBanner {
                    Text(resultBanner)
                        .font(.caption)
                        .foregroundColor(VDriveTheme.success)
                }
            }
            .padding()
            .padding(.bottom, 84)
        }
        .onAppear { dl.refreshLocalFiles() }
    }

    private func loadDuration(for url: URL) {
        let asset = AVURLAsset(url: url)
        Task {
            if let dur = try? await asset.load(.duration) {
                let sec = max(2, CMTimeGetSeconds(dur))
                await MainActor.run {
                    totalSec = sec
                    startSec = 0
                    endSec = min(30, sec)
                }
            }
        }
    }
}
