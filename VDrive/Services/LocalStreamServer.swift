import Foundation
import Network

/// Local HTTP/1.1 Range-request server on 127.0.0.1 for instant playback of
/// actively downloading Telegram TDLib files and local partial files.
final class LocalStreamServer {
    static let shared = LocalStreamServer()

    private var listener: NWListener?
    private(set) var port: UInt16 = 0
    private let secret = UUID().uuidString.replacingOccurrences(of: "-", with: "")
    private let queue = DispatchQueue(label: "co.adopix.vdrive.stream", attributes: .concurrent)

    private init() {}

    func streamURL(forTgFileId fileId: Int, fileName: String) -> URL? {
        startIfNeeded()
        guard port > 0 else { return nil }
        let ext = (fileName as NSString).pathExtension.isEmpty ? "mp4" : (fileName as NSString).pathExtension.lowercased()
        return URL(string: "http://127.0.0.1:\(port)/\(secret)/tg/\(fileId)/v.\(ext)")
    }

    func streamURL(forLocalPath path: String, totalBytes: Int64, fileName: String) -> URL? {
        startIfNeeded()
        guard port > 0 else { return nil }
        let encoded = path.addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? ""
        let ext = (fileName as NSString).pathExtension.isEmpty ? "mp4" : (fileName as NSString).pathExtension.lowercased()
        return URL(string: "http://127.0.0.1:\(port)/\(secret)/file/\(totalBytes)/\(ext)?p=\(encoded)")
    }

    private func startIfNeeded() {
        if listener != nil && port > 0 { return }
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let l = try? NWListener(using: params, on: .any) else { return }
        l.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        let sem = DispatchSemaphore(value: 0)
        l.stateUpdateHandler = { [weak self] state in
            if case .ready = state, let p = l.port?.rawValue {
                self?.port = p
                sem.signal()
            } else if case .failed = state {
                sem.signal()
            }
        }
        l.start(queue: queue)
        _ = sem.wait(timeout: .now() + 2.0)
        listener = l
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        conn.receive(minimumIncompleteLength: 1, maximumLength: 16384) { [weak self] data, _, _, error in
            guard let self, let data, error == nil,
                  let req = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }
            Task {
                await self.serve(request: req, over: conn)
            }
        }
    }

    private func serve(request: String, over conn: NWConnection) async {
        let lines = request.components(separatedBy: "\r\n")
        guard let firstLine = lines.first else {
            conn.cancel()
            return
        }
        let parts = firstLine.split(separator: " ")
        guard parts.count >= 2 else {
            conn.cancel()
            return
        }
        let isHead = parts[0] == "HEAD"
        let fullTarget = String(parts[1])
        let comps = URLComponents(string: "http://localhost\(fullTarget)")
        let pathParts = (comps?.path ?? "").split(separator: "/").map(String.init)
        guard pathParts.count >= 3, pathParts[0] == secret else {
            sendError(403, conn: conn)
            return
        }

        var rangeStart: Int64 = 0
        var rangeEnd: Int64 = -1
        for line in lines.dropFirst() {
            let low = line.lowercased()
            if low.hasPrefix("range:") {
                let val = low.dropFirst(6).trimmingCharacters(in: .whitespaces)
                if val.hasPrefix("bytes=") {
                    let r = val.dropFirst(6).split(separator: "-", maxSplits: 1, omittingEmptySubsequences: false)
                    if let s = r.first, !s.isEmpty, let parsed = Int64(s) {
                        rangeStart = parsed
                    }
                    if r.count > 1, !r[1].isEmpty, let parsedEnd = Int64(r[1]) {
                        rangeEnd = parsedEnd
                    }
                }
            }
        }

        if pathParts[1] == "tg", pathParts.count >= 3, let fileId = Int(pathParts[2]) {
            await serveTelegramFile(fileId: fileId, start: rangeStart, end: rangeEnd, isHead: isHead, conn: conn)
        } else {
            sendError(404, conn: conn)
        }
    }

    private func serveTelegramFile(fileId: Int, start: Int64, end: Int64, isHead: Bool, conn: NWConnection) async {
        guard let file = await TelegramService.shared.getFileInfo(fileId: fileId) else {
            sendError(404, conn: conn)
            return
        }
        let total = max(file.size, file.expectedSize)
        guard total > 0 else {
            sendError(404, conn: conn)
            return
        }
        let actualEnd = (end >= start && end < total) ? end : (total - 1)
        let contentLen = actualEnd - start + 1

        let header = """
        HTTP/1.1 206 Partial Content\r
        Accept-Ranges: bytes\r
        Content-Type: video/mp4\r
        Content-Length: \(contentLen)\r
        Content-Range: bytes \(start)-\(actualEnd)/\(total)\r
        Connection: close\r
        \r\n
        """
        guard await sendData(Data(header.utf8), conn: conn) else {
            conn.cancel()
            return
        }
        if isHead {
            conn.cancel()
            return
        }

        await TelegramService.shared.seekStreamOffset(fileId: fileId, offset: start, chunkLimit: 16 * 1024 * 1024)

        var cursor = start
        var lastPrefetchOffset: Int64 = start
        let chunkSize = 512 * 1024
        let prefetchWindow: Int64 = 16 * 1024 * 1024
        var handle: FileHandle?
        defer { try? handle?.close() }

        while cursor <= actualEnd {
            let prefix = await TelegramService.shared.downloadedPrefixSize(fileId: fileId, offset: cursor)
            if prefix <= 0 {
                await TelegramService.shared.seekStreamOffset(fileId: fileId, offset: cursor, chunkLimit: prefetchWindow)
                lastPrefetchOffset = cursor
                try? await Task.sleep(nanoseconds: 40_000_000)
                continue
            }
            if prefix < 4 * 1024 * 1024 && cursor - lastPrefetchOffset > 8 * 1024 * 1024 {
                lastPrefetchOffset = cursor + prefix
                await TelegramService.shared.seekStreamOffset(fileId: fileId, offset: lastPrefetchOffset, chunkLimit: prefetchWindow)
            }
            if handle == nil {
                guard let latest = await TelegramService.shared.getFileInfo(fileId: fileId),
                      !latest.local.path.isEmpty,
                      let fh = FileHandle(forReadingAtPath: latest.local.path) else {
                    try? await Task.sleep(nanoseconds: 40_000_000)
                    continue
                }
                handle = fh
            }
            let toRead = Int(min(Int64(chunkSize), min(prefix, actualEnd - cursor + 1)))
            try? handle?.seek(toOffset: UInt64(cursor))
            let chunk = handle?.readData(ofLength: toRead) ?? Data()
            if chunk.isEmpty {
                try? await Task.sleep(nanoseconds: 30_000_000)
                continue
            }
            let ok = await sendData(chunk, conn: conn)
            if !ok { break }
            cursor += Int64(chunk.count)
        }
        conn.cancel()
    }

    private func sendError(_ code: Int, conn: NWConnection) {
        let msg = "HTTP/1.1 \(code) Error\r\nContent-Length: 0\r\nConnection: close\r\n\r\n"
        conn.send(content: Data(msg.utf8), completion: .contentProcessed { _ in
            conn.cancel()
        })
    }

    private func sendData(_ data: Data, conn: NWConnection) async -> Bool {
        await withCheckedContinuation { cont in
            conn.send(content: data, completion: .contentProcessed { err in
                cont.resume(returning: err == nil)
            })
        }
    }
}
