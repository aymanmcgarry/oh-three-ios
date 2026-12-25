import CoreImage
import UIKit

/// Draws the glowing orange date.
enum StampArt {
    static let fontName = "VT323-Regular"
    static let color = UIColor(red: 1, green: 0.62, blue: 0.1, alpha: 1)
    static let glow = UIColor(red: 1, green: 0.42, blue: 0, alpha: 1)

    /// Sizes are shares of the picture's short edge, so every photo carries the same stamp.
    static let share = 0.075
    static func fontSize(for size: CGSize) -> CGFloat { min(size.width, size.height) * share }

    static func draw(_ text: String, in size: CGSize, point: CGFloat? = nil) {
        let point = point ?? fontSize(for: size)
        let font = UIFont(name: fontName, size: point) ?? .monospacedSystemFont(ofSize: point, weight: .medium)
        func string(_ shadowColor: UIColor, blur: CGFloat) -> NSAttributedString {
            let shadow = NSShadow()
            shadow.shadowColor = shadowColor
            shadow.shadowBlurRadius = point * blur
            shadow.shadowOffset = .zero
            // The date is a drawing with one fixed order, also on a phone that reads from right to left.
            let line = NSMutableParagraphStyle()
            line.baseWritingDirection = .leftToRight
            line.alignment = .left
            // The negative outline fills the letters in and makes them a touch bolder.
            return NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: color, .strokeColor: color, .strokeWidth: -3, .shadow: shadow, .kern: point * 0.036, .paragraphStyle: line,
            ])
        }
        // Dark edge first, so the date can be read on snow, sand and sky. Then the glow.
        let dark = string(UIColor(red: 0.2, green: 0.04, blue: 0, alpha: 1), blur: 0.1)
        let box = dark.size()
        let corner = CGPoint(x: size.width - box.width - point * 0.6, y: size.height - box.height - point * 0.45)
        for _ in 0..<3 { dark.draw(at: corner) }
        string(glow, blur: 0.2).draw(at: corner)
    }

    /// The same stamp as a clear layer, for video.
    static func layer(_ text: String, size: CGSize) -> CIImage? {
        picture(text, size: size, scale: 1).cgImage.map { CIImage(cgImage: $0) }
    }

    static func picture(_ text: String, size: CGSize, scale: CGFloat, point: CGFloat? = nil) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.scale = scale
        format.opaque = false
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in draw(text, in: size, point: point) }
    }
}
