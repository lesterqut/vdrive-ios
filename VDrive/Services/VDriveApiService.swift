import Foundation

struct ServerFileItem: Identifiable, Codable {
    let id: String
    let name: String
    let size: Int64
    let status: String
    let downloadUrl: String?
}

@MainActor
final class VDriveApiService: ObservableObject {
    static let shared = VDriveApiService()

    @Published var serverURL: String {
        didSet { UserDefaults.standard.set(serverURL, forKey: "vdrive_server_url") }
    }
    @Published var pairingKey: String {
        didSet { UserDefaults.standard.set(pairingKey, forKey: "vdrive_pairing_key") }
    }
    @Published var isConnected = false
    @Published var statusText = "Not paired"
    @Published var serverFiles: [ServerFileItem] = []

    private init() {
        self.serverURL = UserDefaults.standard.string(forKey: "vdrive_server_url") ?? "https://140-245-197-88.sslip.io"
        self.pairingKey = UserDefaults.standard.string(forKey: "vdrive_pairing_key") ?? ""
        self.isConnected = !pairingKey.isEmpty
        if isConnected {
            statusText = "Paired"
        }
    }

    func pair(withCode code: String) async {
        let trimmed = code.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, let url = URL(string: "\(serverURL)/api/pair") else {
            statusText = "Invalid server URL or pairing code"
            return
        }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try? JSONSerialization.data(withJSONObject: ["code": trimmed])

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            if code < 400,
               let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let key = json["key"] as? String, !key.isEmpty {
                pairingKey = key
                isConnected = true
                statusText = "Paired with vdrive server"
                await fetchFiles()
            } else {
                statusText = "Pairing failed (HTTP \(code))"
            }
        } catch {
            statusText = "Server unreachable: \(error.localizedDescription)"
        }
    }

    func disconnect() {
        pairingKey = ""
        isConnected = false
        serverFiles = []
        statusText = "Disconnected"
    }

    func fetchFiles() async {
        guard !pairingKey.isEmpty, let url = URL(string: "\(serverURL)/api/files") else { return }
        var req = URLRequest(url: url)
        req.setValue(pairingKey, forHTTPHeaderField: "X-Key")
        req.setValue("application/json", forHTTPHeaderField: "Accept")

        do {
            let (data, resp) = try await URLSession.shared.data(for: req)
            let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard status < 400,
                  let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let arr = json["files"] as? [[String: Any]] else { return }

            serverFiles = arr.compactMap { dict in
                guard let id = dict["id"] as? String ?? (dict["fileId"] as? String),
                      let name = dict["name"] as? String else { return nil }
                let size = (dict["size"] as? NSNumber)?.int64Value ?? 0
                let st = dict["status"] as? String ?? "ready"
                let dl = dict["url"] as? String ?? "\(serverURL)/api/download/\(id)"
                return ServerFileItem(id: id, name: name, size: size, status: st, downloadUrl: dl)
            }
        } catch {
            statusText = "Sync error: \(error.localizedDescription)"
        }
    }
}
