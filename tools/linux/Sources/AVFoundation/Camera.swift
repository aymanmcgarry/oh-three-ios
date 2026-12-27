import CoreImage
import Foundation

// The parts of an iPhone's camera, without the camera. Each one notes what it was told, and tests set what it can't do.

/// Everything a pretend iPhone has. Tests start with a new one.
public final class PretendPhone: @unchecked Sendable {
    nonisolated(unsafe) public static var now = PretendPhone()
    public let back = AVCaptureDevice(.back), front = AVCaptureDevice(.front), microphone = AVCaptureDevice(.unspecified)
    public var hasBack = true, hasFront = true, hasMicrophone = true
    public var answers: [AVMediaType: AVAuthorizationStatus] = [.video: .authorized, .audio: .authorized]
    public var saysYes = true
    public var asked: [AVMediaType] = []
    public var refusesInputs: Set<AVCaptureDevice.Position> = []
    public var refusesOutputs: Set<String> = []
    public var session: AVCaptureSession?
    /// Which way the phone is held.
    public var angle: CGFloat = 90
    public init() {}
}

public enum AVAuthorizationStatus: Sendable { case notDetermined, restricted, denied, authorized }

public final class AVCaptureDevice: @unchecked Sendable {
    public enum Position: Sendable { case unspecified, back, front }
    public enum DeviceType { case builtInWideAngleCamera }
    public enum FlashMode: Sendable { case off, on, auto }
    public enum TorchMode { case off, on, auto }
    public enum FocusMode { case locked, autoFocus, continuousAutoFocus }
    public enum ExposureMode { case locked, continuousAutoExposure }
    public static let subjectAreaDidChangeNotification = Notification.Name("subject")
    public let position: Position
    public init(_ position: Position) { self.position = position; hasFlash = position == .back }
    public static func `default`(_ type: DeviceType, for media: AVMediaType, position: Position) -> AVCaptureDevice? {
        let phone = PretendPhone.now
        return position == .back ? (phone.hasBack ? phone.back : nil) : (phone.hasFront ? phone.front : nil)
    }
    public static func `default`(for media: AVMediaType) -> AVCaptureDevice? { PretendPhone.now.hasMicrophone && media == .audio ? PretendPhone.now.microphone : nil }
    public static func authorizationStatus(for media: AVMediaType) -> AVAuthorizationStatus { PretendPhone.now.answers[media]! }
    public static func requestAccess(for media: AVMediaType) async -> Bool {
        PretendPhone.now.asked.append(media)
        PretendPhone.now.answers[media] = PretendPhone.now.saysYes ? .authorized : .denied
        return PretendPhone.now.saysYes
    }

    public var hasFlash: Bool
    /// Everything it was told since the last look, in words.
    public var told: [String] = []
    public private(set) var isLocked = false
    public var isBusy = false
    public func lockForConfiguration() throws { if isBusy { throw CocoaError(.featureUnsupported) }; isLocked = true }
    public func unlockForConfiguration() { isLocked = false }
    /// Apple ends the app when a setting is changed without asking first.
    private func change(_ words: String) { precondition(isLocked, "changed without the lock: \(words)"); told.append(words) }

    public var minAvailableVideoZoomFactor: CGFloat = 1, maxAvailableVideoZoomFactor: CGFloat = 16
    public var videoZoomFactor: CGFloat = 1 { didSet { change("zoom \(videoZoomFactor)") } }
    public var isFocusPointOfInterestSupported = true, isExposurePointOfInterestSupported = true
    public var focusModes: [FocusMode] = [.autoFocus, .continuousAutoFocus], exposureModes: [ExposureMode] = [.continuousAutoExposure]
    public func isFocusModeSupported(_ mode: FocusMode) -> Bool { focusModes.contains(mode) }
    public func isExposureModeSupported(_ mode: ExposureMode) -> Bool { exposureModes.contains(mode) }
    public var focusPointOfInterest = CGPoint.zero { didSet { precondition(isFocusPointOfInterestSupported); change("focus at \(focusPointOfInterest.x) \(focusPointOfInterest.y)") } }
    public var focusMode = FocusMode.locked { didSet { precondition(focusModes.contains(focusMode)); change("\(focusMode)") } }
    public var exposurePointOfInterest = CGPoint.zero { didSet { precondition(isExposurePointOfInterestSupported); change("light at \(exposurePointOfInterest.x) \(exposurePointOfInterest.y)") } }
    public var exposureMode = ExposureMode.locked { didSet { precondition(exposureModes.contains(exposureMode)); change("\(exposureMode)") } }
    public var minExposureTargetBias: Float = -8, maxExposureTargetBias: Float = 8
    public func setExposureTargetBias(_ steps: Float) { change("light \(steps)") }
    public var isSubjectAreaChangeMonitoringEnabled = false { didSet { change("watching \(isSubjectAreaChangeMonitoringEnabled)") } }
    public var hasTorch = true, isTorchAvailable = true
    public func setTorchModeOn(level: Float) throws { precondition(hasTorch); change("torch \(level)") }
    public var torchMode = TorchMode.off { didSet { precondition(hasTorch); change("torch \(torchMode)") } }

