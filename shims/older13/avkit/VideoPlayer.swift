// SwiftUI's VideoPlayer (iOS 14) on iOS 13, backed by AVPlayerViewController.
import AVFoundation
import AVKit
import SwiftUI

@MainActor @preconcurrency
public struct VideoPlayer<VideoOverlay: View>: View {
    private let player: AVPlayer?
    private let overlay: () -> VideoOverlay

    public init(player: AVPlayer?, @ViewBuilder videoOverlay: @escaping () -> VideoOverlay) {
        self.player = player
        self.overlay = videoOverlay
    }

    public var body: some View {
        EncoreVideoPlayerRepresentable(player: player)
            .overlay(overlay())
    }
}

extension VideoPlayer where VideoOverlay == EmptyView {
    public init(player: AVPlayer?) {
        self.init(player: player) { EmptyView() }
    }
}

private struct EncoreVideoPlayerRepresentable: UIViewControllerRepresentable {
    let player: AVPlayer?

    func makeUIViewController(context: Context) -> AVPlayerViewController {
        let controller = AVPlayerViewController()
        controller.player = player
        controller.showsPlaybackControls = true
        return controller
    }

    func updateUIViewController(_ controller: AVPlayerViewController, context: Context) {
        if controller.player !== player {
            controller.player = player
        }
    }
}
