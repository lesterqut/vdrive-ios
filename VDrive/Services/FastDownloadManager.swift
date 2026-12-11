import Foundation

extension Notification.Name {
    static let vdriveFilesDidChange = Notification.Name("vdriveFilesDidChange")
}

@MainActor
final class FastDownloadManager: ObservableObject {
    static let shared = FastDownloadManager()

    static var filesDirectory: URL {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let dir = docs.appendingPathComponent("VDriveFiles", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    @Published var downloads: [DownloadItem] = []
    @Published var localFiles: [LocalMediaFile] = []

    private var activeTasks: [String: Task<Void, Never>] = [:]
    private let metadataURL: URL

    private init() {
        let docs = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        metadataURL = docs.appendingPathComponent("downloads.json")
        loadMetadata()
        refreshLocalFiles()
        NotificationCenter.default.addObserver(forName: .vdriveFilesDidChange, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in
                self?.refreshLocalFiles()
            }
        }
    }

    func refreshLocalFiles() {
        let dir = Self.filesDirectory
        let keys: [URLResourceKey] = [.fileSizeKey, .contentModificationDateKey, .isRegularFileKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(at: dir, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles]) else {
            localFiles = []
            return
        }
        localFiles = urls.compactMap { url in
            guard let vals = try? url.resourceValues(forKeys: Set(keys)),
                  vals.isRegularFile == true else { return nil }
            return LocalMediaFile(
                id: url.path,
                url: url,
                name: url.lastPathComponent,
                sizeBytes: Int64(vals.fileSize ?? 0),
                modifiedAt: vals.contentModificationDate ?? Date()
            )
        }
        .sorted { $0.modifiedAt > $1.modifiedAt }
    }

    func enqueueHTTPDownload(title: String, fileName: String, urlString: String, headers: [String: String] = [:]) {
        let id = UUID().uuidString
        let item = DownloadItem(
            id: id,
            title: title.isEmpty ? fileName : title,
            fileName: fileName,
            source: .directHTTP,
            remoteURL: urlString,
            tgFileId: nil,
            totalBytes: 0,
            downloadedBytes: 0,
            speedBytesPerSec: 0,
            status: .queued,
            localPath: nil,
            errorMessage: nil,
            createdAt: Date()
        )
        downloads.insert(item, at: 0)
        saveMetadata()
        startHTTPDownload(id: id, headers: headers)
    }

    func startHTTPDownload(id: String, headers: [String: String] = [:]) {
        guard let idx = downloads.firstIndex(where: { $0.id == id }),
              let urlStr = downloads[idx].remoteURL,
              let url = URL(string: urlStr) else { return }

        downloads[idx].status = .downloading
        downloads[idx].errorMessage = nil
        saveMetadata()

        let fileName = downloads[idx].fileName
        activeTasks[id]?.cancel()
        activeTasks[id] = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                try await self.performMultiConnectionDownload(id: id, url: url, fileName: fileName, headers: headers)
            } catch is CancellationError {
                await MainActor.run {
                    if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                        self.downloads[i].status = .paused
                        self.downloads[i].speedBytesPerSec = 0
                        self.saveMetadata()
                    }
                }
            } catch {
                await MainActor.run {
                    if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                        self.downloads[i].status = .failed
                        self.downloads[i].speedBytesPerSec = 0
                        self.downloads[i].errorMessage = error.localizedDescription
                        self.saveMetadata()
                    }
                }
            }
        }
    }

    func pauseDownload(id: String) {
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
        if let i = downloads.firstIndex(where: { $0.id == id }) {
            downloads[i].status = .paused
            downloads[i].speedBytesPerSec = 0
            saveMetadata()
        }
    }

    func removeDownload(id: String) {
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
        downloads.removeAll { $0.id == id }
        saveMetadata()
    }

    func deleteLocalFile(_ file: LocalMediaFile) {
        try? FileManager.default.removeItem(at: file.url)
        refreshLocalFiles()
    }

    func renameLocalFile(_ file: LocalMediaFile, to newName: String) {
        let trimmed = newName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let dest = file.url.deletingLastPathComponent().appendingPathComponent(trimmed)
        try? FileManager.default.moveItem(at: file.url, to: dest)
        refreshLocalFiles()
    }

    private func performMultiConnectionDownload(id: String, url: URL, fileName: String, headers: [String: String]) async throws {
        var headReq = URLRequest(url: url)
        headReq.httpMethod = "HEAD"
        headers.forEach { headReq.setValue($1, forHTTPHeaderField: $0) }

        let (_, headResp) = try await URLSession.shared.data(for: headReq)
        let httpResp = headResp as? HTTPURLResponse
        let totalBytes = httpResp?.expectedContentLength ?? -1
        let acceptRanges = (httpResp?.value(forHTTPHeaderField: "Accept-Ranges") ?? "").lowercased().contains("bytes")

        let dest = uniqueDestination(for: fileName)

        if acceptRanges && totalBytes > 2 * 1024 * 1024 {
            try await parallelRangeDownload(id: id, url: url, dest: dest, totalBytes: totalBytes, headers: headers)
        } else {
            try await singleStreamDownload(id: id, url: url, dest: dest, totalBytes: totalBytes, headers: headers)
        }

        await MainActor.run {
            if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                self.downloads[i].status = .completed
                self.downloads[i].localPath = dest.path
                self.downloads[i].speedBytesPerSec = 0
                if self.downloads[i].totalBytes > 0 {
                    self.downloads[i].downloadedBytes = self.downloads[i].totalBytes
                }
                self.saveMetadata()
            }
            self.refreshLocalFiles()
        }
    }

    private func parallelRangeDownload(id: String, url: URL, dest: URL, totalBytes: Int64, headers: [String: String]) async throws {
        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let handle = try FileHandle(forWritingTo: dest)
        try handle.truncate(atOffset: UInt64(totalBytes))
        try handle.close()

        await MainActor.run {
            if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                self.downloads[i].totalBytes = totalBytes
            }
        }

        let connections = totalBytes > 16 * 1024 * 1024 ? 12 : 8
        let partSize = totalBytes / Int64(connections)
        let tracker = ProgressTracker(total: totalBytes)

        let config = URLSessionConfiguration.default
        config.httpMaximumConnectionsPerHost = 16
        config.timeoutIntervalForRequest = 30
        config.networkServiceType = .responsiveData
        let session = URLSession(configuration: config)
        defer { session.finishTasksAndInvalidate() }

        let ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 350_000_000)
                let snap = await tracker.snapshot()
                await MainActor.run {
                    if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                        self.downloads[i].downloadedBytes = snap.bytes
                        self.downloads[i].speedBytesPerSec = snap.speed
                    }
                }
            }
        }
        defer { ticker.cancel() }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for part in 0..<connections {
                let start = Int64(part) * partSize
                let end = (part == connections - 1) ? (totalBytes - 1) : (start + partSize - 1)
                group.addTask {
                    try await self.downloadRangeChunk(session: session, url: url, dest: dest, start: start, end: end, headers: headers, tracker: tracker)
                }
            }
            try await group.waitForAll()
        }
    }

    private func downloadRangeChunk(session: URLSession, url: URL, dest: URL, start: Int64, end: Int64, headers: [String: String], tracker: ProgressTracker) async throws {
        var req = URLRequest(url: url)
        req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }

        let writer = try RangeChunkWriter(dest: dest, startOffset: start, tracker: tracker)
        try await writer.run(session: session, request: req)
    }

    private func singleStreamDownload(id: String, url: URL, dest: URL, totalBytes: Int64, headers: [String: String]) async throws {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let (tempURL, resp) = try await URLSession.shared.download(for: req)
        let expected = (resp as? HTTPURLResponse)?.expectedContentLength ?? totalBytes
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tempURL, to: dest)
        await MainActor.run {
            if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                self.downloads[i].totalBytes = max(expected, self.downloads[i].totalBytes)
                self.downloads[i].downloadedBytes = self.downloads[i].totalBytes
            }
        }
    }

    private func uniqueDestination(for fileName: String) -> URL {
        let dir = Self.filesDirectory
        let safe = fileName.isEmpty ? "download_\(Int(Date().timeIntervalSince1970)).bin" : fileName
        var candidate = dir.appendingPathComponent(safe)
        if FileManager.default.fileExists(atPath: candidate.path) {
            let stem = (safe as NSString).deletingPathExtension
            let ext = (safe as NSString).pathExtension
            candidate = dir.appendingPathComponent("\(stem)_\(Int(Date().timeIntervalSince1970)).\(ext)")
        }
        return candidate
    }

    private func saveMetadata() {
        if let data = try? JSONEncoder().encode(downloads) {
            try? data.write(to: metadataURL)
        }
    }

    private func loadMetadata() {
        guard let data = try? Data(contentsOf: metadataURL),
              let saved = try? JSONDecoder().decode([DownloadItem].self, from: data) else { return }
        downloads = saved.map { item in
            var copy = item
            if copy.status == .downloading || copy.status == .queued {
                copy.status = .paused
                copy.speedBytesPerSec = 0
            }
            return copy
        }
    }
}

