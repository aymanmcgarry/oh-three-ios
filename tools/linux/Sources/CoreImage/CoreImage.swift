@_exported import Foundation

/// A picture that only knows its name.
public final class CIImage: @unchecked Sendable {
    public let name: String
    public init(name: String) { self.name = name }
}
