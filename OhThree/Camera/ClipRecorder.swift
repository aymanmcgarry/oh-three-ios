import AVFoundation
import CoreImage

/// Writes one clip to a file, frame by frame, with the look and date stamp already on it.
/// Used from the camera queue only.
final class ClipRecorder {
    let url = Album.unfinished.appending(path: "\(UUID().uuidString).mov")
    private let stamp: String?
    private let turn: CGFloat
    private let withSound: Bool

    private var writer: AVAssetWriter?
    private var video: AVAssetWriterInput?
    private var audio: AVAssetWriterInput?
    private var adaptor: AVAssetWriterInputPixelBufferAdaptor?
    private var stampLayer: CIImage?
    private var began: CMTime?
    private var last: CMTime?
    private var failed = false
    /// When the last sound came in. Until the first one, when the file was opened.
    private var heard = ContinuousClock.now

    /// Short side of the finished clip. Early 2000s cameras shot smaller, and this still looks sharp on a phone.
    private static let shortSide = 720.0

    /// The file waits for sound to go with the pictures. When the microphone stays silent this long, because another app
    /// or a call holds it, the video goes on without sound. Losing the picture as well would be much worse.
    private let waitForSound: Duration

    init(stamp: String?, turn: CGFloat, withSound: Bool, waitForSound: Duration = .seconds(1.5)) {
        self.waitForSound = waitForSound
        self.stamp = stamp
        self.turn = turn.truncatingRemainder(dividingBy: 360)
        self.withSound = withSound
    }

    var hasFailed: Bool { failed || writer?.status == .failed }

    var seconds: Double {
        guard let began, let last else { return 0 }
        return (last - began).seconds
    }

    func add(_ frame: CIImage, at time: CMTime) {
        if writer == nil, !failed { open(for: frame, at: time) }
        if let audio, let video, !video.isReadyForMoreMediaData, heard.duration(to: .now) > waitForSound {
            trace("clip: no sound comes in, goes on without")
            audio.markAsFinished()
            self.audio = nil
        }
        guard let writer, writer.status == .writing, let video, video.isReadyForMoreMediaData,
              let adaptor, let pool = adaptor.pixelBufferPool, last.map({ time > $0 }) ?? true else { return }
        var made: CVPixelBuffer?
        guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let pixels = made else { return }

        let size = CGSize(width: CVPixelBufferGetWidth(pixels), height: CVPixelBufferGetHeight(pixels))
        var picture = frame.transformed(by: .init(scaleX: size.width / frame.extent.width, y: size.height / frame.extent.height))
        if let stampLayer { picture = stampLayer.composited(over: picture) }
        LookRenderer.shared.context.render(picture, to: pixels, bounds: CGRect(origin: .zero, size: size), colorSpace: LookRenderer.colorSpace)
        if adaptor.append(pixels, withPresentationTime: time) { last = time }
    }

    func add(sound: CMSampleBuffer) {
        heard = .now
        guard let writer, writer.status == .writing, let audio, audio.isReadyForMoreMediaData, let began,
              CMSampleBufferGetPresentationTimeStamp(sound) >= began else { return }
        audio.append(sound)
    }

    /// How long iPhone gets to close the file. It takes well under a second, unless its video service has stopped.
    private static let patience = Duration.seconds(15)

    /// Used on its queue only. Passes on the first answer and drops later ones.
    private final class Answer: @unchecked Sendable {
        private let queue: DispatchQueue
        private var tell: ((Result<URL, Error>) -> Void)?

        init(on queue: DispatchQueue, _ tell: @escaping (Result<URL, Error>) -> Void) {
            self.queue = queue
            self.tell = tell
        }

        func give(_ result: Result<URL, Error>) {
            queue.async {
                self.tell?(result)
                self.tell = nil
            }
        }
    }

