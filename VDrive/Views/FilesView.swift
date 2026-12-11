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
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text("Files")
                        .font(.title.bold())
                        .foregroundColor(VDriveTheme.textPrimary)
                    Spacer()
                    Button {
                        dl.refreshLocalFiles()
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .font(.body)
                            .foregroundColor(VDriveTheme.textPrimary)
                            .padding(8)
                    }
                    .buttonStyle(.plain)
                }

                GlassCard(padding: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(VDriveTheme.textDim)
                        TextField("Filter files...", text: $query)
                            .foregroundColor(VDriveTheme.textPrimary)
                    }
                }

                if filtered.isEmpty {
                    GlassCard {
                        Text("No files yet.")
                            .font(.subheadline)
                            .foregroundColor(VDriveTheme.textDim)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }

                ForEach(filtered) { file in
                    GlassCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(file.name)
                                .font(.subheadline.weight(.semibold))
                                .foregroundColor(VDriveTheme.textPrimary)
                                .lineLimit(2)

                            HStack(spacing: 10) {
                                Text(Formatters.bytes(file.sizeBytes))
                                    .font(.caption.monospacedDigit())
                                    .foregroundColor(VDriveTheme.textDim)

                                if file.isPartial {
                                    Text("Partial")
                                        .font(.caption2.bold())
                                        .fixedSize(horizontal: true, vertical: false)
                                        .padding(.horizontal, 8)
                                        .padding(.vertical, 3)
                                        .background(Capsule().fill(Color.white.opacity(0.14)))
                                        .foregroundColor(VDriveTheme.textPrimary)
                                }

                                Spacer()

                                if file.isVideo {
                                    Button {
                                        onPlay(PlayerLaunchItem(title: file.name, url: file.url, resumeKey: file.name))
                                    } label: {
                                        Label("Play", systemImage: "play.fill")
                                            .font(.caption.bold())
                                            .fixedSize()
                                            .padding(.horizontal, 12)
                                            .padding(.vertical, 6)
                                            .background(Capsule().fill(Color.white))
                                            .foregroundColor(.black)
                                    }
                                    .buttonStyle(.plain)
                                }

                                Button {
                                    dl.deleteLocalFile(file)
                                } label: {
                                    Image(systemName: "trash")
                                        .font(.subheadline)
                                        .foregroundColor(VDriveTheme.textDim)
                                        .padding(6)
                                }
                                .buttonStyle(.plain)

                                Menu {
                                    Button("Share") { shareURL = file.url }
                                    Button("Rename") {
                                        renameText = file.name
                                        renamingFile = file
                                    }
                                    Button("Delete", role: .destructive) { dl.deleteLocalFile(file) }
                                } label: {
                                    Image(systemName: "ellipsis")
                                        .font(.subheadline)
                                        .foregroundColor(VDriveTheme.textDim)
                                        .padding(6)
                                }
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
