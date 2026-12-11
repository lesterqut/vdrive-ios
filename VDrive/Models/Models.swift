import Foundation

enum AppTab: Int, CaseIterable, Identifiable {
    case live = 0
    case library = 1
    case files = 2
    case drive = 3
    case activity = 4
    case tools = 5

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .live: return "Live"
        case .library: return "Library"
        case .files: return "Files"
        case .drive: return "Drive"
        case .activity: return "Activity"
        case .tools: return "Tools"
        }
    }

    var icon: String {
        switch self {
        case .live: return "bolt.fill"
        case .library: return "paperplane.fill"
        case .files: return "folder.fill"
        case .drive: return "externaldrive.fill.badge.icloud"
        case .activity: return "arrow.down.circle.fill"
        case .tools: return "wand.and.stars"
        }
    }
}

enum DownloadStatus: String, Codable {
    case queued
    case downloading
    case paused
    case completed
    case failed
}

enum DownloadSource: String, Codable {
    case telegram
    case directHTTP
}

struct DownloadItem: Identifiable, Codable, Equatable {
    let id: String
    var title: String
    var fileName: String
    var source: DownloadSource
    var remoteURL: String?
    var tgFileId: Int?
    var totalBytes: Int64
    var downloadedBytes: Int64
    var speedBytesPerSec: Double
    var status: DownloadStatus
    var localPath: String?
    var errorMessage: String?
    var createdAt: Date

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(downloadedBytes) / Double(totalBytes)))
    }

    var isVideo: Bool {
        let ext = (fileName as NSString).pathExtension.lowercased()
        return ["mp4", "mkv", "avi", "mov", "webm", "m4v", "ts", "flv", "3gp"].contains(ext)
    }
}

struct TgChatItem: Identifiable, Hashable {
    let id: Int64
    let title: String
    let isBot: Bool
    let isChannel: Bool
    let unreadCount: Int
    let lastMessagePreview: String
}

struct TgFileItem: Identifiable, Hashable {
    let id: String
    let chatId: Int64
    let messageId: Int64
    let fileId: Int
    let fileName: String
    let mimeType: String
    let totalBytes: Int64
    var downloadedBytes: Int64
    var localPath: String?
    var isDownloading: Bool
    var isCompleted: Bool
    let durationSec: Int
    let caption: String

    var progress: Double {
        guard totalBytes > 0 else { return 0 }
        return min(1.0, max(0.0, Double(downloadedBytes) / Double(totalBytes)))
    }
}

struct LocalMediaFile: Identifiable, Hashable {
    let id: String
    let url: URL
    let name: String
    let sizeBytes: Int64
    let modifiedAt: Date

    var isVideo: Bool {
        let ext = url.pathExtension.lowercased()
        return ["mp4", "mkv", "avi", "mov", "webm", "m4v", "ts", "flv", "3gp"].contains(ext)
    }
}

struct PlayerLaunchItem: Identifiable, Equatable {
    let id = UUID()
    let title: String
    let url: URL
    let resumeKey: String
}
