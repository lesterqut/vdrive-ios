import AVFoundation
import UIKit

@MainActor
final class BackgroundKeepAlive {
    static let shared = BackgroundKeepAlive()

    private var bgTaskId: UIBackgroundTaskIdentifier = .invalid
    private var activeSources = Set<String>()

    private init() {}

    func setActive(_ active: Bool, source: String) {
        if active {
            activeSources.insert(source)
        } else {
            activeSources.remove(source)
        }

        if activeSources.isEmpty {
            endTask()
        } else {
            beginTaskIfNeeded()
        }
    }

    private func beginTaskIfNeeded() {
        guard bgTaskId == .invalid else { return }
        try? AVAudioSession.sharedInstance().setCategory(.playback, mode: .default, options: [.mixWithOthers])
        try? AVAudioSession.sharedInstance().setActive(true)
        bgTaskId = UIApplication.shared.beginBackgroundTask(withName: "VDriveDownload") { [weak self] in
            Task { @MainActor in
                self?.endTask()
            }
        }
    }

    private func endTask() {
        if bgTaskId != .invalid {
            UIApplication.shared.endBackgroundTask(bgTaskId)
            bgTaskId = .invalid
        }
    }
}
