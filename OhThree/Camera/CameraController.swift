import AVFoundation
import CoreImage
import Observation
import UIKit

/// Runs the phone's camera: the live picture, photos and clips.
/// Everything that touches the capture session happens on `queue`.
@Observable
final class CameraController: NSObject, @unchecked Sendable {
    enum State: Equatable { case idle, running, refused, failed(String) }

    enum CameraError: LocalizedError {
        case notReady, noPicture, clipFailed
        var errorDescription: String? {
            switch self {
            case .notReady: String(localized: "The camera isn’t ready yet. Try again in a moment.")
            case .noPicture: String(localized: "That photo didn’t come out. It didn’t count as a free try.")
            case .clipFailed: String(localized: "That clip couldn’t be saved. It didn’t count as a free try.")
            }
        }
    }

    private(set) var state: State = .idle
    private(set) var position: AVCaptureDevice.Position = .back
    private(set) var isRecording = false
    private(set) var clipSeconds = 0.0
    private(set) var hasFlash = true
    /// 1 is no zoom.
    private(set) var zoom = 1.0
    /// Steps of light added by hand. 0 leaves it to the phone.
    private(set) var brightness = 0.0
    static let zoomRange = 1.0...4.0
    static let brightnessRange = -2.0...2.0

    /// Gets every live frame, already in the chosen look. Called on the main thread.
    @ObservationIgnored var onFrame: ((CIImage) -> Void)?
    /// Called when a clip ends, also when a phone call or a full phone cuts it short.
    @ObservationIgnored var onClipEnd: ((Result<URL, Error>) -> Void)?

    @ObservationIgnored private let session = AVCaptureSession()
    @ObservationIgnored private let queue = DispatchQueue(label: "camera")
    @ObservationIgnored private let photoOutput = AVCapturePhotoOutput()
    @ObservationIgnored private let videoOutput = AVCaptureVideoDataOutput()
    @ObservationIgnored private let audioOutput = AVCaptureAudioDataOutput()
    @ObservationIgnored private var cameraInput: AVCaptureDeviceInput?
    @ObservationIgnored private var audioInput: AVCaptureDeviceInput?
    @ObservationIgnored private var rotation: AVCaptureDevice.RotationCoordinator?
    @ObservationIgnored private var isBuilt = false

    // Used on `queue` only.
    @ObservationIgnored private var recipe = CameraLook.all[0].recipe
    @ObservationIgnored private var frameCount = 0
    @ObservationIgnored private var recorder: ClipRecorder?
    @ObservationIgnored private var isFinishingClip = false
    @ObservationIgnored private var isDrawing = false
    @ObservationIgnored private var isResting = false
    @ObservationIgnored private var pendingPhoto: CheckedContinuation<CIImage, Error>?

    /// Live picture size. Enough for a phone screen and quick to work on.
    /// In Low Power Mode, or on a hot phone, it works on fewer dots. Videos never drop below their finished size.
    static func liveEdge(easy: Bool, filming: Bool) -> Double { !easy ? 1080 : filming ? 960 : 720 }

    static func shouldGoEasy(lowPower: Bool, heat: ProcessInfo.ThermalState) -> Bool {
        lowPower || heat == .serious || heat == .critical
    }

    @ObservationIgnored private var isGoingEasy = false

    override init() {
        super.init()
        let center = NotificationCenter.default
        _ = center.addObserver(forName: AVCaptureSession.runtimeErrorNotification, object: session, queue: nil) { [weak self] _ in self?.sessionFailed() }
        _ = center.addObserver(forName: AVCaptureSession.wasInterruptedNotification, object: session, queue: nil) { [weak self] _ in self?.sessionInterrupted() }
        _ = center.addObserver(forName: AVCaptureDevice.subjectAreaDidChangeNotification, object: nil, queue: nil) { [weak self] _ in self?.sceneChanged() }
    }

    func use(_ look: CameraLook, year: Int) {
        let recipe = look.recipe.taken(in: year)
        queue.async { self.recipe = recipe }
    }

    // MARK: Start and stop

    @MainActor
    func start() async {
        #if targetEnvironment(simulator)
        startDemo()
        #else
        guard await Self.allowed(.video) else { state = .refused; return }
        let result: Result<Void, Error> = await withCheckedContinuation { done in
            queue.async {
                do {
                    if !self.isBuilt { try self.build() }
                    if !self.session.isRunning { self.session.startRunning() }
                    done.resume(returning: .success(()))
                } catch { done.resume(returning: .failure(error)) }
            }
        }
        switch result {
        case .success: state = .running
        case .failure: state = .failed(String(localized: "The camera couldn’t start. Close other camera apps and try again."))
        }
        #endif
    }

