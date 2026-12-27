import AVFoundation
import CoreImage
import Foundation
import Observation

extension String {
    init(localized words: String, comment: String = "") { self = words }
}

func trace(_ words: @autoclosure () -> String) {}

enum Sounds {
    nonisolated(unsafe) static var beeps = 0
    static func playBeep() { beeps += 1 }
}

/// Answers like the iPhone would, and notes what it was asked.
enum PhotoLibrary {
    enum Outcome { case saved, refused, failed }
    nonisolated(unsafe) static var hasNotAsked = false
    nonisolated(unsafe) static var answer = Outcome.saved
    nonisolated(unsafe) static var added: [String] = []
    static func add(photo data: Data) async -> Outcome { note(String(decoding: data, as: UTF8.self)) }
    static func add(videoAt url: URL) async -> Outcome { note("video") }
    private static func note(_ words: String) -> Outcome { added.append(words); return answer }
}

/// The picture's name, the camera, the year and the date, in words instead of dots.
final class LookRenderer: @unchecked Sendable {
    static let shared = LookRenderer()
    static let colorSpace = 0
    nonisolated(unsafe) static var fails = false
    struct Context { func jpegRepresentation(of picture: CIImage, colorSpace: Int) -> Data? { Data("plain \(picture.name)".utf8) } }
    let context = Context()
    func photo(from source: CIImage, look: CameraLook, year: Int = DateStamp.defaultYear, stamp: String?) -> Data? {
        Self.fails ? nil : Data("\(source.name) | \(look.id.rawValue) | \(year) | \(stamp ?? "no date")".utf8)
    }
}

/// The camera, without a camera. Tests set what goes wrong.
@Observable
final class CameraController: @unchecked Sendable {
    enum State: Equatable { case idle, running, refused, failed(String) }
    enum Shot { case only, pose, oneAfter }
    enum CameraError: LocalizedError {
        case notReady, noPicture, clipFailed
        var errorDescription: String? { "\(self)" }
    }

    var state: State = .idle
    var isRecording = false
    @ObservationIgnored var onClipEnd: ((Result<URL, Error>) -> Void)?
    @ObservationIgnored var asked: [String] = [] { didSet { times.append(.now) } }
    @ObservationIgnored var whileTaking: (@MainActor (Shot) -> Void)?
    /// When each thing in `asked` happened.
    @ObservationIgnored var times: [ContinuousClock.Instant] = []
    @ObservationIgnored var using = ""
    @ObservationIgnored var failing: [Shot] = []
    @ObservationIgnored var error: Error = CameraError.noPicture
    nonisolated(unsafe) static var isNearlyFull = false
    nonisolated(unsafe) static var hasNotAskedForSound = false
    nonisolated(unsafe) static var allowsSound = true
    static func hasNotAsked(_ media: AVMediaType) -> Bool { media == .audio && hasNotAskedForSound }
    static func allowed(_ media: AVMediaType) async -> Bool { allowsSound }

    @MainActor func start() async { state = .running }
    func use(_ look: CameraLook, year: Int) { using = "\(look.id.rawValue) \(year)" }
    func takePhoto(_ shot: Shot = .only, flash: FlashMode, silent: Bool) async throws -> CIImage {
        asked.append("\(shot) \(flash.rawValue)\(silent ? " silent" : "")")
        await whileTaking?(shot)
        if failing.contains(shot) { throw error }
        return CIImage(name: "\(shot)")
    }
    func glow(_ isOn: Bool) { asked.append(isOn ? "glow" : "dark") }
    func startClip(stamp: String?, withSound: Bool) {
        isRecording = true
        asked.append("clip \(stamp ?? "no date")\(withSound ? " sound" : "")")
    }
    func endClip() {
        guard isRecording else { return }
        isRecording = false
        let file = FileManager.default.temporaryDirectory.appending(path: "\(UUID().uuidString).mov")
        try? Data("video 5".utf8).write(to: file)
        onClipEnd?(failing.isEmpty ? .success(file) : .failure(error))
    }
}

extension URL {
    static let documentsDirectory = FileManager.default.temporaryDirectory.appending(path: "documents")
    static let applicationSupportDirectory = FileManager.default.temporaryDirectory.appending(path: "support")
}
