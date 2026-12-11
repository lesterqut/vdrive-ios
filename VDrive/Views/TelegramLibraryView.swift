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
            VStack(spacing: 16) {
                Text("Telegram Library")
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
                            ProgressView().tint(VDriveTheme.accent)
                        case .waitPhoneNumber:
                            Picker("Login Mode", selection: $loginWithBotToken) {
                                Text("Phone").tag(false)
                                Text("Bot Token").tag(true)
                            }
                            .pickerStyle(.segmented)

                            if loginWithBotToken {
                                Text("Paste your @BotFather token. Any file sent to this bot will auto-download superfast.")
                                    .font(.caption)
                                    .foregroundColor(VDriveTheme.textDim)
                                TextField("123456789:ABCdef...", text: $botTokenInput)
                                    .textInputAutocapitalization(.never)
                                    .autocorrectionDisabled()
                                    .darkInput()
                                Button("Connect Bot") {
                                    Task {
                                        do {
                                            authError = nil
                                            try await tg.sendBotToken(botTokenInput)
                                        } catch {
                                            authError = error.localizedDescription
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(VDriveTheme.accent)
                            } else {
                                TextField("+1 555 123 4567", text: $phoneInput)
                                    .keyboardType(.phonePad)
                                    .darkInput()
                                Button("Send Code") {
                                    Task {
                                        do {
                                            authError = nil
                                            try await tg.sendPhoneNumber(phoneInput)
                                        } catch {
                                            authError = error.localizedDescription
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(VDriveTheme.accent)
                            }

                        case .waitCode:
                            TextField("5-digit code", text: $codeInput)
                                .keyboardType(.numberPad)
                                .darkInput()
                            HStack {
                                Button("Verify") {
                                    Task {
                                        do {
                                            authError = nil
                                            try await tg.sendCode(codeInput)
                                        } catch {
                                            authError = error.localizedDescription
                                        }
                                    }
                                }
                                .buttonStyle(.borderedProminent)
                                .tint(VDriveTheme.accent)

                                Button("Resend") {
                                    Task { try? await tg.resendCode() }
                                }
                                .foregroundColor(VDriveTheme.textDim)
                            }

                        case .waitPassword(let hint):
                            if !hint.isEmpty {
                                Text("Hint: \(hint)")
                                    .font(.caption)
                                    .foregroundColor(VDriveTheme.textDim)
                            }
                            SecureField("2FA Password", text: $passwordInput)
                                .darkInput()
                            Button("Unlock") {
                                Task {
                                    do {
                                        authError = nil
                                        try await tg.sendPassword(passwordInput)
                                    } catch {
                                        authError = error.localizedDescription
                                    }
                                }
                            }
                            .buttonStyle(.borderedProminent)
                            .tint(VDriveTheme.accent)

                        case .error(let msg):
                            Text(msg).foregroundColor(VDriveTheme.danger)
                        default:
                            EmptyView()
                        }

                        if let authError {
                            Text(authError)
                                .font(.caption)
                                .foregroundColor(VDriveTheme.danger)
                        }
                    }
                }
            }
            .padding()
        }
    }

    private var chatsListView: some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 10) {
                HStack {
                    VStack(alignment: .leading) {
                        Text("Telegram")
                            .font(.largeTitle.bold())
                            .foregroundColor(VDriveTheme.textPrimary)
                        if !tg.meUsername.isEmpty {
                            Text(tg.meUsername)
                                .font(.caption)
                                .foregroundColor(VDriveTheme.accent)
                        }
                    }
                    Spacer()
                    Button {
                        Task { await tg.loadChats() }
                    } label: {
                        Image(systemName: "arrow.clockwise")
                            .foregroundColor(VDriveTheme.accent)
                    }
                    Button("Log Out") {
                        Task { await tg.logOut() }
                    }
                    .font(.caption)
                    .foregroundColor(VDriveTheme.danger)
                }

                if tg.isBotSession {
                    GlassCard {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Bot Live Receiver Active")
                                .font(.headline)
                                .foregroundColor(VDriveTheme.success)
                            Text("Send any video or file to \(tg.meUsername.isEmpty ? "your bot" : tg.meUsername) in Telegram. It will automatically download here and appear in Live & Files.")
                                .font(.caption)
                                .foregroundColor(VDriveTheme.textDim)
                        }
                    }

                    ForEach(tg.currentFiles) { item in
                        fileRowCard(item)
                    }
                } else {
                    // Saved Messages Auto-Download (No Bot Needed)
                    GlassCard(padding: 12) {
                        VStack(alignment: .leading, spacing: 8) {
                            HStack {
                                Label("Saved Messages Auto-Download", systemImage: "bookmark.fill")
                                    .font(.subheadline.bold())
                                    .foregroundColor(VDriveTheme.accent)
                                Spacer()
                                Toggle("", isOn: $tg.autoDownloadSavedMessages)
                                    .labelsHidden()
                                    .tint(VDriveTheme.accent)
                            }
                            Text("Forward or send any file/movie to Saved Messages in Telegram—VDrive downloads it superfast automatically (no bot needed).")
                                .font(.caption2)
                                .foregroundColor(VDriveTheme.textDim)
                            Button {
                                Task {
                                    if let chat = await tg.openSavedMessages() {
                                        selectedChat = chat
                                        await tg.loadMediaMessages(chatId: chat.id)
                                    }
                                }
                            } label: {
                                Label("Open Saved Messages", systemImage: "arrow.right.circle.fill")
                                    .font(.caption.bold())
                                    .foregroundColor(VDriveTheme.accent)
                            }
                        }
                    }

                    // Connect Bot & Auto-Download
                GlassCard(padding: 12) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack {
                            Text("Connected Bot Auto-Download")
                                .font(.subheadline.bold())
                                .foregroundColor(VDriveTheme.textPrimary)
                            Spacer()
                            Toggle("", isOn: $tg.autoDownloadFromBot)
                                .labelsHidden()
                                .tint(VDriveTheme.accent)
                        }
                        HStack {
                            TextField("Bot @username (e.g. @vdrivebot)", text: $botUsername)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .foregroundColor(VDriveTheme.textPrimary)
                            Button("Connect") {
                                Task {
                                    if let chat = await tg.connectBot(username: botUsername) {
                                        selectedChat = chat
                                        await tg.loadMediaMessages(chatId: chat.id)
                                    }
                                }
                            }
                            .font(.caption.bold())
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(VDriveTheme.accent))
                            .foregroundColor(.black)
                        }
                        if !tg.connectedBotUsername.isEmpty {
                            Text("Watching \(tg.connectedBotUsername) — send a file to this bot in Telegram to auto-download.")
                                .font(.caption2)
                                .foregroundColor(VDriveTheme.success)
                        }
                    }
                }

                GlassCard(padding: 8) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(VDriveTheme.textDim)
                        TextField("Filter chats...", text: $chatFilter)
                            .foregroundColor(VDriveTheme.textPrimary)
                    }
                }

                if tg.isLoadingChats {
                    ProgressView().tint(VDriveTheme.accent)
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
                                Image(systemName: chat.isBot ? "cpu" : (chat.isChannel ? "megaphone.fill" : "person.crop.circle.fill"))
                                    .font(.title2)
                                    .foregroundColor(chat.isBot ? VDriveTheme.accentWarm : VDriveTheme.accent)
                                    .frame(width: 34)
                                VStack(alignment: .leading, spacing: 3) {
                                    Text(chat.title)
                                        .font(.headline)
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
            LazyVStack(alignment: .leading, spacing: 10) {
                HStack {
                    Button {
                        selectedChat = nil
                    } label: {
                        Label("Chats", systemImage: "chevron.left")
                            .foregroundColor(VDriveTheme.accent)
                    }
                    Spacer()
                    Text(chat.title)
                        .font(.headline)
                        .foregroundColor(VDriveTheme.textPrimary)
                        .lineLimit(1)
                    Spacer()
                }

                GlassCard(padding: 10) {
                    HStack {
                        Image(systemName: "magnifyingglass")
                            .foregroundColor(VDriveTheme.textDim)
                        TextField("Search movies or files...", text: $searchQuery)
                            .foregroundColor(VDriveTheme.textPrimary)
                            .onSubmit {
                                Task { await tg.loadMediaMessages(chatId: chat.id, query: searchQuery) }
                            }
                        Button("Search") {
                            Task { await tg.loadMediaMessages(chatId: chat.id, query: searchQuery) }
                        }
                        .font(.caption.bold())
                        .foregroundColor(VDriveTheme.accent)
                    }
                }

                if tg.isLoadingFiles {
                    ProgressView().tint(VDriveTheme.accent)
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
            VStack(alignment: .leading, spacing: 8) {
                Text(item.fileName)
                    .font(.headline)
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
                        Text(Formatters.speed(tg.fileSpeeds[item.fileId] ?? 0))
                            .font(.caption.monospacedDigit().bold())
                            .foregroundColor(VDriveTheme.success)
                    }
                }

                if item.isDownloading || (item.downloadedBytes > 0 && !item.isCompleted) {
                    ProgressView(value: item.progress)
                        .tint(VDriveTheme.accent)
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
                            .padding(.horizontal, 12)
                            .padding(.vertical, 6)
                            .background(Capsule().fill(VDriveTheme.accent))
                            .foregroundColor(.black)
                    }

                    if item.isDownloading {
                        Button("Cancel") {
                            tg.cancelDownload(fileId: item.fileId)
                        }
                        .font(.caption.bold())
                        .foregroundColor(VDriveTheme.danger)
                    } else if !item.isCompleted {
                        Button {
                            tg.startFastDownload(item: item)
                        } label: {
                            Label("Fast Download", systemImage: "arrow.down.circle.fill")
                                .font(.caption.bold())
                                .padding(.horizontal, 12)
                                .padding(.vertical, 6)
                                .background(Capsule().fill(Color.white.opacity(0.14)))
                                .foregroundColor(VDriveTheme.textPrimary)
                        }
                    } else {
                        Label("Saved", systemImage: "checkmark.circle.fill")
                            .font(.caption.bold())
                            .foregroundColor(VDriveTheme.success)
                    }
                }
            }
        }
    }
}