    func stop() {
        endClip()
        #if targetEnvironment(simulator)
        demoTimer?.invalidate()
        demoTimer = nil
        #endif
        queue.async { if self.session.isRunning { self.session.stopRunning() } }
        if state == .running { state = .idle }
    }

    static func hasNotAsked(_ media: AVMediaType) -> Bool { AVCaptureDevice.authorizationStatus(for: media) == .notDetermined }

    static func allowed(_ media: AVMediaType) async -> Bool {
        switch AVCaptureDevice.authorizationStatus(for: media) {
        case .authorized: true
        case .notDetermined: await AVCaptureDevice.requestAccess(for: media)
        default: false
        }
    }

    private func build() throws {
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        session.sessionPreset = .photo
        session.automaticallyConfiguresApplicationAudioSession = true
        try addCamera(.back)

        guard session.canAddOutput(photoOutput), session.canAddOutput(videoOutput) else { throw CameraError.notReady }
        session.addOutput(photoOutput)
        photoOutput.maxPhotoQualityPrioritization = .balanced
        videoOutput.alwaysDiscardsLateVideoFrames = true
        videoOutput.videoSettings = [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA]
        videoOutput.setSampleBufferDelegate(self, queue: queue)
        session.addOutput(videoOutput)
        aimOutputs()
        isBuilt = true
    }

