import AVFoundation
import MediaPlayer
import MobileVLCKit
import SwiftUI

enum PlayerAspectMode: String, CaseIterable {
    case fit = "Fit"
    case fill = "Fill"
    case ratio16x9 = "16:9"
    case ratio4x3 = "4:3"
}

final class VLCPlayerController: NSObject, ObservableObject, VLCMediaPlayerDelegate {
    let mediaPlayer = VLCMediaPlayer()

    @Published var isPlaying = false
    @Published var isBuffering = true
    @Published var currentTimeMs: Int32 = 0
    @Published var totalTimeMs: Int32 = 0
    @Published var playbackRate: Float = 1.0
    @Published var aspectMode: PlayerAspectMode = .fit
    @Published var audioTracks: [(id: Int32, name: String)] = []
    @Published var subtitleTracks: [(id: Int32, name: String)] = []
    @Published var selectedAudioTrackId: Int32 = -1
    @Published var selectedSubtitleTrackId: Int32 = -1
    @Published var abLoopA: Int32?
    @Published var abLoopB: Int32?

    private var resumeKey: String = ""
    private var didRestorePosition = false
    private var lastPublishedHalfSec: Int32 = -1

    override init() {
        super.init()
        mediaPlayer.delegate = self
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .moviePlayback, options: [.allowAirPlay])
        try? AVAudioSession.sharedInstance().setActive(true)
    }

    func load(url: URL, resumeKey: String) {
        self.resumeKey = resumeKey
        self.didRestorePosition = false
        self.lastPublishedHalfSec = -1
        let media = VLCMedia(url: url)
        media.addOption(":network-caching=1200")
        media.addOption(":file-caching=600")
        media.addOption(":avcodec-hw=any")
        media.addOption(":videotoolbox")
        media.addOption(":drop-late-frames")
        media.addOption(":skip-frames")
        mediaPlayer.media = media
        mediaPlayer.play()
    }

    func togglePlayPause() {
        if mediaPlayer.isPlaying {
            mediaPlayer.pause()
        } else {
            mediaPlayer.play()
        }
    }

    func seek(bySeconds delta: Int32) {
        let target = max(0, min(totalTimeMs, currentTimeMs + delta * 1000))
        seek(toMs: target)
    }

    func seek(toMs ms: Int32) {
        guard totalTimeMs > 0 else { return }
        let pos = Float(ms) / Float(totalTimeMs)
        mediaPlayer.position = max(0, min(1, pos))
        currentTimeMs = ms
    }

    func setRate(_ rate: Float) {
        playbackRate = rate
        mediaPlayer.rate = rate
    }

    func cycleAspectMode() {
        let all = PlayerAspectMode.allCases
        let idx = all.firstIndex(of: aspectMode) ?? 0
        let next = all[(idx + 1) % all.count]
        aspectMode = next
        applyAspect(next)
    }

    private func applyAspect(_ mode: PlayerAspectMode) {
        switch mode {
        case .fit:
            mediaPlayer.videoAspectRatio = nil
            mediaPlayer.videoCropGeometry = nil
        case .fill:
            mediaPlayer.videoAspectRatio = nil
            let screen = UIScreen.main.bounds
            let ratio = "\(Int(max(screen.width, screen.height))):\(Int(min(screen.width, screen.height)))"
            ratio.withCString { mediaPlayer.videoCropGeometry = UnsafeMutablePointer(mutating: $0) }
        case .ratio16x9:
            "16:9".withCString { mediaPlayer.videoAspectRatio = UnsafeMutablePointer(mutating: $0) }
            mediaPlayer.videoCropGeometry = nil
        case .ratio4x3:
            "4:3".withCString { mediaPlayer.videoAspectRatio = UnsafeMutablePointer(mutating: $0) }
            mediaPlayer.videoCropGeometry = nil
        }
    }

    func refreshTracks() {
        let aIds = (mediaPlayer.audioTrackIndexes as? [NSNumber]) ?? []
        let aNames = (mediaPlayer.audioTrackNames as? [String]) ?? []
        audioTracks = zip(aIds, aNames).map { ($0.int32Value, $1) }
        selectedAudioTrackId = mediaPlayer.currentAudioTrackIndex

        let sIds = (mediaPlayer.videoSubTitlesIndexes as? [NSNumber]) ?? []
        let sNames = (mediaPlayer.videoSubTitlesNames as? [String]) ?? []
        subtitleTracks = zip(sIds, sNames).map { ($0.int32Value, $1) }
        selectedSubtitleTrackId = mediaPlayer.currentVideoSubTitleIndex
    }

    func selectAudioTrack(_ id: Int32) {
        mediaPlayer.currentAudioTrackIndex = id
        selectedAudioTrackId = id
    }

    func selectSubtitleTrack(_ id: Int32) {
        mediaPlayer.currentVideoSubTitleIndex = id
        selectedSubtitleTrackId = id
    }

    func addExternalSubtitle(url: URL) {
        mediaPlayer.addPlaybackSlave(url, type: .subtitle, enforce: true)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
            self.refreshTracks()
        }
    }

    func stopAndSave() {
        if !resumeKey.isEmpty && totalTimeMs > 10_000 {
            UserDefaults.standard.set(Int(currentTimeMs), forKey: "resume_\(resumeKey)")
        }
        mediaPlayer.stop()
    }

    // MARK: - VLCMediaPlayerDelegate

    func mediaPlayerStateChanged(_ aNotification: Notification) {
        DispatchQueue.main.async {
            let st = self.mediaPlayer.state
            self.isPlaying = self.mediaPlayer.isPlaying
            self.isBuffering = (st == .buffering || st == .opening)
            if st == .playing {
                self.totalTimeMs = self.mediaPlayer.media?.length.intValue ?? 0
                self.refreshTracks()
                if !self.didRestorePosition && !self.resumeKey.isEmpty {
                    self.didRestorePosition = true
                    let saved = UserDefaults.standard.integer(forKey: "resume_\(self.resumeKey)")
                    if saved > 3000 && saved < Int(self.totalTimeMs) - 5000 {
                        self.seek(toMs: Int32(saved))
                    }
                }
            }
        }
    }

    func mediaPlayerTimeChanged(_ aNotification: Notification) {
        let rawMs = mediaPlayer.time.intValue
        let halfSec = rawMs / 500
        guard halfSec != lastPublishedHalfSec else { return }
        lastPublishedHalfSec = halfSec

        DispatchQueue.main.async {
            self.currentTimeMs = rawMs
            if self.totalTimeMs <= 0 {
                self.totalTimeMs = self.mediaPlayer.media?.length.intValue ?? 0
            }
            if let a = self.abLoopA, let b = self.abLoopB, b > a, rawMs >= b {
                self.seek(toMs: a)
            }
        }
    }
}

struct VLCVideoSurface: UIViewRepresentable {
    let controller: VLCPlayerController

    func makeUIView(context: Context) -> UIView {
        let view = UIView()
        view.backgroundColor = .black
        let vol = SystemVolumeHelper.shared.volumeView
        vol.alpha = 0.01
        vol.frame = CGRect(x: 0, y: 0, width: 1, height: 1)
        view.addSubview(vol)
        controller.mediaPlayer.drawable = view
        return view
    }

    func updateUIView(_ uiView: UIView, context: Context) {
        if controller.mediaPlayer.drawable as? UIView !== uiView {
            controller.mediaPlayer.drawable = uiView
        }
    }
}

final class SystemVolumeHelper {
    static let shared = SystemVolumeHelper()
    let volumeView = MPVolumeView(frame: CGRect(x: 0, y: 0, width: 1, height: 1))

    private var slider: UISlider? {
        volumeView.subviews.first(where: { $0 is UISlider }) as? UISlider
    }

    var currentVolume: Float {
        slider?.value ?? AVAudioSession.sharedInstance().outputVolume
    }

    func setVolume(_ value: Float) {
        let clamped = max(0, min(1, value))
        if let s = slider {
            s.value = clamped
        }
    }
}
