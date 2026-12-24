import CoreImage
import CoreImage.CIFilterBuiltins
import UIKit

/// Turns an ordinary picture into one from a chosen camera, using only Apple's Core Image.
/// The live picture and the saved photo go through the same steps, so what you see is what you get.
final class LookRenderer: @unchecked Sendable {
    static let shared = LookRenderer()

    /// Working in plain sRGB values, not linear light, is what gives the clipped, digital feel.
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!
    let context = CIContext(options: [.workingColorSpace: LookRenderer.colorSpace, .cacheIntermediates: false])

    /// Long edge of a saved photo. 3 megapixels, like the cameras it copies.
    static let savedLongEdge = 2048.0

    private let grainTile: CIImage
    private let colorTile: CIImage
    private let dotTile: CIImage
    private static let dotSize = 6.0
    /// Spread of the noise tiles, in points of 255.
    private static let tileSpread = 32.0

    init() {
        grainTile = Self.noiseTile(size: 512, color: false, seed: 3)
        colorTile = Self.noiseTile(size: 256, color: true, seed: 7)
        dotTile = Self.dotTile()
    }

    // MARK: The look

    /// - Parameters:
    ///   - frame: changes the grain from one picture to the next.
    ///   - maxEdge: caps the working size, to keep the live picture quick.
    /// - Returns: an image at the camera's own small size, with its corner at zero.
    func apply(_ recipe: CameraLook.Recipe, to source: CIImage, frame: Int = 0, maxEdge: Double = .infinity) -> CIImage {
        let edge = min(recipe.longEdge, maxEdge)
        var image = Self.resized(source, longEdge: edge)
        let area = image.extent

        image = image.colorMatrix(scale: (recipe.red * recipe.exposure, recipe.green * recipe.exposure, recipe.blue * recipe.exposure))
        if recipe.flashFalloff { image = flashFalloff(image) }
        image = tone(image, recipe)
        if recipe.bloom > 0 { image = bloom(image, amount: recipe.bloom) }
        if recipe.tape { image = tape(image) }
        if recipe.corners > 0 { image = darkerCorners(image, by: recipe.corners) }

        // Sharpen before adding grain. The other way round, the grain gets sharpened too and the picture turns muddy.
        let sharpen = CIFilter.unsharpMask()
        sharpen.inputImage = image.clampedToExtent()
        sharpen.radius = 1.2
        sharpen.intensity = Float(recipe.sharpness)
        image = noise((sharpen.outputImage ?? image).cropped(to: area), recipe, frame: frame).cropped(to: area)
        if recipe.fourShades { image = fourShades(image) }
        if let inks = recipe.inks { image = printed(image, in: inks) }
        // Made bigger here, with hard edges, so the dots stay square on screen, in photos and in clips.
        guard recipe.fourShades else { return image }
        return image.samplingNearest().transformed(by: .init(scaleX: Self.dotSize, y: Self.dotSize))
    }

    /// The finished photo: look, heavy JPEG, back up to size, date stamp.
    func photo(from source: CIImage, look: CameraLook, year: Int = DateStamp.defaultYear, stamp: String?, frame: Int = .random(in: 0..<997)) -> Data? {
        let recipe = look.recipe.taken(in: year)
        let small = apply(recipe, to: source, frame: frame)
        guard let cg = context.createCGImage(small, from: small.extent, format: .RGBA8, colorSpace: Self.colorSpace),
              let crushed = UIImage(cgImage: cg).jpegData(compressionQuality: recipe.jpegQuality),
              let rough = UIImage(data: crushed) else { return nil }

        let scale = Self.savedLongEdge / max(rough.size.width, rough.size.height)
        let size = CGSize(width: (rough.size.width * scale).rounded(), height: (rough.size.height * scale).rounded())
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        format.preferredRange = .standard
        return UIGraphicsImageRenderer(size: size, format: format).jpegData(withCompressionQuality: 0.92) { canvas in
            canvas.cgContext.interpolationQuality = .medium
            rough.draw(in: CGRect(origin: .zero, size: size))
            if let stamp { StampArt.draw(stamp, in: size) }
        }
    }

    // MARK: Steps

    private func flashFalloff(_ image: CIImage) -> CIImage {
        let area = image.extent, width = area.width
        let gradient = CIFilter.radialGradient()
        gradient.center = CGPoint(x: area.midX, y: area.minY + area.height * 0.52)
        gradient.radius0 = Float(width * 0.05)
        gradient.radius1 = Float(width * 0.95)
        gradient.color0 = CIColor(red: 1, green: 1, blue: 1, colorSpace: Self.colorSpace)!
        gradient.color1 = CIColor(red: 0.38, green: 0.38, blue: 0.38, colorSpace: Self.colorSpace)!
        guard let light = gradient.outputImage?.cropped(to: area) else { return image }
        let lit = CIFilter.multiplyCompositing()
        lit.inputImage = light
        lit.backgroundImage = image
        return (lit.outputImage ?? image).colorMatrix(scale: (1.32, 1.32, 1.32)).cropped(to: area)
    }