    public final class RotationCoordinator {
        public init(device: AVCaptureDevice, previewLayer: Any?) {}
        public var videoRotationAngleForHorizonLevelCapture: CGFloat { PretendPhone.now.angle }
    }
}

public class AVCaptureInput {}
public final class AVCaptureDeviceInput: AVCaptureInput {
    public let device: AVCaptureDevice
    public init(device: AVCaptureDevice) throws { self.device = device }
}

public class AVCaptureOutput {
    public init() {}
    public let link = AVCaptureConnection()
    var isPlugged = false
    public func connection(with media: AVMediaType) -> AVCaptureConnection? { isPlugged ? link : nil }
}
public final class AVCaptureConnection {
    public var angles: [CGFloat] = [0, 90, 180, 270]
    public func isVideoRotationAngleSupported(_ angle: CGFloat) -> Bool { angles.contains(angle) }
    public var videoRotationAngle: CGFloat = 0 { didSet { precondition(angles.contains(videoRotationAngle)) } }
    public var isVideoMirroringSupported = true
    public var automaticallyAdjustsVideoMirroring = true
    /// Apple ends the app when both are used.
    public var isVideoMirrored = false { didSet { precondition(isVideoMirroringSupported && !automaticallyAdjustsVideoMirroring) } }
}

public final class AVCaptureSession: NSObject, @unchecked Sendable {
    public enum Preset { case high, photo }
    public static let runtimeErrorNotification = Notification.Name("error"), wasInterruptedNotification = Notification.Name("interrupted")
    public var sessionPreset = Preset.high
    public var automaticallyConfiguresApplicationAudioSession = false
    public private(set) var inputs: [AVCaptureInput] = [], outputs: [AVCaptureOutput] = []
    public private(set) var isRunning = false
    public private(set) var changes = 0, starts = 0, open = 0
    public override init() { super.init(); PretendPhone.now.session = self }
    public func beginConfiguration() { open += 1; changes += 1 }
    public func commitConfiguration() { precondition(open > 0); open -= 1 }
    public func canAddInput(_ input: AVCaptureInput) -> Bool {
        guard let device = (input as? AVCaptureDeviceInput)?.device, !PretendPhone.now.refusesInputs.contains(device.position) else { return false }
        // One camera at a time.
        return device.position == .unspecified || !inputs.contains { ($0 as? AVCaptureDeviceInput)?.device.position != .unspecified }
    }
    public func addInput(_ input: AVCaptureInput) { precondition(canAddInput(input)); inputs.append(input) }
    public func removeInput(_ input: AVCaptureInput) { inputs.removeAll { $0 === input } }
    public func canAddOutput(_ output: AVCaptureOutput) -> Bool { !PretendPhone.now.refusesOutputs.contains("\(type(of: output))") && !outputs.contains { $0 === output } }
    public func addOutput(_ output: AVCaptureOutput) { precondition(canAddOutput(output)); outputs.append(output); output.isPlugged = true }
    public func removeOutput(_ output: AVCaptureOutput) { outputs.removeAll { $0 === output }; output.isPlugged = false }
    public func startRunning() { precondition(open == 0); isRunning = true; starts += 1 }
    public func stopRunning() { isRunning = false }
}

