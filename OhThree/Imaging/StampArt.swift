import CoreImage
import UIKit

/// Draws the glowing orange date.
enum StampArt {
    static let fontName = "VT323-Regular"
    static let color = UIColor(red: 1, green: 0.69, blue: 0.18, alpha: 1)
    static let glow = UIColor(red: 1, green: 0.42, blue: 0, alpha: 1)

    /// Sizes are shares of the picture's short edge, so every photo carries the same stamp.
    static func fontSize(for size: CGSize) -> CGFloat { min(size.width, size.height) * 0.072 }

    static func draw(_ text: String, in size: CGSize) {
        let point = fontSize(for: size)
        let font = UIFont(name: fontName, size: point) ?? .monospacedSystemFont(ofSize: point, weight: .medium)
        let shadow = NSShadow()
        shadow.shadowColor = glow
        shadow.shadowBlurRadius = point * 0.25
        shadow.shadowOffset = .zero
        let string = NSAttributedString(string: text, attributes: [
            .font: font, .foregroundColor: color, .shadow: shadow, .kern: point * 0.036,
        ])
        let box = string.size()
        string.draw(at: CGPoint(x: size.width - box.width - point * 0.6, y: size.height - box.height - point * 0.45))
    }

    /// The same stamp as a clear layer, for video.
    static func layer(_ text: String, size: CGSize) -> CIImage? {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = false
        format.preferredRange = .standard
        let picture = UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(text, in: size) }
        return picture.cgImage.map { CIImage(cgImage: $0) }
    }
}
