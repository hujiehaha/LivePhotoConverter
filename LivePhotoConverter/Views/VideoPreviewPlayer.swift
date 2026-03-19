import SwiftUI
import AVFoundation

// UIKit wrapper for AVPlayerLayer — avoids AVKit's VideoPlayer which triggers Local Network permission
private class PlayerLayerView: UIView {
    override static var layerClass: AnyClass { AVPlayerLayer.self }
    var playerLayer: AVPlayerLayer { layer as! AVPlayerLayer }
}

struct VideoPreviewPlayer: View {
    let url: URL
    let startTime: Double
    let endTime: Double

    @State private var player: AVPlayer?
    @State private var isPlaying = false

    var body: some View {
        ZStack {
            PlayerView(player: player)

            // Play/pause overlay
            Button {
                togglePlayback()
            } label: {
                Circle()
                    .fill(.black.opacity(0.4))
                    .frame(width: 50, height: 50)
                    .overlay {
                        Image(systemName: isPlaying ? "pause.fill" : "play.fill")
                            .font(.title3)
                            .foregroundStyle(.white)
                    }
            }
            .opacity(isPlaying ? 0 : 1)
            .animation(.easeInOut(duration: 0.2), value: isPlaying)
        }
        .aspectRatio(16/9, contentMode: .fit)
        .clipShape(RoundedRectangle(cornerRadius: 12))
        .onAppear { setupPlayer() }
        .onDisappear { cleanupPlayer() }
        .onChange(of: startTime) { setupPlayer() }
        .onChange(of: endTime) { setupPlayer() }
    }

    private func setupPlayer() {
        cleanupPlayer()

        let asset = AVURLAsset(url: url)
        let playerItem = AVPlayerItem(asset: asset)
        playerItem.forwardPlaybackEndTime = CMTime(seconds: endTime, preferredTimescale: 600)

        let newPlayer = AVPlayer(playerItem: playerItem)
        newPlayer.allowsExternalPlayback = false
        newPlayer.seek(to: CMTime(seconds: startTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)

        NotificationCenter.default.addObserver(
            forName: .AVPlayerItemDidPlayToEndTime,
            object: playerItem,
            queue: .main
        ) { _ in
            isPlaying = false
            newPlayer.seek(to: CMTime(seconds: startTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
        }

        player = newPlayer
        isPlaying = false
    }

    private func togglePlayback() {
        guard let player else { return }
        if isPlaying {
            player.pause()
            isPlaying = false
        } else {
            let currentSeconds = CMTimeGetSeconds(player.currentTime())
            if currentSeconds >= endTime - 0.1 {
                player.seek(to: CMTime(seconds: startTime, preferredTimescale: 600), toleranceBefore: .zero, toleranceAfter: .zero)
            }
            player.play()
            isPlaying = true
        }
    }

    private func cleanupPlayer() {
        player?.pause()
        if let item = player?.currentItem {
            NotificationCenter.default.removeObserver(self, name: .AVPlayerItemDidPlayToEndTime, object: item)
        }
        player = nil
        isPlaying = false
    }
}

// MARK: - UIViewRepresentable for AVPlayerLayer

private struct PlayerView: UIViewRepresentable {
    let player: AVPlayer?

    func makeUIView(context: Context) -> PlayerLayerView {
        let view = PlayerLayerView()
        view.playerLayer.videoGravity = .resizeAspect
        view.backgroundColor = .black
        return view
    }

    func updateUIView(_ uiView: PlayerLayerView, context: Context) {
        uiView.playerLayer.player = player
    }
}
