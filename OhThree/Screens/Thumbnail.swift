import AVFoundation
import ImageIO
import SwiftUI

/// A small version of an album item, made once and remembered.
struct Thumbnail: View {
    let item: Album.Item
    var edge: CGFloat = 400
    var fits = false
    @State private var picture: UIImage?

    var body: some View {
        ZStack {
            if let picture {
                Image(uiImage: picture).resizable().aspectRatio(contentMode: fits ? .fit : .fill)
            } else {
                Color.gray.opacity(0.25)
            }
        }
        .task(id: item.id) { picture = await Thumbnails.make(item, edge: edge) }
    }
}

enum Thumbnails {
    private static let cache = NSCache<NSString, UIImage>()

    static func make(_ item: Album.Item, edge: CGFloat) async -> UIImage? {
        let key = "\(item.id)-\(Int(edge))" as NSString
        if let ready = cache.object(forKey: key) { return ready }
        let made: UIImage?
        if item.isVideo {
            let generator = AVAssetImageGenerator(asset: AVURLAsset(url: item.url))
            generator.appliesPreferredTrackTransform = true
            generator.maximumSize = CGSize(width: edge, height: edge)
            made = (try? await generator.image(at: .zero).image).map { UIImage(cgImage: $0) }
        } else {
            made = await Task.detached {
                guard let source = CGImageSourceCreateWithURL(item.url as CFURL, nil),
                      let small = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                          kCGImageSourceCreateThumbnailFromImageAlways: true,
                          kCGImageSourceCreateThumbnailWithTransform: true,
                          kCGImageSourceThumbnailMaxPixelSize: edge,
                      ] as CFDictionary) else { return nil }
                return UIImage(cgImage: small)
            }.value
        }
        if let made { cache.setObject(made, forKey: key) }
        return made
    }
}
