import Foundation
import TDLibKit

enum TgAuthStep: Equatable {
    case loading
    case waitPhoneNumber
    case waitCode
    case waitPassword(hint: String)
    case ready
    case closed
    case error(String)
}

@MainActor
final class TelegramService: ObservableObject {
    static let shared = TelegramService()

    // Same Telegram API credentials used in vdrive
    private let apiId = 37803360
    private let apiHash = "3716813e46b2191b1d779c13a66dd9b6"

    @Published var authStep: TgAuthStep = .loading
    @Published var statusMessage: String = "Connecting to Telegram..."
    @Published var chats: [TgChatItem] = []
    @Published var currentFiles: [TgFileItem] = []
    @Published var activeDownloads: [Int: TgFileItem] = [:]
    @Published var fileSpeeds: [Int: Double] = [:]
    @Published var isLoadingChats = false
    @Published var isLoadingFiles = false
    @Published var meUsername: String = ""
    @Published var myUserId: Int64 = 0
    @Published var isBotSession = false
    @Published var autoDownloadSavedMessages: Bool = UserDefaults.standard.object(forKey: "vdrive_auto_dl_saved") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoDownloadSavedMessages, forKey: "vdrive_auto_dl_saved") }
    }
    @Published var connectedBotUsername: String = UserDefaults.standard.string(forKey: "vdrive_connected_bot") ?? "" {
        didSet { UserDefaults.standard.set(connectedBotUsername, forKey: "vdrive_connected_bot") }
    }
    @Published var connectedBotChatId: Int64 = Int64(UserDefaults.standard.integer(forKey: "vdrive_connected_bot_chat_id")) {
        didSet { UserDefaults.standard.set(Int(connectedBotChatId), forKey: "vdrive_connected_bot_chat_id") }
    }
    @Published var autoDownloadFromBot: Bool = UserDefaults.standard.object(forKey: "vdrive_auto_dl_bot") as? Bool ?? true {
        didSet { UserDefaults.standard.set(autoDownloadFromBot, forKey: "vdrive_auto_dl_bot") }
    }

    private var manager: TDLibClientManager?
    private var client: TDLibClient?
    private var lastBytesSample: [Int: (bytes: Int64, time: Foundation.Date)] = [:]
    private var lastUIUpdate: [Int: Foundation.Date] = [:]
    private var selectedChatId: Int64?

    private init() {}

    func startIfNeeded() {
        guard client == nil else { return }
        let mgr = TDLibClientManager()
        self.manager = mgr
        self.client = mgr.createClient { [weak self] data, tdClient in
            guard let self else { return }
            guard let update = try? tdClient.decoder.decode(Update.self, from: data) else { return }
            Task { @MainActor in
                self.handleUpdate(update)
            }
        }
        Task {
            _ = try? await client?.setLogVerbosityLevel(newVerbosityLevel: 1)
            if let state = try? await client?.getAuthorizationState() {
                handleAuthState(state)
            }
        }
    }

    private func handleUpdate(_ update: Update) {
        switch update {
        case .updateAuthorizationState(let stateUpdate):
            handleAuthState(stateUpdate.authorizationState)
        case .updateFile(let fileUpdate):
            handleFileUpdate(fileUpdate.file)
        case .updateNewMessage(let msgUpdate):
            handleNewMessage(msgUpdate.message)
        default:
            break
        }
    }

    private func handleAuthState(_ state: AuthorizationState) {
        switch state {
        case .authorizationStateWaitTdlibParameters:
            authStep = .loading
            statusMessage = "Initializing TDLib..."
            sendTdlibParameters()
        case .authorizationStateWaitPhoneNumber:
            authStep = .waitPhoneNumber
            statusMessage = "Enter your Telegram phone number"
        case .authorizationStateWaitCode:
            authStep = .waitCode
            statusMessage = "Enter the verification code sent to Telegram"
        case .authorizationStateWaitPassword(let info):
            authStep = .waitPassword(hint: info.passwordHint)
            statusMessage = "Enter your 2FA password"
        case .authorizationStateReady:
            authStep = .ready
            statusMessage = "Connected to Telegram"
            Task {
                await fetchMe()
                await loadChats()
            }
        case .authorizationStateClosed:
            authStep = .closed
            client = nil
            manager = nil
        default:
            break
        }
    }

    private func sendTdlibParameters() {
        guard let client else { return }
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dbDir = docs.appendingPathComponent("tdlib_db", isDirectory: true)
        let filesDir = docs.appendingPathComponent("tdlib_files", isDirectory: true)
        try? FileManager.default.createDirectory(at: dbDir, withIntermediateDirectories: true)
        try? FileManager.default.createDirectory(at: filesDir, withIntermediateDirectories: true)

        Task {
            do {
                try await client.setTdlibParameters(
                    apiHash: apiHash,
                    apiId: apiId,
                    applicationVersion: "1.9.0",
                    databaseDirectory: dbDir.path,
                    databaseEncryptionKey: Data(),
                    deviceModel: "iPhone",
                    filesDirectory: filesDir.path,
                    systemLanguageCode: Locale.current.languageCode ?? "en",
                    systemVersion: ProcessInfo.processInfo.operatingSystemVersionString,
                    useChatInfoDatabase: true,
                    useFileDatabase: true,
                    useMessageDatabase: true,
                    useSecretChats: false,
                    useTestDc: false
                )
            } catch {
                authStep = .error(error.localizedDescription)
            }
        }
    }

    func sendPhoneNumber(_ phone: String) async throws {
        guard let client else { return }
        try await client.setAuthenticationPhoneNumber(
            phoneNumber: phone.trimmingCharacters(in: .whitespacesAndNewlines),
            settings: nil
        )
    }

    func sendCode(_ code: String) async throws {
        guard let client else { return }
        try await client.checkAuthenticationCode(code: code.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func sendPassword(_ password: String) async throws {
        guard let client else { return }
        try await client.checkAuthenticationPassword(password: password)
    }

    func sendBotToken(_ token: String) async throws {
        guard let client else { return }
        _ = try await client.checkAuthenticationBotToken(token: token.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    func resendCode() async throws {
        guard let client else { return }
        _ = try await client.resendAuthenticationCode(reason: nil)
    }

    func logOut() async {
        guard let client else { return }
        _ = try? await client.logOut()
        chats = []
        currentFiles = []
        activeDownloads = [:]
    }

    private func fetchMe() async {
        guard let client else { return }
        if let me = try? await client.getMe() {
            myUserId = me.id
            if case .userTypeBot = me.type {
                isBotSession = true
            } else {
                isBotSession = false
            }
            let name = [me.firstName, me.lastName].filter { !$0.isEmpty }.joined(separator: " ")
            if let uname = me.usernames?.activeUsernames.first, !uname.isEmpty {
                meUsername = "@\(uname)"
            } else {
                meUsername = name
            }
        }
    }

    func openSavedMessages() async -> TgChatItem? {
        guard let client, myUserId != 0 else { return nil }
        guard let chat = try? await client.createPrivateChat(force: false, userId: myUserId) else { return nil }
        return TgChatItem(id: chat.id, title: "Saved Messages", isBot: false, isChannel: false, unreadCount: 0, lastMessagePreview: "Forwarded files & movies")
    }

    private func handleNewMessage(_ msg: Message) {
        guard let fileItem = extractFileItem(from: msg) else { return }
        let isSaved = (myUserId != 0 && msg.chatId == myUserId && autoDownloadSavedMessages)
        let isWatchedBot = (autoDownloadFromBot && connectedBotChatId != 0 && msg.chatId == connectedBotChatId)
        let shouldAutoDownload = isBotSession || isSaved || isWatchedBot

        if selectedChatId == msg.chatId || isBotSession {
            if !currentFiles.contains(where: { $0.id == fileItem.id }) {
                currentFiles.insert(fileItem, at: 0)
            }
        }

        if shouldAutoDownload && !fileItem.isCompleted && !fileItem.isDownloading {
            startFastDownload(item: fileItem)
        }
    }

    func connectBot(username: String) async -> TgChatItem? {
        guard let chat = await openBotChat(username: username) else { return nil }
        connectedBotUsername = username.trimmingCharacters(in: .whitespacesAndNewlines)
        connectedBotChatId = chat.id
        return chat
    }

    func loadChats(limit: Int = 35) async {
        guard let client else { return }
        isLoadingChats = true
        defer { isLoadingChats = false }
        _ = try? await client.loadChats(chatList: .chatListMain, limit: limit)
        guard let result = try? await client.getChats(chatList: .chatListMain, limit: limit) else { return }

        var loaded: [TgChatItem] = []
        loaded.reserveCapacity(result.chatIds.count)
        for chatId in result.chatIds {
            if let chat = try? await client.getChat(chatId: chatId) {
                var isChannel = false
                if case .chatTypeSupergroup(let sg) = chat.type {
                    isChannel = sg.isChannel
                }
                let preview = extractMessagePreview(chat.lastMessage)
                loaded.append(
                    TgChatItem(
                        id: chat.id,
                        title: chat.title,
                        isBot: false,
                        isChannel: isChannel,
                        unreadCount: chat.unreadCount,
                        lastMessagePreview: preview
                    )
                )
            }
        }
        chats = loaded
    }

    func openBotChat(username: String) async -> TgChatItem? {
        guard let client else { return nil }
        let clean = username.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "@", with: "")
        guard !clean.isEmpty, let chat = try? await client.searchPublicChat(username: clean) else { return nil }
        let item = TgChatItem(id: chat.id, title: chat.title, isBot: true, isChannel: false, unreadCount: 0, lastMessagePreview: "")
        if !chats.contains(where: { $0.id == item.id }) {
            chats.insert(item, at: 0)
        }
        return item
    }

    func loadMediaMessages(chatId: Int64, query: String = "", limit: Int = 60) async {
        guard let client else { return }
        selectedChatId = chatId
        isLoadingFiles = true
        defer { isLoadingFiles = false }

        do {
            let messages: [Message]
            if query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                let hist = try await client.getChatHistory(chatId: chatId, fromMessageId: 0, limit: limit, offset: 0, onlyLocal: false)
                messages = hist.messages ?? []
            } else {
                let found = try await client.searchChatMessages(
                    chatId: chatId,
                    filter: nil,
                    fromMessageId: 0,
                    limit: limit,
                    offset: 0,
                    query: query,
                    senderId: nil,
                    topicId: nil
                )
                messages = found.messages
            }

            var items: [TgFileItem] = []
            for msg in messages {
                if let fileItem = extractFileItem(from: msg) {
                    items.append(fileItem)
                }
            }
            currentFiles = items
        } catch {
            currentFiles = []
        }
    }

    func startFastDownload(item: TgFileItem) {
        guard let client else { return }
        Task {
            do {
                let file = try await client.downloadFile(
                    fileId: item.fileId,
                    limit: 0,
                    offset: 0,
                    priority: 32,
                    synchronous: false
                )
                handleFileUpdate(file)
            } catch {
                statusMessage = "Download failed: \(error.localizedDescription)"
            }
        }
    }

    func cancelDownload(fileId: Int) {
        guard let client else { return }
        let activeName = activeDownloads[fileId]?.fileName
            ?? currentFiles.first(where: { $0.fileId == fileId })?.fileName
            ?? "video_\(fileId).mp4"
        let destDir = FastDownloadManager.filesDirectory

        Task {
            let fileInfo = try? await client.getFile(fileId: fileId)
            _ = try? await client.cancelDownloadFile(fileId: fileId, onlyIfPending: false)

            if let info = fileInfo, info.local.downloadedSize > 0, !info.local.path.isEmpty {
                let src = URL(fileURLWithPath: info.local.path)
                let partialName = activeName.hasPrefix("partial_") ? activeName : "partial_\(activeName)"
                let dest = destDir.appendingPathComponent(partialName)
                try? FileManager.default.removeItem(at: dest)
                try? FileManager.default.copyItem(at: src, to: dest)
                _ = try? await client.deleteFile(fileId: fileId)
                NotificationCenter.default.post(name: .vdriveFilesDidChange, object: nil)
            }

            activeDownloads.removeValue(forKey: fileId)
            fileSpeeds.removeValue(forKey: fileId)
        }
    }

    func seekStreamOffset(fileId: Int, offset: Int64, chunkLimit: Int64 = 16 * 1024 * 1024) async {
        guard let client else { return }
        _ = try? await client.downloadFile(
            fileId: fileId,
            limit: chunkLimit,
            offset: offset,
            priority: 32,
            synchronous: false
        )
    }

    func getFileInfo(fileId: Int) async -> File? {
        guard let client else { return nil }
        return try? await client.getFile(fileId: fileId)
    }

    func downloadedPrefixSize(fileId: Int, offset: Int64) async -> Int64 {
        guard let client else { return 0 }
        let res = try? await client.getFileDownloadedPrefixSize(fileId: fileId, offset: offset)
        return res?.size ?? 0
    }

    private func handleFileUpdate(_ file: File) {
        let now = Foundation.Date()
        let downloaded = file.local.downloadedSize
        let isDone = file.local.isDownloadingCompleted

        // Throttle SwiftUI updates to every 0.45s unless completed so iPhone 7 UI stays smooth
        if !isDone, let last = lastUIUpdate[file.id], now.timeIntervalSince(last) < 0.45 {
            return
        }
        lastUIUpdate[file.id] = now

        if let prev = lastBytesSample[file.id] {
            let dt = now.timeIntervalSince(prev.time)
            if dt >= 0.4 {
                let delta = max(0, downloaded - prev.bytes)
                let instant = Double(delta) / dt
                let prevSpeed = fileSpeeds[file.id] ?? instant
                fileSpeeds[file.id] = prevSpeed * 0.6 + instant * 0.4
                lastBytesSample[file.id] = (downloaded, now)
            }
        } else {
            lastBytesSample[file.id] = (downloaded, now)
        }

        if let idx = currentFiles.firstIndex(where: { $0.fileId == file.id }) {
            currentFiles[idx].downloadedBytes = downloaded
            currentFiles[idx].localPath = file.local.path.isEmpty ? nil : file.local.path
            currentFiles[idx].isDownloading = file.local.isDownloadingActive
            currentFiles[idx].isCompleted = file.local.isDownloadingCompleted
            if file.local.isDownloadingActive {
                activeDownloads[file.id] = currentFiles[idx]
            } else if file.local.isDownloadingCompleted {
                activeDownloads.removeValue(forKey: file.id)
                fileSpeeds.removeValue(forKey: file.id)
                copyCompletedFileToLibrary(file: file, name: currentFiles[idx].fileName)
            }
        } else if var active = activeDownloads[file.id] {
            active.downloadedBytes = downloaded
            active.localPath = file.local.path.isEmpty ? nil : file.local.path
            active.isDownloading = file.local.isDownloadingActive
            active.isCompleted = file.local.isDownloadingCompleted
            if file.local.isDownloadingCompleted {
                activeDownloads.removeValue(forKey: file.id)
                fileSpeeds.removeValue(forKey: file.id)
                copyCompletedFileToLibrary(file: file, name: active.fileName)
            } else {
                activeDownloads[file.id] = active
            }
        }
        BackgroundKeepAlive.shared.setActive(!activeDownloads.isEmpty, source: "tg")
    }

    private func copyCompletedFileToLibrary(file: File, name: String) {
        guard !file.local.path.isEmpty else { return }
        let srcPath = file.local.path
        let fileId = file.id
        let destDir = FastDownloadManager.filesDirectory
        Task.detached(priority: .utility) {
            let src = URL(fileURLWithPath: srcPath)
            let safeName = name.isEmpty ? src.lastPathComponent : name
            var dest = destDir.appendingPathComponent(safeName)
            if FileManager.default.fileExists(atPath: dest.path) {
                let stem = (safeName as NSString).deletingPathExtension
                let ext = (safeName as NSString).pathExtension
                dest = destDir.appendingPathComponent("\(stem)_\(fileId).\(ext)")
            }
            try? FileManager.default.copyItem(at: src, to: dest)
            await MainActor.run {
                NotificationCenter.default.post(name: .vdriveFilesDidChange, object: nil)
            }
        }
    }

    private func extractFileItem(from msg: Message) -> TgFileItem? {
        switch msg.content {
        case .messageVideo(let v):
            let name = v.video.fileName.isEmpty ? "video_\(msg.id).mp4" : v.video.fileName
            return TgFileItem(
                id: "\(msg.chatId)_\(msg.id)",
                chatId: msg.chatId,
                messageId: msg.id,
                fileId: v.video.video.id,
                fileName: name,
                mimeType: v.video.mimeType,
                totalBytes: v.video.video.expectedSize,
                downloadedBytes: v.video.video.local.downloadedSize,
                localPath: v.video.video.local.path.isEmpty ? nil : v.video.video.local.path,
                isDownloading: v.video.video.local.isDownloadingActive,
                isCompleted: v.video.video.local.isDownloadingCompleted,
                durationSec: v.video.duration,
                caption: v.caption.text
            )
        case .messageDocument(let d):
            let name = d.document.fileName.isEmpty ? "file_\(msg.id)" : d.document.fileName
            return TgFileItem(
                id: "\(msg.chatId)_\(msg.id)",
                chatId: msg.chatId,
                messageId: msg.id,
                fileId: d.document.document.id,
                fileName: name,
                mimeType: d.document.mimeType,
                totalBytes: d.document.document.expectedSize,
                downloadedBytes: d.document.document.local.downloadedSize,
                localPath: d.document.document.local.path.isEmpty ? nil : d.document.document.local.path,
                isDownloading: d.document.document.local.isDownloadingActive,
                isCompleted: d.document.document.local.isDownloadingCompleted,
                durationSec: 0,
                caption: d.caption.text
            )
        case .messageAudio(let a):
            let name = a.audio.fileName.isEmpty ? "audio_\(msg.id).mp3" : a.audio.fileName
            return TgFileItem(
                id: "\(msg.chatId)_\(msg.id)",
                chatId: msg.chatId,
                messageId: msg.id,
                fileId: a.audio.audio.id,
                fileName: name,
                mimeType: a.audio.mimeType,
                totalBytes: a.audio.audio.expectedSize,
                downloadedBytes: a.audio.audio.local.downloadedSize,
                localPath: a.audio.audio.local.path.isEmpty ? nil : a.audio.audio.local.path,
                isDownloading: a.audio.audio.local.isDownloadingActive,
                isCompleted: a.audio.audio.local.isDownloadingCompleted,
                durationSec: a.audio.duration,
                caption: a.caption.text
            )
        default:
            return nil
        }
    }

    private func extractMessagePreview(_ msg: Message?) -> String {
        guard let msg else { return "" }
        switch msg.content {
        case .messageText(let t): return t.text.text
        case .messageVideo(let v): return v.video.fileName.isEmpty ? "Video" : v.video.fileName
        case .messageDocument(let d): return d.document.fileName.isEmpty ? "Document" : d.document.fileName
        case .messageAudio(let a): return a.audio.fileName.isEmpty ? "Audio" : a.audio.fileName
        case .messagePhoto: return "Photo"
        default: return "Message"
        }
    }
}
