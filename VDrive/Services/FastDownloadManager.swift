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
            headers: headers.isEmpty ? nil : headers,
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

        let mergedHeaders = headers.isEmpty ? (downloads[idx].headers ?? [:]) : headers
        downloads[idx].status = .downloading
        downloads[idx].errorMessage = nil
        saveMetadata()

        let fileName = downloads[idx].fileName
        activeTasks[id]?.cancel()
        activeTasks[id] = Task.detached(priority: .userInitiated) { [weak self] in
            guard let self else { return }
            do {
                if url.pathExtension.lowercased() == "m3u8" || urlStr.lowercased().contains(".m3u8") {
                    try await self.performHLSDownload(id: id, url: url, fileName: fileName, headers: mergedHeaders)
                } else {
                    try await self.performMultiConnectionDownload(id: id, url: url, fileName: fileName, headers: mergedHeaders)
                }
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

    private func performHLSDownload(id: String, url: URL, fileName: String, headers: [String: String]) async throws {
        var req = URLRequest(url: url)
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }
        let (playlistData, _) = try await URLSession.shared.data(for: req)
        guard var playlistText = String(data: playlistData, encoding: .utf8) else {
            throw NSError(domain: "VDriveHLS", code: 1, userInfo: [NSLocalizedDescriptionKey: "Invalid M3U8 playlist"])
        }

        var mediaPlaylistURL = url
        if playlistText.contains("#EXT-X-STREAM-INF") {
            let bestVariant = Self.pickBestHLSVariant(from: playlistText, baseURL: url)
            if let bestVariant {
                mediaPlaylistURL = bestVariant
                var vReq = URLRequest(url: bestVariant)
                headers.forEach { vReq.setValue($1, forHTTPHeaderField: $0) }
                let (vData, _) = try await URLSession.shared.data(for: vReq)
                if let vText = String(data: vData, encoding: .utf8) {
                    playlistText = vText
                }
            }
        }

        let segmentURLs = Self.extractHLSSegments(from: playlistText, baseURL: mediaPlaylistURL)
        guard !segmentURLs.isEmpty else {
            throw NSError(domain: "VDriveHLS", code: 2, userInfo: [NSLocalizedDescriptionKey: "No video segments found in M3U8"])
        }

        let totalSegs = Int64(segmentURLs.count)
        let baseName = (fileName as NSString).deletingPathExtension
        let outName = (baseName.isEmpty ? "web_video" : baseName) + ".ts"
        let dest = uniqueDestination(for: outName)

        let tracker = ProgressTracker(total: totalSegs)
        let config = URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost = 20
        config.networkServiceType = .responsiveData
        let hlsSession = URLSession(configuration: config)
        defer { hlsSession.finishTasksAndInvalidate() }

        let tempDir = FileManager.default.temporaryDirectory.appendingPathComponent("hls_\(id)", isDirectory: true)
        try? FileManager.default.createDirectory(at: tempDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 350_000_000)
                let snap = tracker.snapshot()
                await MainActor.run {
                    if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                        self.downloads[i].totalBytes = snap.bytes
                        self.downloads[i].downloadedBytes = snap.bytes
                        self.downloads[i].speedBytesPerSec = snap.speed
                    }
                }
            }
        }
        defer { ticker.cancel() }

        let maxWorkers = 16
        try await withThrowingTaskGroup(of: Void.self) { group in
            var nextIdx = 0
            func enqueueNext() {
                guard nextIdx < segmentURLs.count else { return }
                let segIdx = nextIdx
                let segURL = segmentURLs[segIdx]
                nextIdx += 1
                group.addTask {
                    var sReq = URLRequest(url: segURL)
                    headers.forEach { sReq.setValue($1, forHTTPHeaderField: $0) }
                    let (data, _) = try await hlsSession.data(for: sReq)
                    let segFile = tempDir.appendingPathComponent(String(format: "%06d.seg", segIdx))
                    try data.write(to: segFile)
                    tracker.add(Int64(data.count))
                }
            }
            for _ in 0..<min(maxWorkers, segmentURLs.count) {
                enqueueNext()
            }
            while try await group.next() != nil {
                enqueueNext()
            }
        }

        FileManager.default.createFile(atPath: dest.path, contents: nil)
        let outHandle = try FileHandle(forWritingTo: dest)
        defer { try? outHandle.close() }
        for segIdx in 0..<segmentURLs.count {
            let segFile = tempDir.appendingPathComponent(String(format: "%06d.seg", segIdx))
            if let segData = try? Data(contentsOf: segFile) {
                outHandle.write(segData)
            }
        }

        let finalSize = (try? FileManager.default.attributesOfItem(atPath: dest.path)[.size] as? Int64) ?? 0
        await MainActor.run {
            if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                self.downloads[i].status = .completed
                self.downloads[i].fileName = outName
                self.downloads[i].localPath = dest.path
                self.downloads[i].totalBytes = finalSize
                self.downloads[i].downloadedBytes = finalSize
                self.downloads[i].speedBytesPerSec = 0
                self.saveMetadata()
            }
            self.refreshLocalFiles()
        }
    }

    private static func pickBestHLSVariant(from text: String, baseURL: URL) -> URL? {
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        var bestBandwidth = -1
        var bestURL: URL?
        for i in 0..<lines.count {
            if lines[i].hasPrefix("#EXT-X-STREAM-INF") {
                var bw = 0
                if let range = lines[i].range(of: "BANDWIDTH=") {
                    let sub = lines[i][range.upperBound...]
                    let numStr = sub.prefix(while: { $0.isNumber })
                    bw = Int(numStr) ?? 0
                }
                if i + 1 < lines.count && !lines[i + 1].isEmpty && !lines[i + 1].hasPrefix("#") {
                    if bw >= bestBandwidth, let resolved = URL(string: lines[i + 1], relativeTo: baseURL)?.absoluteURL {
                        bestBandwidth = bw
                        bestURL = resolved
                    }
                }
            }
        }
        return bestURL
    }

    private static func extractHLSSegments(from text: String, baseURL: URL) -> [URL] {
        var result: [URL] = []
        let lines = text.components(separatedBy: .newlines).map { $0.trimmingCharacters(in: .whitespaces) }
        for line in lines {
            if line.isEmpty || line.hasPrefix("#") { continue }
            if let resolved = URL(string: line, relativeTo: baseURL)?.absoluteURL {
                result.append(resolved)
            }
        }
        return result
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

        let connections = totalBytes > 25 * 1024 * 1024 ? 25 : (totalBytes > 4 * 1024 * 1024 ? 12 : 4)
        let partSize = totalBytes / Int64(connections)
        let tracker = ProgressTracker(total: totalBytes)

        let downloader = MultiRangeDownloader(tracker: tracker)

        let ticker = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 350_000_000)
                let snap = tracker.snapshot()
                await MainActor.run {
                    if let i = self.downloads.firstIndex(where: { $0.id == id }) {
                        self.downloads[i].downloadedBytes = snap.bytes
                        self.downloads[i].speedBytesPerSec = snap.speed
                    }
                }
            }
        }
        defer {
            ticker.cancel()
            downloader.finish()
        }

        try await withThrowingTaskGroup(of: Void.self) { group in
            for part in 0..<connections {
                let start = Int64(part) * partSize
                let end = (part == connections - 1) ? (totalBytes - 1) : (start + partSize - 1)
                group.addTask {
                    try await downloader.downloadRange(url: url, dest: dest, start: start, end: end, headers: headers)
                }
            }
            try await group.waitForAll()
        }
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

