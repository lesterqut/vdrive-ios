import SwiftUI

struct BotDriveView: View {
    @ObservedObject var api: VDriveApiService
    @ObservedObject var dl: FastDownloadManager
    let onPlay: (PlayerLaunchItem) -> Void

    @State private var pairCode = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text("Bot & Drive")
                    .font(.largeTitle.bold())
                    .foregroundColor(VDriveTheme.textPrimary)

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("vdrive Server Pipeline")
                            .font(.headline)
                            .foregroundColor(VDriveTheme.textPrimary)
                        Text("Send a file to the bot in Telegram → Server → Google Drive → Superfast multi-connection download to your iPhone.")
                            .font(.caption)
                            .foregroundColor(VDriveTheme.textDim)

                        TextField("Server URL", text: $api.serverURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .textFieldStyle(.roundedBorder)

                        if !api.isConnected {
                            HStack {
                                TextField("Pairing code", text: $pairCode)
                                    .textInputAutocapitalization(.never)
                                    .textFieldStyle(.roundedBorder)
                                Button("Pair") {
                                    Task { await api.pair(withCode: pairCode) }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(VDriveTheme.accent)
                            }
                        } else {
                            HStack {
                                Label(api.statusText, systemImage: "checkmark.seal.fill")
                                    .font(.caption.bold())
                                    .foregroundColor(VDriveTheme.success)
                                Spacer()
                                Button("Refresh") {
                                    Task { await api.fetchFiles() }
                                }
                                .font(.caption.bold())
                                .foregroundColor(VDriveTheme.accent)
                                Button("Unpair") {
                                    api.disconnect()
                                }
                                .font(.caption.bold())
                                .foregroundColor(VDriveTheme.danger)
                            }
                        }
                    }
                }

                ForEach(api.serverFiles) { item in
                    GlassCard {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.name)
                                    .font(.headline)
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .lineLimit(1)
                                Text("\(Formatters.bytes(item.size)) • \(item.status)")
                                    .font(.caption)
                                    .foregroundColor(VDriveTheme.textDim)
                            }
                            Spacer()
                            if let urlStr = item.downloadUrl {
                                Button("Fast Download") {
                                    dl.enqueueHTTPDownload(
                                        title: item.name,
                                        fileName: item.name,
                                        urlString: urlStr,
                                        headers: ["X-Key": api.pairingKey]
                                    )
                                }
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(VDriveTheme.accent))
                                .foregroundColor(.black)
                            }
                        }
                    }
                }
            }
            .padding()
            .padding(.bottom, 84)
        }
    }
}
