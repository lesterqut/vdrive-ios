import MediaPlayer
import SwiftUI
import UniformTypeIdentifiers

struct PlayerScreen: View {
    let item: PlayerLaunchItem
    @Environment(\.dismiss) private var dismiss
    @StateObject private var player = VLCPlayerController()

    @State private var showControls = true
    @State private var isLocked = false
    @State private var showTracksSheet = false
    @State private var showSubPicker = false
    @State private var gestureHUD: String?
    @State private var dragStartBrightness: CGFloat = UIScreen.main.brightness
    @State private var dragStartSeekMs: Int32 = 0
    @State private var isDraggingSeek = false
    @State private var sliderValue: Double = 0

    private let speeds: [Float] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VLCVideoSurface(controller: player)
                .ignoresSafeArea()

            // Gesture overlay (MX Player style: left brightness, right volume, horizontal seek, double tap +-10s)
            GeometryReader { geo in
                HStack(spacing: 0) {
                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: geo.size.width * 0.35)
                        .onTapGesture(count: 2) {
                            guard !isLocked else { return }
                            player.seek(bySeconds: -10)
                            flashHUD("-10s")
                        }
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showControls.toggle()
                            }
                        }

                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: geo.size.width * 0.30)
                        .onTapGesture(count: 2) {
                            guard !isLocked else { return }
                            player.togglePlayPause()
                        }
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showControls.toggle()
                            }
                        }

                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: geo.size.width * 0.35)
                        .onTapGesture(count: 2) {
                            guard !isLocked else { return }
                            player.seek(bySeconds: 10)
                            flashHUD("+10s")
                        }
                        .onTapGesture {
                            withAnimation(.easeInOut(duration: 0.2)) {
                                showControls.toggle()
                            }
                        }
                }
                .gesture(
                        DragGesture(minimumDistance: 14)
                            .onChanged { value in
                                guard !isLocked else { return }
                                let dx = value.translation.width
                                let dy = value.translation.height
                                if abs(dx) > abs(dy) {
                                    if !isDraggingSeek {
                                        isDraggingSeek = true
                                        dragStartSeekMs = player.currentTimeMs
                                    }
                                    let deltaSec = Int32(dx / 4.0)
                                    let target = max(0, min(player.totalTimeMs, dragStartSeekMs + deltaSec * 1000))
                                    sliderValue = Double(target)
                                    let sign = deltaSec >= 0 ? "+" : "-"
                                    gestureHUD = "\(Formatters.duration(Int(target / 1000))) (\(sign)\(abs(deltaSec))s)"
                                } else if value.startLocation.x < geo.size.width * 0.5 {
                                    let delta = -dy / geo.size.height
                                    let next = max(0.05, min(1.0, dragStartBrightness + delta))
                                    UIScreen.main.brightness = next
                                    gestureHUD = "Brightness \(Int(next * 100))%"
                                } else {
                                    let pct = max(0, min(100, Int((1.0 - value.location.y / geo.size.height) * 100)))
                                    player.mediaPlayer.audio?.volume = Int32(pct * 2)
                                    gestureHUD = "Volume \(pct)%"
                                }
                            }
                            .onEnded { value in
                                if isDraggingSeek {
                                    let deltaSec = Int32(value.translation.width / 4.0)
                                    let target = max(0, min(player.totalTimeMs, dragStartSeekMs + deltaSec * 1000))
                                    player.seek(toMs: target)
                                    isDraggingSeek = false
                                }
                                dragStartBrightness = UIScreen.main.brightness
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) {
                                    gestureHUD = nil
                                }
                            }
                    )
            }

            if player.isBuffering {
                ProgressView()
                    .scaleEffect(1.4)
                    .tint(.white)
            }

            if let hud = gestureHUD {
                Text(hud)
                    .font(.system(size: 18, weight: .bold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 18)
                    .padding(.vertical, 10)
                    .background(Capsule().fill(Color.black.opacity(0.75)))
            }

            if showControls {
                controlsOverlay
            }
        }
        .statusBarHidden(true)
        .onAppear {
            dragStartBrightness = UIScreen.main.brightness
            player.load(url: item.url, resumeKey: item.resumeKey)
        }
        .onDisappear {
            player.stopAndSave()
        }
        .onChange(of: player.currentTimeMs) { ms in
            if !isDraggingSeek {
                sliderValue = Double(ms)
            }
        }
        .sheet(isPresented: $showTracksSheet) {
            tracksSheet
        }
        .fileImporter(isPresented: $showSubPicker, allowedContentTypes: [.data, .text]) { result in
            if case .success(let url) = result {
                _ = url.startAccessingSecurityScopedResource()
                player.addExternalSubtitle(url: url)
            }
        }
    }

    private var controlsOverlay: some View {
        VStack {
            // Top bar
            HStack(spacing: 14) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(10)
                        .background(Circle().fill(Color.black.opacity(0.5)))
                }

                if !isLocked {
                    Text(item.title)
                        .font(.headline)
                        .foregroundColor(.white)
                        .lineLimit(1)
                }

                Spacer()

                if !isLocked {
                    Button {
                        showTracksSheet = true
                    } label: {
                        Image(systemName: "captions.bubble")
                            .font(.title3)
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Circle().fill(Color.black.opacity(0.5)))
                    }
                }

                Button {
                    isLocked.toggle()
                } label: {
                    Image(systemName: isLocked ? "lock.fill" : "lock.open")
                        .font(.title3)
                        .foregroundColor(isLocked ? VDriveTheme.accent : .white)
                        .padding(10)
                        .background(Circle().fill(Color.black.opacity(0.5)))
                }
            }
            .padding()

            Spacer()

            if !isLocked {
                // Center play/pause & +-10s
                HStack(spacing: 42) {
                    Button {
                        player.seek(bySeconds: -10)
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 32))
                            .foregroundColor(.white)
                    }

                    Button {
                        player.togglePlayPause()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 64))
                            .foregroundColor(.white)
                    }

                    Button {
                        player.seek(bySeconds: 10)
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 32))
                            .foregroundColor(.white)
                    }
                }

                Spacer()

                // Bottom seek + MX/VLC action pills
                VStack(spacing: 10) {
                    HStack {
                        Text(Formatters.duration(Int(sliderValue / 1000)))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white)

                        Slider(
                            value: $sliderValue,
                            in: 0...max(1, Double(player.totalTimeMs)),
                            onEditingChanged: { editing in
                                isDraggingSeek = editing
                                if !editing {
                                    player.seek(toMs: Int32(sliderValue))
                                }
                            }
                        )
                        .tint(VDriveTheme.accent)

                        Text(Formatters.duration(Int(player.totalTimeMs / 1000)))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white)
                    }

                    HStack(spacing: 12) {
                        Menu {
                            ForEach(speeds, id: \.self) { sp in
                                Button("\(String(format: "%.2gx", sp))") {
                                    player.setRate(sp)
                                }
                            }
                        } label: {
                            pillLabel("\(String(format: "%.2gx", player.playbackRate))")
                        }

                        Button {
                            player.cycleAspectMode()
                        } label: {
                            pillLabel(player.aspectMode.rawValue)
                        }

                        Button {
                            toggleABLoop()
                        } label: {
                            let label: String = {
                                if player.abLoopA == nil { return "A-B" }
                                if player.abLoopB == nil { return "Set B" }
                                return "A-B On"
                            }()
                            pillLabel(label)
                        }

                        Spacer()
                    }
                }
                .padding()
                .background(
                    LinearGradient(colors: [.clear, .black.opacity(0.8)], startPoint: .top, endPoint: .bottom)
                )
            }
        }
    }

    private func pillLabel(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundColor(.white)
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            .background(Capsule().fill(Color.white.opacity(0.18)))
    }

    private func toggleABLoop() {
        if player.abLoopA == nil {
            player.abLoopA = player.currentTimeMs
            flashHUD("Loop A set")
        } else if player.abLoopB == nil {
            player.abLoopB = player.currentTimeMs
            flashHUD("Loop A-B active")
        } else {
            player.abLoopA = nil
            player.abLoopB = nil
            flashHUD("Loop cleared")
        }
    }

    private func flashHUD(_ text: String) {
        gestureHUD = text
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) {
            if gestureHUD == text {
                gestureHUD = nil
            }
        }
    }

    private var tracksSheet: some View {
        NavigationView {
            List {
                Section("Audio Tracks") {
                    ForEach(player.audioTracks, id: \.id) { track in
                        Button {
                            player.selectAudioTrack(track.id)
                        } label: {
                            HStack {
                                Text(track.name)
                                Spacer()
                                if track.id == player.selectedAudioTrackId {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(VDriveTheme.accent)
                                }
                            }
                        }
                    }
                }
                Section("Subtitle Tracks") {
                    ForEach(player.subtitleTracks, id: \.id) { track in
                        Button {
                            player.selectSubtitleTrack(track.id)
                        } label: {
                            HStack {
                                Text(track.name)
                                Spacer()
                                if track.id == player.selectedSubtitleTrackId {
                                    Image(systemName: "checkmark")
                                        .foregroundColor(VDriveTheme.accent)
                                }
                            }
                        }
                    }
                    Button("Load External Subtitle (.srt / .ass)") {
                        showTracksSheet = false
                        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) {
                            showSubPicker = true
                        }
                    }
                }
            }
            .navigationTitle("Audio & Subtitles")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { showTracksSheet = false }
                }
            }
        }
        .preferredColorScheme(.dark)
    }
}
