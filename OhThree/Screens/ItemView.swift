import AVKit
import Combine
import SwiftUI

/// Shows one photo, or plays one clip round and round.
struct ItemView: View {
    let item: Album.Item
    @State private var player: AVPlayer?
    @State private var isPlaying = false

    var body: some View {
        if item.isVideo {
            // The first frame gives the clip its shape, and fills in until it plays.
            Thumbnail(item: item, edge: 2048, fits: true)
                .accessibilityHidden(true)
                .overlay {
                    if let player {
                        VideoPlayer(player: player).opacity(isPlaying ? 1 : 0)
                            // Heard as a subscriber. The same news as an async sequence can miss the moment it starts, and then the still picture stays on top.
                            .onReceive(player.publisher(for: \.timeControlStatus).receive(on: DispatchQueue.main)) {
                                trace("player: \($0.rawValue), waits for \(player.reasonForWaitingToPlay?.rawValue ?? "nothing"), \(player.currentItem?.error?.localizedDescription ?? "no error")")
                                if $0 == .playing { isPlaying = true }
                            }
                    }
                }
                .onAppear(perform: play)
                .onReceive(NotificationCenter.default.publisher(for: AVPlayerItem.didPlayToEndTimeNotification).receive(on: DispatchQueue.main)) {
                    if let ended = $0.object as? AVPlayerItem, ended === player?.currentItem { player?.seek(to: .zero) }
                }
                .onDisappear { player?.pause() }
                .accessibilityIdentifier(item.id)
        } else {
            Thumbnail(item: item, edge: 2048, fits: true).accessibilityLabel("Your photo").accessibilityIdentifier(item.id)
        }
    }

    private func play() {
        let current = player ?? AVPlayer(url: item.url)
        if player == nil {
            // The same clip starts over by itself, with nothing to swap in and out.
            current.actionAtItemEnd = .none
            player = current
        }
        current.play()
    }
}

/// Delete asks first, and says plainly what stays behind.
struct DeleteButton<Label: View>: View {
    /// One, or the two of a pair.
    let items: [Album.Item]
    let deleted: () -> Void
    @ViewBuilder let label: () -> Label
    @Environment(AppModel.self) private var model
    @State private var asks = false

    var body: some View {
        Button { asks = true } label: { label() }
            .accessibilityLabel("Delete")
            .alert("Delete from this album?", isPresented: $asks) { // An alert, because a confirmation dialog shows no Cancel button here.
                if items.count == 2 {
                    Button("Delete the pose", role: .destructive) { model.delete([items[0]]); deleted() }
                    Button("Delete the one after", role: .destructive) { model.delete([items[1]]); deleted() }
                    Button("Delete both", role: .destructive) { model.delete(items); deleted() }
                } else {
                    Button("Delete", role: .destructive) { model.delete(items); deleted() }
                }
                Button("Cancel", role: .cancel) {}
            } message: { Text("If it was also saved to the Photos app, that copy stays until you delete it there.") }
    }
}
