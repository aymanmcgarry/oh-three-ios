import CoreImage

extension CIImage {
    /// A plain blue picture. On Linux the tests have another one, in tools/linux.
    static var forTests: CIImage { CIImage(color: CIColor(red: 0.3, green: 0.5, blue: 0.8)).cropped(to: CGRect(x: 0, y: 0, width: 900, height: 1200)) }
}