// MARK: Frames and sound

public final class CVPixelBuffer { public let name: String; public init(name: String) { self.name = name } }
public final class CMSampleBuffer: @unchecked Sendable {
    let time: CMTime, pixels: CVPixelBuffer?
    /// Without a name it is sound.
    public init(_ name: String?, at seconds: Double) { time = CMTime(seconds: seconds); pixels = name.map(CVPixelBuffer.init) }
}
public func CMSampleBufferGetImageBuffer(_ buffer: CMSampleBuffer) -> CVPixelBuffer? { buffer.pixels }
public func CMSampleBufferGetPresentationTimeStamp(_ buffer: CMSampleBuffer) -> CMTime { buffer.time }
public let kCVPixelBufferPixelFormatTypeKey = "format", kCVPixelFormatType_32BGRA: UInt32 = 1
extension CIImage { public convenience init(cvPixelBuffer: CVPixelBuffer) { self.init(name: cvPixelBuffer.name) } }

public protocol AVCaptureVideoDataOutputSampleBufferDelegate: AnyObject {
    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection)
}
public protocol AVCaptureAudioDataOutputSampleBufferDelegate: AnyObject {
    func captureOutput(_ output: AVCaptureOutput, didOutput buffer: CMSampleBuffer, from connection: AVCaptureConnection)
}
public final class AVCaptureVideoDataOutput: AVCaptureOutput {
    public var alwaysDiscardsLateVideoFrames = false
    public var videoSettings: [String: Any] = [:]
    weak var delegate: AVCaptureVideoDataOutputSampleBufferDelegate?
    public var queue: DispatchQueue?
    public func setSampleBufferDelegate(_ delegate: AVCaptureVideoDataOutputSampleBufferDelegate?, queue: DispatchQueue?) { self.delegate = delegate; self.queue = queue }
    public func deliver(_ name: String, at seconds: Double) { queue!.sync { delegate?.captureOutput(self, didOutput: CMSampleBuffer(name, at: seconds), from: link) } }
}
public final class AVCaptureAudioDataOutput: AVCaptureOutput {
    weak var delegate: AVCaptureAudioDataOutputSampleBufferDelegate?
    public var queue: DispatchQueue?
    public func setSampleBufferDelegate(_ delegate: AVCaptureAudioDataOutputSampleBufferDelegate?, queue: DispatchQueue?) { self.delegate = delegate; self.queue = queue }
    public func deliver(at seconds: Double) { queue!.sync { delegate?.captureOutput(self, didOutput: CMSampleBuffer(nil, at: seconds), from: link) } }
}

// MARK: Photos

public final class AVCapturePhotoSettings {
    public init() {}
    public var flashMode = AVCaptureDevice.FlashMode.off
    public var isShutterSoundSuppressionEnabled = false
}
public final class AVCapturePhoto {
    let data: Data?
    public init(_ words: String?) { data = words.map { Data($0.utf8) } }
    public func fileDataRepresentation() -> Data? { data }
}
public protocol AVCapturePhotoCaptureDelegate: AnyObject {
    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?)
}
public final class AVCapturePhotoOutput: AVCaptureOutput {
    public enum Quality { case speed, balanced, quality }
    public var maxPhotoQualityPrioritization = Quality.speed
    public var supportedFlashModes: [AVCaptureDevice.FlashMode] = [.off, .on, .auto]
    public var isShutterSoundSuppressionSupported = true
    public private(set) var taken: [AVCapturePhotoSettings] = []
    /// What comes back. Nothing yet when it is empty.
    public var gives: (photo: AVCapturePhoto, error: Error?)? = (AVCapturePhoto("photo"), nil)
    public private(set) var waiting: AVCapturePhotoCaptureDelegate?
    public func capturePhoto(with settings: AVCapturePhotoSettings, delegate: AVCapturePhotoCaptureDelegate) {
        precondition(settings.flashMode == .off || supportedFlashModes.contains(settings.flashMode))
        taken.append(settings)
        if let gives { delegate.photoOutput(self, didFinishProcessingPhoto: gives.photo, error: gives.error) } else { waiting = delegate }
    }
}