    private func darkerCorners(_ image: CIImage, by amount: Double) -> CIImage {
        let area = image.extent, edge = 1 - amount
        let gradient = CIFilter.radialGradient()
        gradient.center = CGPoint(x: area.midX, y: area.midY)
        gradient.radius0 = Float(area.width * 0.4)
        gradient.radius1 = Float(hypot(area.width, area.height) / 2)
        gradient.color0 = CIColor(red: 1, green: 1, blue: 1, colorSpace: Self.colorSpace)!
        gradient.color1 = CIColor(red: edge, green: edge, blue: edge, colorSpace: Self.colorSpace)!
        guard let light = gradient.outputImage?.cropped(to: area) else { return image }
        return light.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: image]).cropped(to: area)
    }

    /// Black, two grays and white. The dot pattern decides which way the in-between shades fall.
    private func fourShades(_ image: CIImage) -> CIImage {
        let area = image.extent
        let dots = dotTile.samplingNearest()
            .applyingFilter("CIAffineTile", parameters: ["inputTransform": NSValue(cgAffineTransform: .identity)]).cropped(to: area)
        let rough = dots.applyingFilter("CILinearLightBlendMode", parameters: [kCIInputBackgroundImageKey: image]).cropped(to: area)
        let steps = [0.25, 0.5, 0.75].map { level in
            rough.applyingFilter("CIColorThreshold", parameters: ["inputThreshold": level]).colorMatrix(scale: (1.0 / 3, 1.0 / 3, 1.0 / 3))
        }
        return steps.dropFirst().reduce(steps[0]) {
            $1.applyingFilter("CILinearDodgeBlendMode", parameters: [kCIInputBackgroundImageKey: $0])
        }.cropped(to: area)
    }

    /// Black turns into the dark ink, white into the light one. The picture is already gray here.
    private func printed(_ image: CIImage, in inks: CameraLook.Inks) -> CIImage {
        func row(_ dark: Double, _ light: Double) -> CIVector {
            CIVector(x: (light - dark) * 0.30, y: (light - dark) * 0.59, z: (light - dark) * 0.11, w: 0)
        }
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        matrix.rVector = row(inks.dark.red, inks.light.red)
        matrix.gVector = row(inks.dark.green, inks.light.green)
        matrix.bVector = row(inks.dark.blue, inks.light.blue)
        matrix.biasVector = CIVector(x: inks.dark.red, y: inks.dark.green, z: inks.dark.blue, w: 0)
        return clamped(matrix.outputImage ?? image)
    }

    /// Saturation, contrast and black point in one go.
    private func tone(_ image: CIImage, _ r: CameraLook.Recipe) -> CIImage {
        let luma = (0.30, 0.59, 0.11), s = r.saturation, c = r.contrast
        func row(_ own: Int) -> CIVector {
            CIVector(x: c * (luma.0 * (1 - s) + (own == 0 ? s : 0)),
                     y: c * (luma.1 * (1 - s) + (own == 1 ? s : 0)),
                     z: c * (luma.2 * (1 - s) + (own == 2 ? s : 0)), w: 0)
        }
        let bias = (118 * (1 - c) - r.blackPoint) / 255
        let matrix = CIFilter.colorMatrix()
        matrix.inputImage = image
        matrix.rVector = row(0); matrix.gVector = row(1); matrix.bVector = row(2)
        matrix.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)
        return clamped(matrix.outputImage ?? image)
    }

    private func bloom(_ image: CIImage, amount: Double) -> CIImage {
        let area = image.extent
        let bright = clamped(image.colorMatrix(scale: (3, 3, 3), bias: -175.0 * 3 / 255))
        let glow = bright.clampedToExtent()
            .applyingGaussianBlur(sigma: Double(max(area.width, area.height)) * 0.0364)
            .cropped(to: area)
            .colorMatrix(scale: (amount, amount, amount))
        let add = CIFilter.linearDodgeBlendMode()
        add.inputImage = glow
        add.backgroundImage = image
        return (add.outputImage ?? image).cropped(to: area)
    }

    private func noise(_ image: CIImage, _ r: CameraLook.Recipe, frame: Int) -> CIImage {
        var out = image
        if r.grain > 0 { out = add(grainTile, spread: r.grain, zoom: 1, frame: frame, to: out) }
        if r.colorNoise > 0 { out = add(colorTile, spread: r.colorNoise * 2, zoom: 3, frame: frame + 31, to: out) }
        return out
    }

    /// Linear light adds twice the distance from middle gray, so half the wanted spread goes in.
    private func add(_ tile: CIImage, spread: Double, zoom: Double, frame: Int, to image: CIImage) -> CIImage {
        let k = spread / 2 / Self.tileSpread
        let shift = CGAffineTransform(translationX: CGFloat(frame * 97 % 509), y: CGFloat(frame * 57 % 491))
        let layer = tile
            .colorMatrix(scale: (k, k, k), bias: 0.5 * (1 - k))
            .applyingFilter("CIAffineTile", parameters: ["inputTransform": NSValue(cgAffineTransform: .identity)])
            .transformed(by: shift.scaledBy(x: zoom, y: zoom))
            .cropped(to: image.extent)
        return layer.applyingFilter("CILinearLightBlendMode", parameters: [kCIInputBackgroundImageKey: image])
            .cropped(to: image.extent)
    }

    private func tape(_ image: CIImage) -> CIImage {
        let area = image.extent
        func channel(_ scale: (Double, Double, Double), _ dx: CGFloat) -> CIImage {
            image.colorMatrix(scale: scale).clampedToExtent().transformed(by: .init(translationX: dx, y: 0)).cropped(to: area)
        }
        func lighter(_ a: CIImage, _ b: CIImage) -> CIImage {
            a.applyingFilter("CIMaximumCompositing", parameters: [kCIInputBackgroundImageKey: b])
        }
        let fringed = lighter(lighter(channel((1, 0, 0), 3), channel((0, 1, 0), 0)), channel((0, 0, 1), -3))
        let gray = CIColor(red: 0.9, green: 0.9, blue: 0.9, colorSpace: Self.colorSpace)!
        let line = CIImage(color: gray).cropped(to: CGRect(x: 0, y: 0, width: 1, height: 1))
        let white = CIImage(color: .white).cropped(to: CGRect(x: 0, y: 0, width: 1, height: 3))
        let lines = line.composited(over: white)
            .applyingFilter("CIAffineTile", parameters: ["inputTransform": NSValue(cgAffineTransform: .identity)])
            .cropped(to: area)
        return fringed.applyingFilter("CIMultiplyCompositing", parameters: [kCIInputBackgroundImageKey: lines]).cropped(to: area)
    }

    private func clamped(_ image: CIImage) -> CIImage {
        image.applyingFilter("CIColorClamp")
    }

    // MARK: Helpers

    /// Scales to a long edge and moves the corner to zero.
    static func resized(_ image: CIImage, longEdge: Double) -> CIImage {
        let scale = min(1, longEdge / max(image.extent.width, image.extent.height))
        let moved = image.transformed(by: .init(translationX: -image.extent.minX, y: -image.extent.minY))
        let size = CGRect(x: 0, y: 0, width: (image.extent.width * scale).rounded(), height: (image.extent.height * scale).rounded())
        guard scale < 1 else { return moved.cropped(to: size) }
        // Averages neighbours first. Without this, big shrinks shimmer.
        let filter = CIFilter.lanczosScaleTransform()
        filter.inputImage = moved.clampedToExtent()
        filter.scale = Float(scale)
        filter.aspectRatio = 1
        return (filter.outputImage ?? moved).cropped(to: size)
    }

    /// Trims to 3:4, or 4:3 when the picture is wide.
    static func croppedToCameraShape(_ image: CIImage) -> CIImage {
        let e = image.extent
        let shape = e.width > e.height ? 4.0 / 3 : 3.0 / 4
        let w = min(e.width, e.height * shape), h = w / shape
        return image.cropped(to: CGRect(x: (e.midX - w / 2).rounded(), y: (e.midY - h / 2).rounded(), width: w.rounded(.down), height: h.rounded(.down)))
    }

    private static func noiseTile(size: Int, color: Bool, seed: UInt64) -> CIImage {
        var random = SplitMix(state: seed)
        var bytes = [UInt8](repeating: 255, count: size * size * 4)
        for pixel in 0..<(size * size) {
            var value = random.gaussian()
            for channel in 0..<3 {
                if color, channel > 0 { value = random.gaussian() }
                bytes[pixel * 4 + channel] = UInt8(max(0, min(255, 128 + value * tileSpread)))
            }
        }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: size * 4, size: CGSize(width: size, height: size),
                       format: .RGBA8, colorSpace: colorSpace)
    }

    /// The 4 x 4 pattern old screens and printers used. Linear light adds twice the distance from middle gray.
    private static func dotTile() -> CIImage {
        let order: [Double] = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5]
        let bytes = order.flatMap { place -> [UInt8] in
            let fromMiddle: Double = (place + 0.5) / 16 - 0.5
            let shade = UInt8((127.5 + fromMiddle * 31.875).rounded())
            return [shade, shade, shade, 255]
        }
        return CIImage(bitmapData: Data(bytes), bytesPerRow: 16, size: CGSize(width: 4, height: 4), format: .RGBA8, colorSpace: colorSpace)
    }

    private struct SplitMix {
        var state: UInt64
        mutating func unit() -> Double {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return Double((z ^ (z >> 31)) >> 11) / Double(1 << 53)
        }
        mutating func gaussian() -> Double {
            (-2 * log(max(unit(), 1e-12))).squareRoot() * cos(2 * .pi * unit())
        }
    }
}

private extension CIImage {
    func colorMatrix(scale: (Double, Double, Double), bias: Double = 0) -> CIImage {
        let f = CIFilter.colorMatrix()
        f.inputImage = self
        f.rVector = CIVector(x: scale.0, y: 0, z: 0, w: 0)
        f.gVector = CIVector(x: 0, y: scale.1, z: 0, w: 0)
        f.bVector = CIVector(x: 0, y: 0, z: scale.2, w: 0)
        f.biasVector = CIVector(x: bias, y: bias, z: bias, w: 0)
        return f.outputImage ?? self
    }
}
