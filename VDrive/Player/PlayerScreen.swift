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
    @State private var dragStartVolume: Float = SystemVolumeHelper.shared.currentVolume
    @State private var dragStartSeekMs: Int32 = 0
    @State private var isDraggingSeek = false
    @State private var dragMode: DragMode = .none
    @State private var sliderValue: Double = 0
    @State private var hideTask: Task<Void, Never>?

    private enum DragMode {
        case none, seek, brightness, volume
    }

    private let speeds: [Float] = [0.25, 0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0, 3.0]

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()

            VLCVideoSurface(controller: player)
                .ignoresSafeArea()

            // Gesture layer behind controls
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
                        .onTapGesture { toggleControls() }

                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: geo.size.width * 0.30)
                        .onTapGesture(count: 2) {
                            guard !isLocked else { return }
                            player.togglePlayPause()
                            scheduleAutoHide()
                        }
                        .onTapGesture { toggleControls() }

                    Color.clear
                        .contentShape(Rectangle())
                        .frame(width: geo.size.width * 0.35)
                        .onTapGesture(count: 2) {
                            guard !isLocked else { return }
                            player.seek(bySeconds: 10)
                            flashHUD("+10s")
                        }
                        .onTapGesture { toggleControls() }
                }
                .gesture(
                    DragGesture(minimumDistance: 16)
                        .onChanged { value in
                            guard !isLocked else { return }
                            if dragMode == .none {
                                let dx = abs(value.translation.width)
                                let dy = abs(value.translation.height)
                                if dx > dy {
                                    dragMode = .seek
                                    isDraggingSeek = true
                                    dragStartSeekMs = player.currentTimeMs
                                } else if value.startLocation.x < geo.size.width * 0.5 {
                                    dragMode = .brightness
                                    dragStartBrightness = UIScreen.main.brightness
                                } else {
                                    dragMode = .volume
                                    dragStartVolume = SystemVolumeHelper.shared.currentVolume
                                }
                            }

                            switch dragMode {
                            case .seek:
                                let deltaSec = Int32(value.translation.width / 3.5)
                                let target = max(0, min(player.totalTimeMs, dragStartSeekMs + deltaSec * 1000))
                                sliderValue = Double(target)
                                let sign = deltaSec >= 0 ? "+" : "-"
                                gestureHUD = "\(Formatters.duration(Int(target / 1000))) (\(sign)\(abs(deltaSec))s)"
                            case .brightness:
                                let delta = -value.translation.height / 220.0
                                let next = max(0.05, min(1.0, dragStartBrightness + delta))
                                UIScreen.main.brightness = next
                                gestureHUD = "Brightness \(Int(next * 100))%"
                            case .volume:
                                let delta = Float(-value.translation.height / 220.0)
                                let next = max(0, min(1, dragStartVolume + delta))
                                SystemVolumeHelper.shared.setVolume(next)
                                gestureHUD = "Volume \(Int(next * 100))%"
                            case .none:
                                break
                            }
                        }
                        .onEnded { value in
                            if dragMode == .seek {
                                let deltaSec = Int32(value.translation.width / 3.5)
                                let target = max(0, min(player.totalTimeMs, dragStartSeekMs + deltaSec * 1000))
                                player.seek(toMs: target)
                                isDraggingSeek = false
                            }
                            dragMode = .none
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                gestureHUD = nil
                            }
                        }
                )
            }

            if player.isBuffering {
                ProgressView()
                    .scaleEffect(1.3)
                    .tint(.white)
            }

            if let hud = gestureHUD {
                Text(hud)
                    .font(.system(size: 16, weight: .semibold, design: .rounded))
                    .foregroundColor(.white)
                    .padding(.horizontal, 16)
                    .padding(.vertical, 8)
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
            scheduleAutoHide()
        }
        .onDisappear {
            hideTask?.cancel()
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

    private func toggleControls() {
        showControls.toggle()
        if showControls {
            scheduleAutoHide()
        } else {
            hideTask?.cancel()
        }
    }

    private func scheduleAutoHide() {
        hideTask?.cancel()
        hideTask = Task {
            try? await Task.sleep(nanoseconds: 3_500_000_000)
            if !Task.isCancelled && !isDraggingSeek && !isLocked && player.isPlaying {
                await MainActor.run {
                    showControls = false
                }
            }
        }
    }

    private var controlsOverlay: some View {
        VStack(spacing: 0) {
            HStack(spacing: 12) {
                Button {
                    dismiss()
                } label: {
                    Image(systemName: "chevron.left")
                        .font(.title3.weight(.semibold))
                        .foregroundColor(.white)
                        .padding(10)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                }

                if !isLocked {
                    Text(item.title)
                        .font(.subheadline.weight(.semibold))
                        .foregroundColor(.white)
                        .lineLimit(1)
                }

                Spacer()

                if !isLocked {
                    Button {
                        showTracksSheet = true
                    } label: {
                        Image(systemName: "captions.bubble")
                            .font(.body)
                            .foregroundColor(.white)
                            .padding(10)
                            .background(Circle().fill(Color.black.opacity(0.55)))
                    }
                }

                Button {
                    isLocked.toggle()
                    scheduleAutoHide()
                } label: {
                    Image(systemName: isLocked ? "lock.fill" : "lock.open")
                        .font(.body)
                        .foregroundColor(isLocked ? VDriveTheme.accent : .white)
                        .padding(10)
                        .background(Circle().fill(Color.black.opacity(0.55)))
                }
            }
            .padding(.horizontal)
            .padding(.top, 12)

            Spacer()

            if !isLocked {
                HStack(spacing: 44) {
                    Button {
                        player.seek(bySeconds: -10)
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: "gobackward.10")
                            .font(.system(size: 30))
                            .foregroundColor(.white)
                    }

                    Button {
                        player.togglePlayPause()
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: player.isPlaying ? "pause.circle.fill" : "play.circle.fill")
                            .font(.system(size: 58))
                            .foregroundColor(.white)
                    }

                    Button {
                        player.seek(bySeconds: 10)
                        scheduleAutoHide()
                    } label: {
                        Image(systemName: "goforward.10")
                            .font(.system(size: 30))
                            .foregroundColor(.white)
                    }
                }

                Spacer()

                VStack(spacing: 8) {
                    HStack(spacing: 10) {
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
                                    scheduleAutoHide()
                                }
                            }
                        )
                        .tint(VDriveTheme.accent)

                        Text(Formatters.duration(Int(player.totalTimeMs / 1000)))
                            .font(.caption.monospacedDigit())
                            .foregroundColor(.white)
                    }

                    HStack(spacing: 10) {
                        Menu {
                            ForEach(speeds, id: \.self) { sp in
                                Button("\(String(format: "%.2gx", sp))") {
                                    player.setRate(sp)
                                    scheduleAutoHide()
                                }
                            }
                        } label: {
                            pillLabel("\(String(format: "%.2gx", player.playbackRate))")
                        }

                        Button {
                            player.cycleAspectMode()
                            scheduleAutoHide()
                        } label: {
                            pillLabel(player.aspectMode.rawValue)
                        }

                        Button {
                            toggleABLoop()
                            scheduleAutoHide()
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
                .padding(.horizontal)
                .padding(.bottom, 14)
                .padding(.top, 10)
                .background(Color.black.opacity(0.65))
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
