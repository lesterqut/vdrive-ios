import SwiftUI

struct BotDriveView: View {
    @ObservedObject var api: VDriveApiService
    @ObservedObject var dl: FastDownloadManager
    let onPlay: (PlayerLaunchItem) -> Void

    @State private var pairCode = ""

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                Text("Drive")
                    .font(.title.bold())
                    .foregroundColor(VDriveTheme.textPrimary)

                GlassCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text("Server Pairing")
                            .font(.subheadline.bold())
                            .foregroundColor(VDriveTheme.textPrimary)

                        TextField("Server URL", text: $api.serverURL)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .darkInput()

                        if !api.isConnected {
                            HStack(spacing: 10) {
                                TextField("Pairing code", text: $pairCode)
                                    .textInputAutocapitalization(.never)
                                    .darkInput()
                                Button {
                                    Task { await api.pair(withCode: pairCode) }
                                } label: {
                                    Text("Pair")
                                        .font(.caption.bold())
                                        .fixedSize()
                                        .padding(.horizontal, 16)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
                                        .foregroundColor(.black)
                                }
                                .buttonStyle(.plain)
                            }
                        } else {
                            HStack {
                                Text(api.statusText)
                                    .font(.caption.bold())
                                    .foregroundColor(VDriveTheme.textPrimary)
                                Spacer()
                                Button("Refresh") {
                                    Task { await api.fetchFiles() }
                                }
                                .font(.caption.bold())
                                .foregroundColor(VDriveTheme.textPrimary)
                                .buttonStyle(.plain)

                                Button("Unpair") {
                                    api.disconnect()
                                }
                                .font(.caption.bold())
                                .foregroundColor(VDriveTheme.textDim)
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }

                ForEach(api.serverFiles) { item in
                    GlassCard {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.name)
                                    .font(.subheadline.weight(.semibold))
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .lineLimit(1)
                                Text("\(Formatters.bytes(item.size)) • \(item.status)")
                                    .font(.caption)
                                    .foregroundColor(VDriveTheme.textDim)
                            }
                            Spacer()
                            if let urlStr = item.downloadUrl {
                                Button {
                                    dl.enqueueHTTPDownload(
                                        title: item.name,
                                        fileName: item.name,
                                        urlString: urlStr,
                                        headers: ["X-Key": api.pairingKey]
                                    )
                                } label: {
                                    Text("Download")
                                        .font(.caption.bold())
                                        .fixedSize()
                                        .padding(.horizontal, 12)
                                        .padding(.vertical, 7)
                                        .background(Capsule().fill(Color.white))
                                        .foregroundColor(.black)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }
                }
            }
            .padding()
        }
    }
}
