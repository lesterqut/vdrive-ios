import SwiftUI

struct FilesView: View {
    @ObservedObject var dl: FastDownloadManager
    let onPlay: (PlayerLaunchItem) -> Void

    @State private var query = ""
    @State private var renamingFile: LocalMediaFile?
    @State private var renameText = ""
    @State private var shareURL: URL?

    private var filtered: [LocalMediaFile] {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return dl.localFiles }
        return dl.localFiles.filter { $0.name.lowercased().contains(q) }
    }

    var body: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text("Files")
                        .font(.largeTitle.bold())
                        .foregroundColor(VDriveTheme.textPrimary)
                    Spacer()
                    Button {
                        dl.refreshLocalFiles()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(VDriveTheme.accent)
                    }
                }

                GlassCard(padding: 10) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(VDriveTheme.textDim)
                        TextField("Filter local files...", text: $query)
                            .foregroundColor(VDriveTheme.textPrimary)
                    }
                }

                if filtered.isEmpty {
                    GlassCard {
                        Text("No downloaded files yet. Files downloaded from Telegram or Drive appear here and in the iOS Files app under VDrive.")
                            .font(.subheadline)
                            .foregroundColor(VDriveTheme.textDim)
                    }
                }

                ForEach(filtered) { file in
                    GlassCard {
                        HStack(spacing: 12) {
                            Image(systemName: file.isVideo ? "film.fill" : "doc.fill")
                                .font(.title2)
                                .foregroundColor(VDriveTheme.accent)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(file.name)
                                    .font(.headline)
                                    .foregroundColor(VDriveTheme.textPrimary)
                                    .lineLimit(1)
                                HStack(spacing: 6) {
                                    Text(Formatters.bytes(file.sizeBytes))
                                        .font(.caption.monospacedDigit())
                                        .foregroundColor(VDriveTheme.textDim)
                                    if file.isPartial {
                                        Text("Partial")
                                            .font(.caption2.bold())
                                            .padding(.horizontal, 6)
                                            .padding(.vertical, 2)
                                            .background(Capsule().fill(VDriveTheme.accentWarm.opacity(0.22)))
                                            .foregroundColor(VDriveTheme.accentWarm)
                                    }
                                }
                            }
                            Spacer()

                            if file.isVideo {
                                Button {
                                    onPlay(PlayerLaunchItem(title: file.name, url: file.url, resumeKey: file.name))
                                } label: {
                                    Image(systemName: "play.circle.fill")
                                        .font(.title2)
                                        .foregroundColor(VDriveTheme.accent)
                                }
                            }

                            Button {
                                dl.deleteLocalFile(file)
                            } label: {
                                Image(systemName: "trash")
                                    .font(.body)
                                    .foregroundColor(VDriveTheme.danger)
                            }
                            .padding(.horizontal, 4)

                            Menu {
                                Button("Share / Export") {
                                    shareURL = file.url
                                }
                                Button("Rename") {
                                    renameText = file.name
                                    renamingFile = file
                                }
                                Button("Delete", role: .destructive) {
                                    dl.deleteLocalFile(file)
                                }
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .font(.title3)
                                    .foregroundColor(VDriveTheme.textDim)
                            }
                        }
                    }
                }
            }
            .padding()
        }
        .onAppear { dl.refreshLocalFiles() }
        .alert("Rename File", isPresented: Binding(get: { renamingFile != nil }, set: { if !$0 { renamingFile = nil } })) {
            TextField("File name", text: $renameText)
            Button("Save") {
                if let f = renamingFile {
                    dl.renameLocalFile(f, to: renameText)
                }
                renamingFile = nil
            }
            Button("Cancel", role: .cancel) { renamingFile = nil }
        }
        .sheet(isPresented: Binding(get: { shareURL != nil }, set: { if !$0 { shareURL = nil } })) {
            if let shareURL {
                ShareSheet(items: [shareURL])
            }
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}