    private func addCamera(_ side: AVCaptureDevice.Position) throws {
        guard let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: side) else { throw CameraError.notReady }
        let input = try AVCaptureDeviceInput(device: device)
        if let cameraInput { session.removeInput(cameraInput) }
        guard session.canAddInput(input) else {
            if let cameraInput { session.addInput(cameraInput) }
            throw CameraError.notReady
        }
        session.addInput(input)
        cameraInput = input
        rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: nil)
        let flash = device.hasFlash
        DispatchQueue.main.async { self.hasFlash = flash }
    }

    /// The live picture is always upright, and the selfie camera acts like a mirror.
    private func aimOutputs() {
        guard let live = videoOutput.connection(with: .video) else { return }
        if live.isVideoRotationAngleSupported(90) { live.videoRotationAngle = 90 }
        if live.isVideoMirroringSupported {
            live.automaticallyAdjustsVideoMirroring = false
            live.isVideoMirrored = cameraInput?.device.position == .front
        }
    }

    func turnAround() {
        guard !isRecording else { return }
        zoom = 1
        brightness = 0
        let side: AVCaptureDevice.Position = position == .back ? .front : .back
        #if targetEnvironment(simulator)
        position = side
        #else
        queue.async {
            self.session.beginConfiguration()
            let worked = (try? self.addCamera(side)) != nil
            self.aimOutputs()
            self.session.commitConfiguration()
            if worked { DispatchQueue.main.async { self.position = side } }
        }
        #endif
    }

    // MARK: Zoom, focus and light

    func setZoom(_ wanted: Double) {
        zoom = min(max(wanted, Self.zoomRange.lowerBound), Self.zoomRange.upperBound)
        let factor = CGFloat(zoom)
        change { $0.videoZoomFactor = min(max(factor, $0.minAvailableVideoZoomFactor), $0.maxAvailableVideoZoomFactor) }
    }

    /// Focuses and measures the light at a spot on the upright picture, with both sides running from 0 to 1.
    func aim(at spot: CGPoint) {
        brightness = 0
        let isMirror = position == .front
        // The phone counts from the sensor, which lies on its side.
        let point = CGPoint(x: spot.y, y: isMirror ? spot.x : 1 - spot.x)
        change { device in
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.autoFocus) {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
            }
            if device.isExposurePointOfInterestSupported, device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposurePointOfInterest = point
                device.exposureMode = .continuousAutoExposure
            }
            device.setExposureTargetBias(0)
            // Tells us when the phone is pointed at something else.
            device.isSubjectAreaChangeMonitoringEnabled = true
        }
    }

    func setBrightness(_ wanted: Double) {
        brightness = min(max(wanted, Self.brightnessRange.lowerBound), Self.brightnessRange.upperBound)
        let light = Float(brightness)
        change { $0.setExposureTargetBias(min(max(light, $0.minExposureTargetBias), $0.maxExposureTargetBias)) }
    }

    /// Pointed at something else: the phone goes back to looking after focus and light by itself.
    private func sceneChanged() {
        DispatchQueue.main.async { self.brightness = 0 }
        change { device in
            let middle = CGPoint(x: 0.5, y: 0.5)
            if device.isFocusPointOfInterestSupported, device.isFocusModeSupported(.continuousAutoFocus) {
                device.focusPointOfInterest = middle
                device.focusMode = .continuousAutoFocus
            }
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = middle }
            if device.isExposureModeSupported(.continuousAutoExposure) { device.exposureMode = .continuousAutoExposure }
            device.setExposureTargetBias(0)
            device.isSubjectAreaChangeMonitoringEnabled = false
        }
    }

    private func change(_ settings: @escaping (AVCaptureDevice) -> Void) {
        queue.async {
            guard let device = self.cameraInput?.device, (try? device.lockForConfiguration()) != nil else { return }
            settings(device)
            device.unlockForConfiguration()
        }
    }

    // MARK: Photo

    enum Shot { case only, pose, oneAfter }

    /// Takes a plain photo, trimmed to 3:4. The look is added afterwards.
    func takePhoto(_ shot: Shot = .only, flash: FlashMode, silent: Bool) async throws -> CIImage {
        #if targetEnvironment(simulator)
        let wanted = ProcessInfo.processInfo.arguments
        if wanted.contains("-photoFails") { throw CameraError.noPicture }
        if shot == .oneAfter, wanted.contains("-secondFails") { throw CameraError.noPicture }
        if shot == .oneAfter, wanted.contains("-secondNeverComes") { try await Task.sleep(for: .seconds(600)) }
        guard let picture = demoPicture.map(zoomed) else { throw CameraError.notReady }
        // Both pictures of a pair show the same place. The second is a little closer, so the two can be told apart.
        if shot != .pose { demoIndex += 1 }
        let edge = picture.extent
        return shot == .oneAfter ? picture.cropped(to: edge.insetBy(dx: edge.width * 0.05, dy: edge.height * 0.05)) : picture
        #else
        return try await withCheckedThrowingContinuation { done in
            queue.async {
                guard self.session.isRunning, self.pendingPhoto == nil,
                      let connection = self.photoOutput.connection(with: .video) else {
                    done.resume(throwing: CameraError.notReady)
                    return
                }
                if let angle = self.rotation?.videoRotationAngleForHorizonLevelCapture, connection.isVideoRotationAngleSupported(angle) {
                    connection.videoRotationAngle = angle
                }
                if connection.isVideoMirroringSupported {
                    connection.automaticallyAdjustsVideoMirroring = false
                    connection.isVideoMirrored = self.cameraInput?.device.position == .front
                }
                let settings = AVCapturePhotoSettings()
                let wanted: AVCaptureDevice.FlashMode = switch flash { case .auto: .auto; case .on: .on; case .off: .off }
                if self.photoOutput.supportedFlashModes.contains(wanted) { settings.flashMode = wanted }
                if silent, self.photoOutput.isShutterSoundSuppressionSupported {
                    settings.isShutterSoundSuppressionEnabled = true
                }
                self.pendingPhoto = done
                self.photoOutput.capturePhoto(with: settings, delegate: self)
            }
        }
        #endif
    }

    /// The small light on the back glows for a moment, so the people in the picture know there is one more to come.
    /// On the selfie side they can read it on the screen.
    func glow(_ isOn: Bool) {
        change { device in
            guard device.hasTorch, device.isTorchAvailable else { return }
            if isOn { try? device.setTorchModeOn(level: 0.2) } else { device.torchMode = .off }
        }
    }

    // MARK: Clip

    static var isNearlyFull: Bool {
        let folder = URL(filePath: NSHomeDirectory())
        return isTooLittle(try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity)
    }

    /// Tests put a full phone here.
    @ObservationIgnored var isPhoneFull: () -> Bool = { CameraController.isNearlyFull }

    /// Not knowing how much room there is doesn't stop anyone.
    static func isTooLittle(_ room: Int?) -> Bool { room.map { $0 < 500_000_000 } ?? false }

    func startClip(stamp: String?, withSound: Bool) {
        guard !isRecording else { return }
        isRecording = true
        clipSeconds = 0
        queue.async {
            if withSound { self.addMicrophone() }
            trace("clip: microphone \(self.audioInput != nil)")
            // The selfie camera's frames are mirrored, which reverses the way they turn.
            let mirrored = self.cameraInput?.device.position == .front
            let turn = ((self.rotation?.videoRotationAngleForHorizonLevelCapture ?? 90) - 90) * (mirrored ? -1 : 1)
            self.recorder = ClipRecorder(stamp: stamp, turn: turn, withSound: withSound && self.audioInput != nil)
        }
    }

    func endClip() {
        guard isRecording else { return }
        queue.async { self.finishClip() }
    }

    private func finishClip() {
        guard !isFinishingClip else { return }
        guard let recorder else {
            DispatchQueue.main.async { self.isRecording = false }
            return
        }
        self.recorder = nil
        isFinishingClip = true
        removeMicrophone()
        recorder.finish(on: queue) { result in
            self.isFinishingClip = false
            DispatchQueue.main.async {
                self.isRecording = false
                self.onClipEnd?(result)
            }
        }
    }

    private func addMicrophone() {
        guard audioInput == nil, let mic = AVCaptureDevice.default(for: .audio),
              let input = try? AVCaptureDeviceInput(device: mic) else { return }
        session.beginConfiguration()
        defer { session.commitConfiguration() }
        guard session.canAddInput(input), session.canAddOutput(audioOutput) else { return }
        session.addInput(input)
        session.addOutput(audioOutput)
        audioOutput.setSampleBufferDelegate(self, queue: queue)
        audioInput = input
    }

    /// Taken out after every clip, so the orange microphone dot only shows while recording.
    private func removeMicrophone() {
        guard let input = audioInput else { return }
        session.beginConfiguration()
        session.removeOutput(audioOutput)
        session.removeInput(input)
        session.commitConfiguration()
        audioInput = nil
    }

    // MARK: Frames

    /// Screens that hide the live picture completely.
    enum Cover { case finishedPicture, album, settings, prices }
    /// Used on the main thread only.
    @ObservationIgnored private var covers: Set<Cover> = []

    /// Nobody sees the live picture behind another screen, so the phone doesn't draw it there. That saves battery and heat.
    func cover(_ screen: Cover, _ isOpen: Bool) {
        if isOpen { covers.insert(screen) } else { covers.remove(screen) }
        let rests = !covers.isEmpty
        queue.async { self.isResting = rests }
    }

    private func handle(_ picture: CIImage, at time: CMTime) {
        frameCount &+= 1
        if frameCount % 30 == 1 {
            isGoingEasy = Self.shouldGoEasy(lowPower: ProcessInfo.processInfo.isLowPowerModeEnabled, heat: ProcessInfo.processInfo.thermalState)
        }
        if isResting, recorder == nil { return }
        // Half the frames are enough for looking. A video gets them all.
        if isGoingEasy, recorder == nil, frameCount % 2 == 0 { return }
        let looked = LookRenderer.shared.apply(recipe, to: LookRenderer.croppedToCameraShape(picture), frame: frameCount, maxEdge: Self.liveEdge(easy: isGoingEasy, filming: recorder != nil))

        if let recorder {
            recorder.add(looked, at: time)
            let seconds = recorder.seconds
            if Int(seconds * 4) != Int(clipSeconds * 4) { DispatchQueue.main.async { self.clipSeconds = seconds } }
            // There is no time limit. A nearly full phone ends the clip while there is still room to save it.
            if recorder.hasFailed || (frameCount % 60 == 0 && isPhoneFull()) { finishClip() }
            #if targetEnvironment(simulator)
            if seconds > 3, ProcessInfo.processInfo.arguments.contains("-phoneFills") { finishClip() }
            if seconds > 3, ProcessInfo.processInfo.arguments.contains("-callComesIn") { sessionInterrupted() }
            if seconds > 3, ProcessInfo.processInfo.arguments.contains("-cameraStopsFilming") { cameraStopped() }
            #endif
        }

        // Skip a frame rather than fall behind.
        guard !isDrawing else { return }
        isDrawing = true
        DispatchQueue.main.async {
            self.onFrame?(looked)
            self.queue.async { self.isDrawing = false }
        }
    }

    private func sessionFailed() {
        #if !targetEnvironment(simulator)
        cameraStopped()
        #endif
        // The simulator has no camera. Its session only carries sound, and the Mac's video service sometimes drops it while the picture goes on.
    }

    private func cameraStopped() {
        // Keeps what was filmed until now.
        queue.async { if self.recorder != nil { self.finishClip() } }
        DispatchQueue.main.async { self.state = .failed(String(localized: "The camera stopped. Tap to start it again.")) }
    }

    private func sessionInterrupted() {
        queue.async { self.finishClip() }
    }

    // MARK: Simulator

    #if targetEnvironment(simulator)
    /// The iPhone simulator has no camera, so it shows a still picture instead.
    /// Set DEMO_PHOTO to one or more files on the Mac, split by commas. Each photo moves on to the next. None of this is in the real app.
    @ObservationIgnored private var demoTimer: Timer?
    @ObservationIgnored private var demoIndex = 0
    private var demoPicture: CIImage? { demoPictures.isEmpty ? nil : demoPictures[demoIndex % demoPictures.count] }
    @ObservationIgnored private lazy var demoPictures: [CIImage] = {
        let paths = (ProcessInfo.processInfo.environment["DEMO_PHOTO"] ?? "").split(separator: ",")
        let chosen = paths.compactMap { CIImage(contentsOf: URL(filePath: String($0))) }.map(LookRenderer.croppedToCameraShape)
        if !chosen.isEmpty { return chosen }
        let area = CGRect(x: 0, y: 0, width: 900, height: 1200)
        return CIFilter(name: "CILinearGradient", parameters: [
            "inputPoint0": CIVector(x: 0, y: 0), "inputPoint1": CIVector(x: 900, y: 1200),
            "inputColor0": CIColor(red: 0.95, green: 0.35, blue: 0.2), "inputColor1": CIColor(red: 0.2, green: 0.4, blue: 0.95),
        ])?.outputImage.map { [$0.cropped(to: area)] } ?? []
    }()

    /// Zoom and light, which a real camera does by itself.
    private func zoomed(_ picture: CIImage) -> CIImage {
        let whole = picture.extent, width = whole.width / CGFloat(zoom), height = whole.height / CGFloat(zoom)
        return picture.applyingFilter("CIExposureAdjust", parameters: [kCIInputEVKey: brightness])
            .cropped(to: CGRect(x: whole.midX - width / 2, y: whole.midY - height / 2, width: width, height: height))
    }

    @MainActor
    private func startDemo() {
        if ProcessInfo.processInfo.arguments.contains("-cameraRefused") { state = .refused; return }
        state = .running
        demoTimer?.invalidate()
        if ProcessInfo.processInfo.arguments.contains("-cameraStops") { DispatchQueue.main.asyncAfter(deadline: .now() + 2) { self.cameraStopped() } }
        // A long video in a short test: every second counts for thirty.
        let begin = CMClockGetTime(CMClockGetHostTimeClock()), isQuick = ProcessInfo.processInfo.arguments.contains("-quickClock")
        // A picture that turns to its negative and back every second, so that a clip that stands still can be told from one that plays.
        let moves = ProcessInfo.processInfo.arguments.contains("-movingPicture")
        demoTimer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, var picture = self.demoPicture.map(self.zoomed) else { return }
            // The same clock as the microphone, like on a real iPhone.
            var time = CMClockGetTime(CMClockGetHostTimeClock())
            if isQuick { time = begin + CMTimeMultiplyByFloat64(time - begin, multiplier: 30) }
            if moves, Int((time - begin).seconds) % 2 == 1 { picture = picture.applyingFilter("CIColorInvert") }
            self.queue.async { [picture] in self.handle(picture, at: time) }
        }
    }
    #endif
}

extension CameraController: AVCaptureVideoDataOutputSampleBufferDelegate, AVCaptureAudioDataOutputSampleBufferDelegate {
    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection) {
        if output === audioOutput {
            recorder?.add(sound: buffer)
        } else if let pixels = CMSampleBufferGetImageBuffer(buffer) {
            handle(CIImage(cvPixelBuffer: pixels), at: CMSampleBufferGetPresentationTimeStamp(buffer))
        }
    }
}

extension CameraController: AVCapturePhotoCaptureDelegate {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        let picture = error == nil ? photo.fileDataRepresentation().flatMap {
            CIImage(data: $0, options: [.applyOrientationProperty: true])
        } : nil
        queue.async {
            let waiting = self.pendingPhoto
            self.pendingPhoto = nil
            if let picture {
                waiting?.resume(returning: LookRenderer.croppedToCameraShape(picture))
            } else {
                waiting?.resume(throwing: error ?? CameraError.noPicture)
            }
        }
    }
}
