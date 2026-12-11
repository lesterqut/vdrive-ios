import KSPlayer
import SwiftUI

struct PlayerScreen: View {
    let item: PlayerLaunchItem
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        KSPlayerContainer(url: item.url, title: item.title) {
            dismiss()
        }
        .ignoresSafeArea()
        .background(Color.black.ignoresSafeArea())
        .statusBarHidden(true)
    }
}

private struct KSPlayerContainer: UIViewRepresentable {
    let url: URL
    let title: String
    let onClose: () -> Void

    func makeUIView(context: Context) -> IOSVideoPlayerView {
        KSOptions.firstPlayerType = KSAVPlayer.self
        KSOptions.secondPlayerType = KSMEPlayer.self
        KSOptions.isAutoPlay = true

        let view = IOSVideoPlayerView()
        view.backBlock = onClose
        let options = KSOptions()
        options.hardwareDecode = true
        options.asynchronousDecompression = true
        options.preferredForwardBufferDuration = 2.0
        options.maxBufferDuration = 15.0
        view.set(resource: KSPlayerResource(url: url, options: options, name: title))
        return view
    }

    func updateUIView(_ uiView: IOSVideoPlayerView, context: Context) {}

    static func dismantleUIView(_ uiView: IOSVideoPlayerView, coordinator: ()) {
        uiView.resetPlayer()
    }
}
