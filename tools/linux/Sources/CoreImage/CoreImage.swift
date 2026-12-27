@_exported import Foundation

/// A picture that only knows its name.
public final class CIImage: @unchecked Sendable {
    public let name: String
    public init(name: String) { self.name = name }
    public enum Option { case applyOrientationProperty }
    /// A file that starts with "photo" can be opened.
    public init?(data: Data, options: [Option: Any]) {
        let words = String(decoding: data, as: UTF8.self)
        guard words.hasPrefix("photo") else { return nil }
        name = words + (options[.applyOrientationProperty] as? Bool == true ? " upright" : "")
    }
}
