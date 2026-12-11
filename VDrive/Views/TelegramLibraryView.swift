import SwiftUI

struct TelegramLibraryView: View {
    @ObservedObject var tg: TelegramService
    let onPlay: (PlayerLaunchItem) -> Void

    @State private var phoneInput = ""
    @State private var botTokenInput = ""
    @State private var loginWithBotToken = false
    @State private var codeInput = ""
    @State private var passwordInput = ""
    @State private var authError: String?
    @State private var botUsername = ""
    @State private var selectedChat: TgChatItem?
    @State private var chatFilter = ""
    @State private var searchQuery = ""

    var body: some View {
        NavigationView {
            ZStack {
                VDriveTheme.bg.ignoresSafeArea()
                Group {
                    switch tg.authStep {
                    case .ready:
                        if let chat = selectedChat {
                            chatFilesView(chat: chat)
                        } else {
                            chatsListView
                        }
                    default:
                        authView
                    }
                }
            }
            .navigationBarHidden(true)
        }
        .navigationViewStyle(.stack)
        .onAppear {
            tg.startIfNeeded()
        }
    }

    private var authView: some View {
        ScrollView {
            VStack(spacing: 14) {
                Text("Telegram")
                    .font(.title.bold())
                    .foregroundColor(VDriveTheme.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)

                GlassCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text(tg.statusMessage)
                            .font(.subheadline)
                            .foregroundColor(VDriveTheme.textDim)

                        switch tg.authStep {
                        case .loading:
                            ProgressView().tint(.white)
                        case .waitPhoneNumber:
                            Picker("Mode", selection: $loginWithBotToken) {
                                Text("Phone").tag(false)
                                Text("Bot Token").tag(true)
                            }
                            .pickerStyle(.segmented)

                            if loginWithBotToken {
                                TextField("123456789:ABCdef...", text: $botTokenInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .darkInput()
                                primaryButton("Connect Bot") {
                                    Task {
                                        do {
                                            authError = nil
                                            try await tg.sendBotToken(botTokenInput)
                                        } catch {
                                            authError = error.localizedDescription
                                        }
                                    }
                                }
                            } else {
                                TextField("+1 555 123 4567", text: $phoneInput)
                                    .keyboardType(.phonePad)
                                    .darkInput()
                                primaryButton("Send Code") {
                                    Task {
                                        do {
                                            authError = nil
                                            try await tg.sendPhoneNumber(phoneInput)
                                        } catch {
                                            authError = error.localizedDescription
                                        }
                                    }
                                }
                            }

                        case .waitCode:
                            TextField("5-digit code", text: $codeInput)
                                .keyboardType(.numberPad)
                                .darkInput()
                            HStack(spacing: 12) {
                                primaryButton("Verify") {
                                    Task {
                                        do {
                                            authError = nil
                                            try await tg.sendCode(codeInput)
                                        } catch {
                                            authError = error.localizedDescription
                                        }
                                    }
                                }
                                Button("Resend") {
                                    Task { try? await tg.resendCode() }
                                }
                                .font(.caption.bold())
                                .foregroundColor(VDriveTheme.textDim)
                                .buttonStyle(.plain)
                            }

                        case .waitPassword(let hint):
                            if !hint.isEmpty {
                                Text("Hint: \(hint)")
                                    .font(.caption)
                                    .foregroundColor(VDriveTheme.textDim)
                            }
                            SecureField("2FA Password", text: $passwordInput)
                                .darkInput()
                            primaryButton("Unlock") {
                                Task {
                                    do {
                                        authError = nil
                                        try await tg.sendPassword(passwordInput)
                                    } catch {
                                        authError = error.localizedDescription
                                    }
                                }
                            }

                        case .error(let msg):
                            Text(msg).foregroundColor(VDriveTheme.textDim)
                        default:
                            EmptyView()
                        }

                        if let authError {
                            Text(authError)
                                .font(.caption)
                                .foregroundColor(VDriveTheme.textDim)
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var chatsListView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Telegram")
                            .font(.title.bold())
                            .foregroundColor(VDriveTheme.textPrimary)
                        if !tg.meUsername.isEmpty {
                            Text(tg.meUsername)
                                .font(.caption)
                                .foregroundColor(VDriveTheme.textDim)
                        }
                    }
                    Spacer()
                    Button {
                        Task { await tg.loadChats() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(VDriveTheme.textPrimary)
                            .padding(6)
                    }
                    .buttonStyle(.plain)

                    Button("Log Out") {
                        Task { await tg.logOut() }
                    }
                    .font(.caption.bold())
                    .foregroundColor(VDriveTheme.textDim)
                    .buttonStyle(.plain)
                }

                if tg.isBotSession {
                    GlassCard {
                        Text("Bot Active — send any file to \(tg.meUsername.isEmpty ? "your bot" : tg.meUsername) to auto-download.")
                            .font(.caption)
                            .foregroundColor(VDriveTheme.textDim)
                    }

                    ForEach(tg.currentFiles) { item in
                        fileRowCard(item)
                    }
                } else {
                    // Compact monochrome Saved Messages + Bot row
                    GlassCard(padding: 12) {
                        VStack(spacing: 10) {
                            HStack {
                                Button {
                                    Task {
                                        if let chat = await tg.openSavedMessages() {
                                            selectedChat = chat
                                            await tg.loadMediaMessages(chatId: chat.id)
                                        }
                                    }
                                } label: {
                                    Label("Saved Messages", systemImage: "bookmark.fill")
                                        .font(.subheadline.bold())
                                        .foregroundColor(VDriveTheme.textPrimary)
                                }
                                .buttonStyle(.plain)
                                Spacer()
                                Toggle("", isOn: $tg.autoDownloadSavedMessages)
                                    .labelsHidden()
                                    .tint(.white)
                            }

                            Divider().background(VDriveTheme.border)

                            HStack(spacing: 8) {
                                TextField("Bot @username...", text: $botUsername)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .darkInput()

                                Button {
                                    Task {
                                        if let chat = await tg.connectBot(username: botUsername) {
                                            selectedChat = chat
                                            await tg.loadMediaMessages(chatId: chat.id)
                                        }
                                    }
                                } label: {
                                    Text("Open")
                                        .font(.caption.bold())
                                        .fixedSize()
                                        .padding(.horizontal, 14)
                                        .padding(.vertical, 10)
                                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
                                        .foregroundColor(.black)
                                }
                                .buttonStyle(.plain)
                            }
                        }
                    }

                    GlassCard(padding: 10) {
                        HStack(spacing: 8) {
                            Image(systemName: "magnifyingglass")
                                .foregroundColor(VDriveTheme.textDim)
                            TextField("Filter chats...", text: $chatFilter)
                                .foregroundColor(VDriveTheme.textPrimary)
                        }
                    }

                    if tg.isLoadingChats {
                        ProgressView().tint(.white)
                            .frame(maxWidth: .infinity)
                    }

                    ForEach(filteredChats) { chat in
                        Button {
                            selectedChat = chat
                            searchQuery = ""
                            Task { await tg.loadMediaMessages(chatId: chat.id) }
                        } label: {
                            GlassCard {
                                HStack(spacing: 12) {
                                    Image(systemName: chat.isChannel ? "megaphone.fill" : "person.crop.circle.fill")
                                        .font(.title3)
                                        .foregroundColor(VDriveTheme.textDim)
                                        .frame(width: 28)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(chat.title)
                                            .font(.subheadline.weight(.semibold))
                                            .foregroundColor(VDriveTheme.textPrimary)
                                            .lineLimit(1)
                                        Text(chat.lastMessagePreview)
                                            .font(.caption)
                                            .foregroundColor(VDriveTheme.textDim)
                                            .lineLimit(1)
                                    }
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                        .font(.caption)
                                        .foregroundColor(VDriveTheme.textDim)
                                }
                            }
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
            .padding()
        }
    }

    private var filteredChats: [TgChatItem] {
        let q = chatFilter.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        if q.isEmpty { return tg.chats }
        return tg.chats.filter { $0.title.lowercased().contains(q) }
    }

    private func chatFilesView(chat: TgChatItem) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 12) {
                HStack {
                    Button {
                        selectedChat = nil
                    } label: {
                        Label("Chats", systemImage: "chevron.left")
                            .font(.subheadline.bold())
                            .foregroundColor(VDriveTheme.textPrimary)
                    }
                    .buttonStyle(.plain)
                    Spacer()
                    Text(chat.title)
                        .font(.subheadline.bold())
                        .foregroundColor(VDriveTheme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                }

                GlassCard(padding: 10) {
                    HStack(spacing: 8) {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(VDriveTheme.textDim)
                        TextField("Search files...", text: $searchQuery)
                            .foregroundColor(VDriveTheme.textPrimary)
                            .onSubmit {
                                Task { await tg.loadMediaMessages(chatId: chat.id, query: searchQuery) }
                            }
                        Button("Go") {
                            Task { await tg.loadMediaMessages(chatId: chat.id, query: searchQuery) }
                        }
                        .font(.caption.bold())
                        .foregroundColor(VDriveTheme.textPrimary)
                        .buttonStyle(.plain)
                    }
                }

                if tg.isLoadingFiles {
                    ProgressView().tint(.white)
                        .frame(maxWidth: .infinity)
                }

                ForEach(tg.currentFiles) { item in
                    fileRowCard(item)
                }
            }
            .padding()
        }
    }

    private func fileRowCard(_ item: TgFileItem) -> some View {
        GlassCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(item.fileName)
                    .font(.subheadline.weight(.semibold))
                    .foregroundColor(VDriveTheme.textPrimary)
                    .lineLimit(2)

                HStack {
                    Text(Formatters.bytes(item.totalBytes))
                        .font(.caption.monospacedDigit())
                        .foregroundColor(VDriveTheme.textDim)
                    if item.durationSec > 0 {
                        Text("• \(Formatters.duration(item.durationSec))")
                            .font(.caption.monospacedDigit())
                            .foregroundColor(VDriveTheme.textDim)
                    }
                    Spacer()
                    if item.isDownloading {
                        let spd = tg.fileSpeeds[item.fileId] ?? 0
                        let rem = max(0, item.totalBytes - item.downloadedBytes)
                        Text("\(Formatters.speed(spd)) • \(Formatters.eta(remainingBytes: rem, speedBytesPerSec: spd))")
                            .font(.caption.monospacedDigit().bold())
                            .foregroundColor(VDriveTheme.textPrimary)
                    }
                }

                if item.isDownloading || (item.downloadedBytes > 0 && !item.isCompleted) {
                    ProgressView(value: item.progress)
                        .tint(.white)
                }

                HStack(spacing: 10) {
                    Button {
                        if item.isCompleted, let path = item.localPath {
                            let url = URL(fileURLWithPath: path)
                            onPlay(PlayerLaunchItem(title: item.fileName, url: url, resumeKey: "tg_\(item.fileId)"))
                        } else {
                            tg.startFastDownload(item: item)
                            if let url = LocalStreamServer.shared.streamURL(forTgFileId: item.fileId, fileName: item.fileName) {
                                onPlay(PlayerLaunchItem(title: item.fileName, url: url, resumeKey: "tg_\(item.fileId)"))
                            }
                        }
                    } label: {
                        Label(item.isCompleted ? "Play" : "Stream", systemImage: "play.fill")
                            .font(.caption.bold())
                            .fixedSize()
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(Color.white))
                            .foregroundColor(.black)
                    }
                    .buttonStyle(.plain)

                    if item.isDownloading {
                        Spacer()
                        Button {
                            tg.cancelDownload(fileId: item.fileId)
                        } label: {
                            Text("Cancel")
                                .font(.caption.bold())
                                .foregroundColor(VDriveTheme.textDim)
                                .padding(.horizontal, 10)
                                .padding(.vertical, 6)
                                .background(Capsule().stroke(VDriveTheme.border, lineWidth: 0.8))
                        }
                        .buttonStyle(.plain)
                    } else if !item.isCompleted {
                        Button {
                            tg.startFastDownload(item: item)
                        } label: {
                            Label("Download", systemImage: "arrow.down")
                                .font(.caption.bold())
                                .fixedSize()
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().stroke(VDriveTheme.border, lineWidth: 0.8))
                                .foregroundColor(VDriveTheme.textPrimary)
                        }
                        .buttonStyle(.plain)
                    } else {
                        Spacer()
                        Text("Saved")
                            .font(.caption.bold())
                            .foregroundColor(VDriveTheme.textDim)
                    }
                }
            }
        }
    }

    private func primaryButton(_ title: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.bold())
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(Color.white))
                .foregroundColor(.black)
        }
        .buttonStyle(.plain)
    }
}
