import AVFoundation
import CoreImage
import Foundation

extension String {
    init(localized words: String, comment: String = "") { self = words }
}

func trace(_ words: @autoclosure () -> String) {}

extension ProcessInfo {
    enum ThermalState { case nominal, fair, serious, critical }
    nonisolated(unsafe) static var isTired = false
    nonisolated(unsafe) static var heat = ThermalState.nominal
    var isLowPowerModeEnabled: Bool { Self.isTired }
    var thermalState: ThermalState { Self.heat }
}

/// Writes down in words what would happen to the picture.
final class LookRenderer: @unchecked Sendable {
    static let shared = LookRenderer()
    static func croppedToCameraShape(_ picture: CIImage) -> CIImage { CIImage(name: picture.name + " 3:4") }
    func apply(_ recipe: CameraLook.Recipe, to picture: CIImage, frame: Int, maxEdge: Double) -> CIImage {
        CIImage(name: "\(picture.name), frame \(frame), \(Int(maxEdge)), \(CameraLook.all.first { look in DateStamp.years.contains { look.recipe.taken(in: $0) == recipe } }?.id.rawValue ?? "none")")
    }
}

/// Counts instead of writing a file.
final class ClipRecorder {
    nonisolated(unsafe) static var all: [ClipRecorder] = []
    nonisolated(unsafe) static var fails = false
    /// Holds back the end of a clip until a test asks for it.
    nonisolated(unsafe) static var isSlow = false
    let stamp: String?, turn: CGFloat, withSound: Bool
    var times: [Double] = [], sounds = 0, ends = 0, hasFailed = false
    var end: (() -> Void)?
    init(stamp: String?, turn: CGFloat, withSound: Bool) {
        (self.stamp, self.turn, self.withSound) = (stamp, turn, withSound)
        Self.all.append(self)
    }
    var seconds: Double { (times.last ?? 0) - (times.first ?? 0) }
    func add(_ frame: CIImage, at time: CMTime) { times.append(time.seconds) }
    func add(sound: CMSampleBuffer) { sounds += 1 }
    func finish(on queue: DispatchQueue, _ done: @escaping (Result<URL, Error>) -> Void) {
        ends += 1
        let answer: Result<URL, Error> = Self.fails ? .failure(CameraController.CameraError.clipFailed) : .success(URL(filePath: "/clip.mov"))
        if Self.isSlow { end = { queue.async { done(answer) } } } else { queue.async { done(answer) } }
    }
}
