@_exported import Foundation

public enum AVMediaType { case audio, video }
public struct CMTime: Sendable {
    public let seconds: Double
    public init(seconds: Double) { self.seconds = seconds }
}

/// A file that holds the words "video 5" is a video of 5 seconds. Anything else can't be played.
public final class AVURLAsset {
    public enum Playable { case isPlayable }
    public enum Length { case duration }
    private let seconds: Double?
    public init(url: URL) {
        let words = (try? String(contentsOf: url, encoding: .utf8)) ?? ""
        seconds = words.hasPrefix("video ") ? Double(words.dropFirst(6)) : nil
    }
    public func load(_ what: Playable) async throws -> Bool { seconds != nil }
    public func load(_ what: Length) async throws -> CMTime { CMTime(seconds: seconds ?? 0) }
}