    /// Calls back once, on `queue`. When iPhone never finishes the file, the part that is already playable is kept.
    func finish(on queue: DispatchQueue = .main, _ done: @escaping (Result<URL, Error>) -> Void) {
        let answer = Answer(on: queue, done)
        guard let writer, writer.status == .writing, last != nil else {
            answer.give(.failure(writer?.error ?? CameraController.CameraError.clipFailed))
            return
        }
        video?.markAsFinished()
        audio?.markAsFinished()
        let url = url
        // Stops waiting as soon as the file is closed, because by then it may have been moved into the album.
        let clock = Task {
            guard (try? await Task.sleep(for: Self.patience)) != nil else { return }
            answer.give(await Album.isPlayable(url) ? .success(url) : .failure(CameraController.CameraError.clipFailed))
        }
        writer.finishWriting {
            clock.cancel()
            answer.give(writer.status == .completed ? .success(url) : .failure(writer.error ?? CameraController.CameraError.clipFailed))
        }
    }

    private func open(for frame: CIImage, at time: CMTime) {
        let scale = Self.shortSide / min(frame.extent.width, frame.extent.height)
        func even(_ value: CGFloat) -> Int { Int((value * scale / 2).rounded()) * 2 }
        let width = even(frame.extent.width), height = even(frame.extent.height)
        do {
            try FileManager.default.createDirectory(at: Album.unfinished, withIntermediateDirectories: true)
            let writer = try AVAssetWriter(outputURL: url, fileType: .mov)
            // Every few seconds the file becomes playable up to there, so a crash costs seconds and not the video.
            writer.movieFragmentInterval = CMTime(seconds: 3, preferredTimescale: 600)
            let video = AVAssetWriterInput(mediaType: .video, outputSettings: [
                AVVideoCodecKey: AVVideoCodecType.h264, AVVideoWidthKey: width, AVVideoHeightKey: height,
                AVVideoColorPropertiesKey: [
                    AVVideoColorPrimariesKey: AVVideoColorPrimaries_ITU_R_709_2,
                    AVVideoTransferFunctionKey: AVVideoTransferFunction_ITU_R_709_2,
                    AVVideoYCbCrMatrixKey: AVVideoYCbCrMatrix_ITU_R_709_2,
                ],
            ])
            video.expectsMediaDataInRealTime = true
            // Held sideways, the frames are still upright, so the file says how to turn them.
            video.transform = CGAffineTransform(rotationAngle: turn * .pi / 180)
            let adaptor = AVAssetWriterInputPixelBufferAdaptor(assetWriterInput: video, sourcePixelBufferAttributes: [
                kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
                kCVPixelBufferWidthKey as String: width, kCVPixelBufferHeightKey as String: height,
                kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            ])
            guard writer.canAdd(video) else { failed = true; return }
            writer.add(video)
            if withSound {
                let audio = AVAssetWriterInput(mediaType: .audio, outputSettings: [
                    AVFormatIDKey: kAudioFormatMPEG4AAC, AVSampleRateKey: 44_100, AVNumberOfChannelsKey: 1, AVEncoderBitRateKey: 64_000,
                ])
                audio.expectsMediaDataInRealTime = true
                if writer.canAdd(audio) { writer.add(audio); self.audio = audio }
            }
            guard writer.startWriting() else { failed = true; return }
            writer.startSession(atSourceTime: time)
            began = time
            heard = .now
            trace("clip: file open, sound \(audio != nil)")
            self.writer = writer
            self.video = video
            self.adaptor = adaptor
            if let stamp { stampLayer = turnedStamp(stamp, width: width, height: height) }
        } catch { failed = true }
    }

    /// Keeps the date upright when the phone was held sideways.
    private func turnedStamp(_ text: String, width: Int, height: Int) -> CIImage? {
        let sideways = abs(turn.truncatingRemainder(dividingBy: 180)) == 90
        let size = sideways ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        guard let layer = StampArt.layer(text, size: size) else { return nil }
        guard turn != 0 else { return layer }
        // Core Image counts angles the other way up from the video file, so the same sign undoes the turn.
        let turned = layer.transformed(by: .init(rotationAngle: turn * .pi / 180))
        return turned.transformed(by: .init(translationX: -turned.extent.minX, y: -turned.extent.minY))
    }
}