private final class RangeChunkWriter: NSObject, URLSessionDataDelegate {
    private let fileHandle: FileHandle
    private let tracker: ProgressTracker
    private var continuation: CheckedContinuation<Void, Error>?
    private var task: URLSessionDataTask?

    init(dest: URL, startOffset: Int64, tracker: ProgressTracker) throws {
        self.fileHandle = try FileHandle(forWritingTo: dest)
        try self.fileHandle.seek(toOffset: UInt64(startOffset))
        self.tracker = tracker
        super.init()
    }

    func run(session: URLSession, request: URLRequest) async throws {
        let localConfig = session.configuration
        let delegateSession = URLSession(configuration: localConfig, delegate: self, delegateQueue: nil)
        defer { delegateSession.finishTasksAndInvalidate() }

        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                self.continuation = cont
                let t = delegateSession.dataTask(with: request)
                self.task = t
                t.resume()
            }
        } onCancel: {
            self.task?.cancel()
        }
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        fileHandle.write(data)
        let count = Int64(data.count)
        Task { await tracker.add(count) }
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        try? fileHandle.close()
        if let error {
            continuation?.resume(throwing: error)
        } else {
            continuation?.resume()
        }
        continuation = nil
    }
}

private actor ProgressTracker {
    private var bytes: Int64 = 0
    private var lastSampleBytes: Int64 = 0
    private var lastSampleTime = Date()
    private let total: Int64

    init(total: Int64) {
        self.total = total
    }

    func add(_ count: Int64) {
        bytes += count
    }

    func snapshot() -> (bytes: Int64, speed: Double) {
        let now = Date()
        let dt = max(0.1, now.timeIntervalSince(lastSampleTime))
        let delta = max(0, bytes - lastSampleBytes)
        let speed = Double(delta) / dt
        lastSampleBytes = bytes
        lastSampleTime = now
        return (min(bytes, total), speed)
    }
}
