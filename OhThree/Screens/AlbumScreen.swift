import PhotosUI
import SwiftUI

struct AlbumScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var open: Album.Item?
    @State private var asksToDeleteAll = false

    var body: some View {
        VStack(spacing: 0) {
            SheetTitle(title: "Album", close: { dismiss() }, dark: true)
                .overlay(alignment: .trailing) { if !model.album.items.isEmpty { more.padding(.trailing, 76) } }
            if model.album.items.isEmpty {
                VStack(spacing: 8) {
                    Text("Nothing here yet").font(.host(24, .heavy))
                    Text("Photos and videos you take will show up here.").font(.host(17, .medium)).foregroundStyle(.white.opacity(0.8))
                }
                .multilineTextAlignment(.center).padding(32).frame(maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                        ForEach(model.album.items) { item in
                            Button { open = item } label: {
                                Color.clear.aspectRatio(0.88, contentMode: .fit)
                                    .overlay { Thumbnail(item: item) }
                                    .overlay(alignment: .bottomTrailing) {
                                        if item.isVideo { Image(systemName: "video.fill").font(.system(size: 13)).padding(8).shadow(radius: 3) }
                                    }
                                    .clipped().contentShape(.rect)
                            }
                            .accessibilityLabel(item.isVideo ? "Video" : "Photo").accessibilityIdentifier(item.id)
                        }
                    }
                }
            }
            OldPhotoButton(title: "Use a photo you already have", style: WideButton(back: .white, front: .ink), saved: { dismiss() })
                .accessibilityIdentifier("oldPhoto")
                .padding(.horizontal, 24).padding(.vertical, 16)
        }
        .foregroundStyle(.white)
        .belowWindowButtons()
        .roomForArabic()
        .background(Color(hex: 0x0B0B0E).ignoresSafeArea())
        .fullScreenCover(item: $open) { item in ItemScreen(item: item) }
        .alert("Delete everything in this album?", isPresented: $asksToDeleteAll) {
            Button("Delete all", role: .destructive) { model.deleteAll() }
            Button("Cancel", role: .cancel) {}
        } message: { Text("This can’t be undone. Copies in your Photos app stay.") }
    }

    /// Everything here belongs to the person, so all of it can leave at once. Free, with or without a plan.
    private var more: some View {
        Menu {
            ShareLink(items: model.album.items.map(\.url)) { Label("Share all", systemImage: "square.and.arrow.up") }
            Button("Delete all", systemImage: "trash", role: .destructive) { asksToDeleteAll = true }
        } label: { RoundIcon(symbol: "ellipsis", back: .white.opacity(0.17)) }
            .accessibilityLabel("More")
    }
}

/// One photo from the album, full size.
struct ItemScreen: View {
    let item: Album.Item
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        VStack(spacing: 16) {
            HStack {
                Spacer()
                Button { dismiss() } label: { RoundIcon(symbol: "xmark", back: .white.opacity(0.17)) }.accessibilityLabel("Close")
            }
            .padding(.horizontal, 20)
            ItemView(item: item).frame(maxHeight: .infinity)
            HStack(spacing: 12) {
                DeleteButton(items: [item], deleted: { dismiss() }) { RoundIcon(symbol: "trash", size: 60, back: .white.opacity(0.17)) }
                ShareLink(item: item.url) { Text("Share") }.buttonStyle(WideButton(back: .white, front: .ink))
            }
            .padding(.horizontal, 24).padding(.bottom, 16)
        }
        .roomForArabic()
        .background(Color(hex: 0x0B0B0E).ignoresSafeArea())
    }
}

/// Opens Apple's own photo picker, which needs no permission, then the look screen.
struct OldPhotoButton: View {
    let title: LocalizedStringKey
    let style: WideButton
    let saved: () -> Void
    @State private var picked: PhotosPickerItem?
    @State private var chosen: Chosen?
    @State private var isLoading = false
    @State private var failed = false

    struct Chosen: Identifiable { let id = UUID(); let picture: CIImage }

    var body: some View {
        PhotosPicker(selection: $picked, matching: .images) {
            if isLoading { ProgressView().tint(style.front) } else { Text(title) }
        }
        .buttonStyle(style)
        .disabled(isLoading)
        .onChange(of: picked) { _, item in
            guard let item else { return }
            isLoading = true
            Task {
                if let data = try? await item.loadTransferable(type: Data.self),
                   let picture = CIImage(data: data, options: [.applyOrientationProperty: true]) {
                    chosen = Chosen(picture: picture)
                } else { failed = true }
                picked = nil
                isLoading = false
            }
        }
        .fullScreenCover(item: $chosen) { chosen in
            OldPhotoScreen(picture: chosen.picture, saved: saved)
        }
        .alert("That photo couldn’t be opened", isPresented: $failed) { Button("OK", role: .cancel) {} } message: {
            Text("If it’s stored in iCloud, check your connection and try again.")
        }
    }
}
