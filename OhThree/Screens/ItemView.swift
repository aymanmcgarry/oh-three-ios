import AVKit
import Combine
import SwiftUI

/// Shows one photo, or plays one clip round and round.
struct ItemView: View {
    let item: Album.Item
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?
    @State private var isPlaying = false

    var body: some View {
        if item.isVideo {
            // The first frame gives the clip its shape, and fills in until it plays.
            Thumbnail(item: item, edge: 2048, fits: true)
                .accessibilityHidden(true)
                .overlay { if let player { VideoPlayer(player: player).opacity(isPlaying ? 1 : 0) } }
                .task { await play() }
                .onDisappear { player?.pause() }
        } else {
            Thumbnail(item: item, edge: 2048, fits: true).accessibilityLabel("Your photo")
        }
    }

    private func play() async {
        let queue = player ?? AVQueuePlayer()
        if player == nil {
            looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: item.url))
            player = queue
        }
        queue.play()
        for await state in queue.publisher(for: \.timeControlStatus).values where state == .playing { isPlaying = true; break }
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