private final class MultiRangeDownloader: NSObject, URLSessionDataDelegate {
    private struct ChunkState {
        let fileHandle: FileHandle
        var continuation: CheckedContinuation<Void, Error>?
    }

    private let tracker: ProgressTracker
    private let lock = NSLock()
    private var states: [Int: ChunkState] = [:]
    private var session: URLSession!

    init(tracker: ProgressTracker) {
        self.tracker = tracker
        super.init()
        let config = URLSessionConfiguration.ephemeral
        config.httpMaximumConnectionsPerHost = 32
        config.timeoutIntervalForRequest = 30
        config.networkServiceType = .responsiveData
        config.urlCache = nil
        config.requestCachePolicy = .reloadIgnoringLocalCacheData
        let queue = OperationQueue()
        queue.maxConcurrentOperationCount = 32
        self.session = URLSession(configuration: config, delegate: self, delegateQueue: queue)
    }

    func downloadRange(url: URL, dest: URL, start: Int64, end: Int64, headers: [String: String]) async throws {
        var req = URLRequest(url: url)
        req.setValue("bytes=\(start)-\(end)", forHTTPHeaderField: "Range")
        headers.forEach { req.setValue($1, forHTTPHeaderField: $0) }

        let fh = try FileHandle(forWritingTo: dest)
        try fh.seek(toOffset: UInt64(start))

        let task = session.dataTask(with: req)
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { (cont: CheckedContinuation<Void, Error>) in
                lock.lock()
                states[task.taskIdentifier] = ChunkState(fileHandle: fh, continuation: cont)
                lock.unlock()
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    func finish() {
        session.finishTasksAndInvalidate()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        lock.lock()
        let fh = states[dataTask.taskIdentifier]?.fileHandle
        lock.unlock()
        fh?.write(data)
        tracker.add(Int64(data.count))
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        lock.lock()
        let state = states.removeValue(forKey: task.taskIdentifier)
        lock.unlock()
        try? state?.fileHandle.close()
        if let error {
            state?.continuation?.resume(throwing: error)
        } else {
            state?.continuation?.resume()
        }
    }
}

private final class ProgressTracker: @unchecked Sendable {
    private let lock = NSLock()
    private var bytes: Int64 = 0
    private var lastSampleBytes: Int64 = 0
    private var lastSampleTime = Date()
    private var smoothedSpeed: Double = 0
    private let total: Int64

    init(total: Int64) {
        self.total = total
    }

    func add(_ count: Int64) {
        lock.lock()
        bytes += count
        lock.unlock()
    }

    func snapshot() -> (bytes: Int64, speed: Double) {
        lock.lock()
        defer { lock.unlock() }
        let now = Date()
        let dt = max(0.1, now.timeIntervalSince(lastSampleTime))
        let delta = max(0, bytes - lastSampleBytes)
        let instant = Double(delta) / dt
        smoothedSpeed = smoothedSpeed == 0 ? instant : (smoothedSpeed * 0.65 + instant * 0.35)
        lastSampleBytes = bytes
        lastSampleTime = now
        return (min(bytes, total), smoothedSpeed)
    }
}
