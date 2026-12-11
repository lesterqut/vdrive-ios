import AVFoundation
import Foundation

enum VideoCompressPreset: String, CaseIterable, Identifiable {
    case low = "Small (480p)"
    case medium = "Balanced (720p)"
    case high = "High (1080p)"

    var id: String { rawValue }

    var avPreset: String {
        switch self {
        case .low: return AVAssetExportPresetMediumQuality
        case .medium: return AVAssetExportPreset1280x720
        case .high: return AVAssetExportPreset1920x1080
        }
    }
}

@MainActor
final class VideoToolsEngine: ObservableObject {
    static let shared = VideoToolsEngine()

    @Published var isProcessing = false
    @Published var progress: Double = 0
    @Published var statusText: String = ""

    private init() {}

    func trimVideo(sourceURL: URL, startSeconds: Double, endSeconds: Double) async throws -> URL {
        isProcessing = true
        progress = 0
        statusText = "Trimming video..."
        defer { isProcessing = false }

        let asset = AVURLAsset(url: sourceURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetPassthrough)
                ?? AVAssetExportSession(asset: asset, presetName: AVAssetExportPresetHighestQuality) else {
            throw NSError(domain: "VDriveTools", code: 1, userInfo: [NSLocalizedDescriptionKey: "Cannot create export session"])
        }

        let outName = "trim_\(Int(Date().timeIntervalSince1970))_\(sourceURL.deletingPathExtension().lastPathComponent).mp4"
        let outURL = FastDownloadManager.filesDirectory.appendingPathComponent(outName)
        try? FileManager.default.removeItem(at: outURL)

        let start = CMTime(seconds: max(0, startSeconds), preferredTimescale: 600)
        let end = CMTime(seconds: max(startSeconds + 0.5, endSeconds), preferredTimescale: 600)
        session.timeRange = CMTimeRange(start: start, end: end)
        session.outputURL = outURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        try await runExport(session)
        statusText = "Saved \(outName)"
        NotificationCenter.default.post(name: .vdriveFilesDidChange, object: nil)
        return outURL
    }

    func compressVideo(sourceURL: URL, preset: VideoCompressPreset) async throws -> URL {
        isProcessing = true
        progress = 0
        statusText = "Compressing (\(preset.rawValue))..."
        defer { isProcessing = false }

        let asset = AVURLAsset(url: sourceURL)
        guard let session = AVAssetExportSession(asset: asset, presetName: preset.avPreset) else {
            throw NSError(domain: "VDriveTools", code: 2, userInfo: [NSLocalizedDescriptionKey: "Unsupported compression preset"])
        }

        let outName = "compressed_\(Int(Date().timeIntervalSince1970))_\(sourceURL.deletingPathExtension().lastPathComponent).mp4"
        let outURL = FastDownloadManager.filesDirectory.appendingPathComponent(outName)
        try? FileManager.default.removeItem(at: outURL)

        session.outputURL = outURL
        session.outputFileType = .mp4
        session.shouldOptimizeForNetworkUse = true

        try await runExport(session)
        statusText = "Saved \(outName)"
        NotificationCenter.default.post(name: .vdriveFilesDidChange, object: nil)
        return outURL
    }

    private func runExport(_ session: AVAssetExportSession) async throws {
        let timer = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 150_000_000)
                await MainActor.run {
                    self.progress = Double(session.progress)
                }
            }
        }
        defer { timer.cancel() }

        await withCheckedContinuation { cont in
            session.exportAsynchronously {
                cont.resume()
            }
        }
        if let err = session.error {
            throw err
        }
    }
}
