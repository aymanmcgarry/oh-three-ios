import AVKit
import SwiftUI

/// Shows one photo, or plays one clip round and round.
struct ItemView: View {
    let item: Album.Item
    @State private var player: AVQueuePlayer?
    @State private var looper: AVPlayerLooper?

    var body: some View {
        ZStack {
            if item.isVideo {
                if let player { VideoPlayer(player: player) } else { Color.black }
            } else {
                Thumbnail(item: item, edge: 2048, fits: true).accessibilityLabel("Your photo")
            }
        }
        .onAppear {
            guard item.isVideo, player == nil else { return }
            let queue = AVQueuePlayer()
            looper = AVPlayerLooper(player: queue, templateItem: AVPlayerItem(url: item.url))
            player = queue
            queue.play()
        }
        .onDisappear { player?.pause() }
    }
}

/// Delete asks first, and says plainly what stays behind.
struct DeleteButton<Label: View>: View {
    let item: Album.Item
    let deleted: () -> Void
    @ViewBuilder let label: () -> Label
    @Environment(AppModel.self) private var model
    @State private var asks = false

    var body: some View {
        Button { asks = true } label: { label() }
            .accessibilityLabel("Delete")
            .confirmationDialog("Delete from this album?", isPresented: $asks, titleVisibility: .visible) {
                Button("Delete", role: .destructive) { model.delete(item); deleted() }
            } message: { Text("If it was also saved to the Photos app, that copy stays until you delete it there.") }
    }
}
