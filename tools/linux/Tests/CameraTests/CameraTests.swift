import AVFoundation
import CoreImage
import XCTest
@testable import OhThreeCamera

/// The camera as it runs on a real iPhone, with every part of the iPhone played by AVFoundation/Camera.swift.
@MainActor
final class CameraTests: XCTestCase {
    private var phone: PretendPhone { PretendPhone.now }
    private var session: AVCaptureSession { phone.session! }
    private var live: AVCaptureVideoDataOutput { session.outputs.compactMap { $0 as? AVCaptureVideoDataOutput }.first! }
    private var photos: AVCapturePhotoOutput { session.outputs.compactMap { $0 as? AVCapturePhotoOutput }.first! }
    private var sound: AVCaptureAudioDataOutput? { session.outputs.compactMap { $0 as? AVCaptureAudioDataOutput }.first }
    private var sides: [AVCaptureDevice.Position] { session.inputs.compactMap { ($0 as? AVCaptureDeviceInput)?.device.position } }

    private func fresh() {
        PretendPhone.now = PretendPhone()
        ClipRecorder.all = []; ClipRecorder.fails = false; ClipRecorder.isSlow = false
        ProcessInfo.isTired = false; ProcessInfo.heat = .nominal
    }

    private func started() async -> CameraController {
        fresh()
        let camera = CameraController()
        await camera.start()
        return camera
    }

    /// Lets everything that waits on the camera's queue and on the screen happen.
    private func settle() async { for _ in 0..<6 { try? await Task.sleep(for: .milliseconds(4)) } }

    // MARK: Start and stop

    func testStarting() async {
        fresh()
        let camera = CameraController()
        XCTAssertEqual(camera.state, .idle)
        XCTAssertEqual(camera.position, .back)
        XCTAssertFalse(camera.isRecording); XCTAssertEqual(camera.clipSeconds, 0)
        XCTAssertEqual(camera.zoom, 1); XCTAssertEqual(camera.brightness, 0)
        XCTAssertTrue(camera.hasFlash)
        await camera.start()
        XCTAssertEqual(camera.state, .running)
        XCTAssertTrue(session.isRunning)
        XCTAssertEqual(session.sessionPreset, .photo)
        XCTAssertTrue(session.automaticallyConfiguresApplicationAudioSession)
        XCTAssertEqual(session.open, 0, "every change was finished")
        XCTAssertEqual(sides, [.back])
        XCTAssertEqual(session.outputs.count, 2, "no microphone before there is a video")
        XCTAssertEqual(photos.maxPhotoQualityPrioritization, .balanced)
        XCTAssertTrue(live.alwaysDiscardsLateVideoFrames)
        XCTAssertEqual(live.videoSettings[kCVPixelBufferPixelFormatTypeKey] as? UInt32, kCVPixelFormatType_32BGRA)
        XCTAssertEqual(live.link.videoRotationAngle, 90, "upright")
        XCTAssertFalse(live.link.isVideoMirrored); XCTAssertFalse(live.link.automaticallyAdjustsVideoMirroring)

        await camera.start()
        XCTAssertEqual(session.starts, 1, "already running"); XCTAssertEqual(session.changes, 1, "and already built")
        camera.stop()
        await settle()
        XCTAssertFalse(session.isRunning); XCTAssertEqual(camera.state, .idle)
        await camera.start()
        XCTAssertTrue(session.isRunning); XCTAssertEqual(session.starts, 2); XCTAssertEqual(session.changes, 1)
    }

    func testPermission() async {
        fresh()
        phone.answers[.video] = .notDetermined
        XCTAssertTrue(CameraController.hasNotAsked(.video)); XCTAssertFalse(CameraController.hasNotAsked(.audio))
        let yes = CameraController()
        await yes.start()
        XCTAssertEqual(phone.asked, [.video]); XCTAssertEqual(yes.state, .running)
        for answer in [AVAuthorizationStatus.notDetermined, .denied, .restricted] {
            fresh()
            phone.answers[.video] = answer; phone.saysYes = false
            let camera = CameraController()
            await camera.start()
            XCTAssertEqual(camera.state, .refused); XCTAssertFalse(session.isRunning)
            camera.stop()
            XCTAssertEqual(camera.state, .refused, "still refused after the app was closed")
        }
    }

    func testAPhoneWhoseCameraDoesNotStart() async {
        let breaks: [(PretendPhone) -> Void] = [{ $0.hasBack = false }, { $0.refusesInputs = [.back] }, { $0.refusesOutputs = ["AVCapturePhotoOutput"] }, { $0.refusesOutputs = ["AVCaptureVideoDataOutput"] }]
        for fault in breaks {
            fresh()
            fault(phone)
            let camera = CameraController()
            await camera.start()
            XCTAssertEqual(camera.state, .failed("The camera couldn’t start. Close other camera apps and try again."))
            XCTAssertEqual(session.open, 0); XCTAssertFalse(session.isRunning)
        }
    }

    func testPhonesThatCannotTurnThePicture() async {
        fresh()
        let camera = CameraController()
        await camera.start()
        live.link.angles = [0]; live.link.isVideoMirroringSupported = false
        photos.link.angles = [0]; photos.link.isVideoMirroringSupported = false
        camera.turnAround()
        await settle()
        XCTAssertEqual(camera.position, .front)
        _ = try? await camera.takePhoto(flash: .off, silent: false)
        XCTAssertEqual(photos.taken.count, 1)
        XCTAssertTrue(photos.link.automaticallyAdjustsVideoMirroring)
    }

    func testTurningAround() async {
        let camera = await started()
        await settle()
        XCTAssertTrue(camera.hasFlash)
        camera.setZoom(3); camera.setBrightness(1)
        camera.turnAround()
        XCTAssertEqual(camera.zoom, 1); XCTAssertEqual(camera.brightness, 0)
        await settle()
        XCTAssertEqual(camera.position, .front); XCTAssertEqual(sides, [.front]); XCTAssertEqual(session.open, 0)
        XCTAssertFalse(camera.hasFlash, "the selfie side has none")
        XCTAssertTrue(live.link.isVideoMirrored, "the selfie camera is a mirror")
        _ = try? await camera.takePhoto(flash: .off, silent: false)
        XCTAssertTrue(photos.link.isVideoMirrored)
        camera.turnAround()
        await settle()
        XCTAssertEqual(camera.position, .back); XCTAssertEqual(sides, [.back]); XCTAssertTrue(camera.hasFlash)
        XCTAssertFalse(live.link.isVideoMirrored)
        _ = try? await camera.takePhoto(flash: .off, silent: false)
        XCTAssertFalse(photos.link.isVideoMirrored)

        // The other camera can't be used: the first one stays.
        for fault in [{ $0.hasFront = false }, { $0.hasFront = true; $0.refusesInputs = [.front] }] as [(PretendPhone) -> Void] {
            fault(phone)
            camera.turnAround()
            await settle()
            XCTAssertEqual(camera.position, .back); XCTAssertEqual(sides, [.back]); XCTAssertEqual(session.open, 0)
        }
    }

    // MARK: Zoom, focus and light

    func testZoomAndLight() async {
        let camera = await started()
        camera.setZoom(2.5); camera.setZoom(90); camera.setZoom(0.1)
        await settle()
        XCTAssertEqual(phone.back.told, ["zoom 2.5", "zoom 4.0", "zoom 1.0"]); XCTAssertEqual(camera.zoom, 1)
        phone.back.told = []
        phone.back.maxAvailableVideoZoomFactor = 2; phone.back.minAvailableVideoZoomFactor = 1.5
        camera.setZoom(3); camera.setZoom(1)
        await settle()
        XCTAssertEqual(phone.back.told, ["zoom 2.0", "zoom 1.5"], "no more than this camera can do")
        phone.back.told = []
        camera.setBrightness(1.5); camera.setBrightness(9); XCTAssertEqual(camera.brightness, 2)
        camera.setBrightness(-9); XCTAssertEqual(camera.brightness, -2)
        phone.back.minExposureTargetBias = -1; phone.back.maxExposureTargetBias = 1
        await settle()
        phone.back.told = []
        camera.setBrightness(2); camera.setBrightness(-2)
        await settle()
        XCTAssertEqual(phone.back.told, ["light 1.0", "light -1.0"])
        phone.back.isBusy = true; phone.back.told = []
        camera.setZoom(2)
        await settle()
        XCTAssertEqual(phone.back.told, [], "another app holds the camera")
        XCTAssertFalse(phone.back.isLocked)
    }

    func testAiming() async {
        let camera = await started()
        camera.setBrightness(1)
        await settle()
        phone.back.told = []
        camera.aim(at: CGPoint(x: 0.25, y: 0.125))
        XCTAssertEqual(camera.brightness, 0, "a new spot starts fresh")
        await settle()
        // The sensor lies on its side.
        XCTAssertEqual(phone.back.told, ["focus at 0.125 0.75", "autoFocus", "light at 0.125 0.75", "continuousAutoExposure", "light 0.0", "watching true"])
        XCTAssertFalse(phone.back.isLocked)

        phone.back.told = []; phone.back.focusModes = [.continuousAutoFocus]; phone.back.exposureModes = []
        camera.aim(at: .zero)
        await settle()
        XCTAssertEqual(phone.back.told, ["light 0.0", "watching true"], "a camera that can't is not asked")
        phone.back.told = []; phone.back.focusModes = [.autoFocus]; phone.back.exposureModes = [.continuousAutoExposure]
        phone.back.isFocusPointOfInterestSupported = false; phone.back.isExposurePointOfInterestSupported = false
        camera.aim(at: .zero)
        await settle()
        XCTAssertEqual(phone.back.told, ["light 0.0", "watching true"])

        camera.turnAround()
        await settle()
        phone.front.told = []
        camera.aim(at: CGPoint(x: 0.25, y: 0.125))
        await settle()
        XCTAssertTrue(phone.front.told.contains("focus at 0.125 0.25"), "the selfie side is a mirror")
    }

    func testPointingAtSomethingElse() async {
        let camera = await started()
        camera.aim(at: .zero); camera.setBrightness(1)
        await settle()
        phone.back.told = []
        NotificationCenter.default.post(name: AVCaptureDevice.subjectAreaDidChangeNotification, object: phone.back)
        await settle()
        XCTAssertEqual(camera.brightness, 0)
        XCTAssertEqual(phone.back.told, ["focus at 0.5 0.5", "continuousAutoFocus", "light at 0.5 0.5", "continuousAutoExposure", "light 0.0", "watching false"])
        phone.back.told = []; phone.back.focusModes = [.autoFocus]; phone.back.exposureModes = []; phone.back.isExposurePointOfInterestSupported = false
        NotificationCenter.default.post(name: AVCaptureDevice.subjectAreaDidChangeNotification, object: phone.back)
        await settle()
        XCTAssertEqual(phone.back.told, ["light 0.0", "watching false"])
        phone.back.told = []; phone.back.focusModes = [.continuousAutoFocus]; phone.back.isFocusPointOfInterestSupported = false
        NotificationCenter.default.post(name: AVCaptureDevice.subjectAreaDidChangeNotification, object: phone.back)
        await settle()
        XCTAssertEqual(phone.back.told, ["light 0.0", "watching false"])
    }

    func testTheGlow() async {
        let camera = await started()
        camera.glow(true); camera.glow(false)
        await settle()
        XCTAssertEqual(phone.back.told, ["torch 0.2", "torch off"])
        phone.back.told = []; phone.back.isTorchAvailable = false
        camera.glow(true)
        await settle()
        XCTAssertEqual(phone.back.told, [], "too hot for the light")
        phone.back.isTorchAvailable = true; phone.back.hasTorch = false
        camera.glow(true); camera.glow(false)
        await settle()
        XCTAssertEqual(phone.back.told, [])
    }

    // MARK: Photos

    func testAPhoto() async throws {
        let camera = await started()
        phone.angle = 180
        let picture = try await camera.takePhoto(flash: .auto, silent: false)
        XCTAssertEqual(picture.name, "photo upright 3:4")
        XCTAssertEqual(photos.link.videoRotationAngle, 180, "turned like the phone")
        XCTAssertFalse(photos.link.automaticallyAdjustsVideoMirroring)
        XCTAssertFalse(photos.taken[0].isShutterSoundSuppressionEnabled)
        phone.angle = 45
        _ = try await camera.takePhoto(flash: .on, silent: true)
        XCTAssertEqual(photos.link.videoRotationAngle, 180, "an angle this phone doesn't know changes nothing")
        XCTAssertTrue(photos.taken[1].isShutterSoundSuppressionEnabled)
        _ = try await camera.takePhoto(flash: .off, silent: false)
        XCTAssertEqual(photos.taken.map(\.flashMode), [.auto, .on, .off])
        photos.supportedFlashModes = [.off]; photos.isShutterSoundSuppressionSupported = false
        _ = try await camera.takePhoto(flash: .on, silent: true)
        XCTAssertEqual(photos.taken[3].flashMode, .off)
        XCTAssertFalse(photos.taken[3].isShutterSoundSuppressionEnabled, "some countries always play it")
    }

    func testPhotosThatFail() async {
        func says(_ work: () async throws -> CIImage) async -> String {
            do { return try await work().name } catch { return (error as? CameraController.CameraError)?.errorDescription ?? "\((error as NSError).code)" }
        }
        fresh()
        let camera = CameraController()
        let early = await says { try await camera.takePhoto(flash: .off, silent: false) }
        XCTAssertEqual(early, "The camera isn’t ready yet. Try again in a moment.")
        await camera.start()
        for (give, words) in [((AVCapturePhoto(nil), nil), "That photo didn’t come out. It didn’t count as a free try."),
                              ((AVCapturePhoto("not a picture"), nil), "That photo didn’t come out. It didn’t count as a free try."),
                              ((AVCapturePhoto("photo"), CocoaError(.fileWriteOutOfSpace)), "640")] as [((AVCapturePhoto, Error?), String)] {
            photos.gives = give
            let said = await says { try await camera.takePhoto(flash: .off, silent: false) }
            XCTAssertEqual(said, words)
        }
        XCTAssertEqual(CameraController.CameraError.clipFailed.errorDescription, "That clip couldn’t be saved. It didn’t count as a free try.")

        // One at a time, and the one that waits still gets its picture.
        photos.gives = nil
        let output = photos
        let first = Task { try await camera.takePhoto(flash: .off, silent: false) }
        await settle()
        let second = await says { try await camera.takePhoto(flash: .off, silent: false) }
        XCTAssertEqual(second, "The camera isn’t ready yet. Try again in a moment.")
        XCTAssertEqual(output.taken.count, 4)
        output.waiting?.photoOutput(output, didFinishProcessingPhoto: AVCapturePhoto("photo late"), error: nil)
        let late = try? await first.value
        XCTAssertEqual(late?.name, "photo late upright 3:4")
        output.gives = (AVCapturePhoto("photo"), nil)
        let next = await says { try await camera.takePhoto(flash: .off, silent: false) }
        XCTAssertEqual(next, "photo upright 3:4")
    }

    // MARK: Clips

    /// Frames with made-up times, so ten minutes pass in a moment.
    private func film(_ camera: CameraController, _ seconds: [Double]) async {
        for second in seconds { live.deliver("frame", at: 1000 + second); await settle() }
    }

    func testTheCounterRunsOnPastAMinute() async {
        let camera = await started()
        camera.startClip(stamp: nil, withSound: false)
        await film(camera, [0])
        XCTAssertEqual(camera.clipSeconds, 0)
        for second in [0.5, 1, 9.75, 59.5, 60, 61, 75, 119, 121, 599, 3599, 3601, 7322] {
            await film(camera, [second])
            XCTAssertEqual(camera.clipSeconds, second, accuracy: 0.26)
        }
        await film(camera, [7322.05])
        XCTAssertEqual(camera.clipSeconds, 7322, "the screen isn't drawn for every frame")
        await film(camera, [7322.25])
        XCTAssertEqual(camera.clipSeconds, 7322.25, "but four times a second")
        camera.endClip()
        await settle()
        camera.startClip(stamp: nil, withSound: false)
        XCTAssertEqual(camera.clipSeconds, 0, "the next one starts at 0")
    }

    func testAClip() async {
        let camera = await started()
        var ends: [String] = []
        camera.onClipEnd = { ends.append((try? $0.get().lastPathComponent) ?? "failed") }
        camera.endClip()
        await settle()
        XCTAssertEqual(ends, [], "nothing to end")
        camera.startClip(stamp: "'03 12 27", withSound: true)
        XCTAssertTrue(camera.isRecording)
        camera.startClip(stamp: "again", withSound: true)
        await settle()
        XCTAssertEqual(ClipRecorder.all.count, 1)
        let clip = ClipRecorder.all[0]
        XCTAssertEqual(clip.stamp, "'03 12 27"); XCTAssertTrue(clip.withSound); XCTAssertEqual(clip.turn, 0)
        XCTAssertEqual(sides, [.back, .unspecified], "the microphone is in"); XCTAssertEqual(session.open, 0)
        camera.turnAround()
        await settle()
        XCTAssertEqual(sides, [.back, .unspecified], "not while filming"); XCTAssertEqual(camera.position, .back)
        await film(camera, [0, 0.1, 0.2])
        sound!.deliver(at: 1000.1)
        XCTAssertEqual(clip.times, [1000, 1000.1, 1000.2]); XCTAssertEqual(clip.sounds, 1)
        camera.endClip()
        await settle()
        XCTAssertFalse(camera.isRecording); XCTAssertEqual(ends, ["clip.mov"]); XCTAssertEqual(clip.ends, 1)
        XCTAssertEqual(sides, [.back], "the microphone is out again, so its orange dot goes"); XCTAssertNil(sound); XCTAssertEqual(session.open, 0)
        await film(camera, [1])
        XCTAssertEqual(clip.times.count, 3)

        ClipRecorder.fails = true
        camera.startClip(stamp: nil, withSound: true)
        await settle()
        XCTAssertTrue(ClipRecorder.all[1].withSound, "the microphone goes in a second time"); XCTAssertEqual(sides, [.back, .unspecified]); XCTAssertNotNil(sound)
        XCTAssertNil(ClipRecorder.all[1].stamp)
        camera.endClip()
        await settle()
        XCTAssertEqual(ends, ["clip.mov", "failed"]); XCTAssertFalse(camera.isRecording)
    }

    func testClipsWithoutSound() async {
        for fault in [{ _ in }, { $0.hasMicrophone = false }, { $0.refusesInputs = [.unspecified] }, { $0.refusesOutputs = ["AVCaptureAudioDataOutput"] }] as [(PretendPhone) -> Void] {
            let camera = await started()
            fault(phone)
            let wanted = !phone.hasMicrophone || !phone.refusesInputs.isEmpty || !phone.refusesOutputs.isEmpty
            camera.startClip(stamp: nil, withSound: wanted)
            await settle()
            XCTAssertFalse(ClipRecorder.all[0].withSound); XCTAssertEqual(sides, [.back]); XCTAssertNil(sound); XCTAssertEqual(session.open, 0)
            camera.endClip()
            await settle()
            XCTAssertFalse(camera.isRecording)
        }
    }

    func testHowThePhoneIsHeld() async {
        for (angle, isSelfie, turn) in [(90, false, 0), (180, false, 90), (0, false, -90), (180, true, -90), (0, true, 90)] as [(CGFloat, Bool, CGFloat)] {
            let camera = await started()
            if isSelfie { camera.turnAround(); await settle() }
            phone.angle = angle
            camera.startClip(stamp: nil, withSound: false)
            await settle()
            XCTAssertEqual(ClipRecorder.all[0].turn, turn, "\(angle) \(isSelfie)")
        }
        // Before the camera was built, nobody knows.
        fresh()
        let camera = CameraController()
        phone.angle = 0
        camera.startClip(stamp: nil, withSound: false)
        await settle()
        XCTAssertEqual(ClipRecorder.all[0].turn, 0)
    }

    /// A call, a camera that stops, a full phone, or closing the app: each ends the clip once and keeps it.
    func testClipsThatAreCutShort() async {
        let ways: [(CameraController) -> Void] = [
            { _ in NotificationCenter.default.post(name: AVCaptureSession.wasInterruptedNotification, object: PretendPhone.now.session) },
            { _ in NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: PretendPhone.now.session) },
            { $0.stop() },
            { _ in ClipRecorder.all[0].hasFailed = true },
        ]
        for (i, way) in ways.enumerated() {
            let camera = await started()
            var ends = 0
            camera.onClipEnd = { _ in ends += 1 }
            ClipRecorder.isSlow = true
            camera.startClip(stamp: nil, withSound: true)
            await film(camera, [0, 1])
            way(camera)
            if i == 3 { live.deliver("frame", at: 1002) }
            await settle()
            XCTAssertEqual(ClipRecorder.all[0].ends, 1, "it ends by itself")
            camera.endClip()
            await settle()
            XCTAssertTrue(camera.isRecording, "still writing \(i)"); XCTAssertEqual(ends, 0)
            XCTAssertEqual(ClipRecorder.all[0].ends, 1)
            ClipRecorder.all[0].end?()
            await settle()
            XCTAssertFalse(camera.isRecording); XCTAssertEqual(ends, 1, "\(i)")
            XCTAssertEqual(camera.state, i == 1 ? .failed("The camera stopped. Tap to start it again.") : i == 2 ? .idle : .running)
            ClipRecorder.isSlow = false
            await camera.start()
            camera.startClip(stamp: nil, withSound: false)
            await settle()
            camera.endClip()
            await settle()
            XCTAssertEqual(ends, 2, "the next one works")
        }
        // A camera that stops while nobody films has nothing to save.
        let camera = await started()
        camera.onClipEnd = { _ in XCTFail("no clip") }
        NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: session)
        await settle()
        XCTAssertEqual(camera.state, .failed("The camera stopped. Tap to start it again."))
        // A call while nobody films doesn't start or save anything.
        let idle = await started()
        idle.onClipEnd = { _ in XCTFail("no clip") }
        NotificationCenter.default.post(name: AVCaptureSession.wasInterruptedNotification, object: session)
        await settle()
        XCTAssertFalse(idle.isRecording); XCTAssertEqual(idle.state, .running)
        // Another app's trouble is not ours.
        let other = await started()
        NotificationCenter.default.post(name: AVCaptureSession.runtimeErrorNotification, object: NSObject())
        await settle()
        XCTAssertEqual(other.state, .running)
    }

    /// Stopped before the first frame, in the same breath.
    func testStoppingAtOnce() async {
        let camera = await started()
        camera.startClip(stamp: nil, withSound: false)
        camera.endClip(); camera.endClip()
        await settle()
        XCTAssertFalse(camera.isRecording); XCTAssertEqual(ClipRecorder.all[0].ends, 1)
        // No clip is left, and the button doesn't hang.
        camera.startClip(stamp: nil, withSound: false)
        await settle()
        XCTAssertTrue(camera.isRecording); XCTAssertEqual(ClipRecorder.all.count, 2)
    }

    func testAFullPhone() {
        XCTAssertFalse(CameraController.isTooLittle(nil))
        XCTAssertTrue(CameraController.isTooLittle(0)); XCTAssertTrue(CameraController.isTooLittle(499_999_999))
        XCTAssertFalse(CameraController.isTooLittle(500_000_000)); XCTAssertFalse(CameraController.isTooLittle(64_000_000_000))
        XCTAssertFalse(CameraController.isNearlyFull)
    }

    func testAPhoneThatFillsUpEndsTheClip() async {
        let camera = await started()
        var ends = 0, looks = 0
        camera.onClipEnd = { _ in ends += 1 }
        camera.startClip(stamp: nil, withSound: false)
        await film(camera, (0..<70).map(Double.init))
        XCTAssertEqual(ends, 0, "there is room")
        camera.isPhoneFull = { looks += 1; return true }
        await film(camera, (70..<119).map(Double.init))
        XCTAssertEqual(ends, 0); XCTAssertEqual(looks, 0, "looks only once in a while, because looking takes time")
        await film(camera, [119])
        XCTAssertEqual(ends, 1); XCTAssertEqual(ClipRecorder.all[0].times.count, 120)
    }

    // MARK: Frames

    func testTheLivePicture() async {
        let camera = await started()
        var seen: [String] = []
        camera.onFrame = { seen.append($0.name) }
        await film(camera, [0])
        XCTAssertEqual(seen, ["frame 3:4, frame 1, 1080, pocket"])
        camera.use(CameraLook.look(.beach), year: 1998)
        await film(camera, [1])
        XCTAssertEqual(seen.last, "frame 3:4, frame 2, 1080, beach")
        // Two frames before the screen was drawn: the second is skipped, so the picture never falls behind.
        live.deliver("a", at: 2); live.deliver("b", at: 3)
        await settle()
        XCTAssertEqual(seen.count, 3); XCTAssertTrue(seen[2].hasPrefix("a "))
        await film(camera, [4])
        XCTAssertEqual(seen.count, 4)
    }

    /// Behind another screen nothing is drawn, but a video goes on.
    func testRestingBehindOtherScreens() async {
        let camera = await started()
        var seen = 0
        camera.onFrame = { _ in seen += 1 }
        camera.cover(.album, true); camera.cover(.prices, true); camera.cover(.prices, false)
        await film(camera, [0, 1])
        XCTAssertEqual(seen, 0)
        camera.startClip(stamp: nil, withSound: false)
        await film(camera, [2])
        XCTAssertEqual(ClipRecorder.all[0].times.count, 1)
        camera.endClip()
        await settle()
        camera.cover(.album, false)
        seen = 0
        await film(camera, [3, 4])
        XCTAssertEqual(seen, 2)
    }

    /// A tired phone draws half the frames, and smaller. A video keeps every frame.
    func testATiredPhone() async {
        let camera = await started()
        var seen: [String] = []
        camera.onFrame = { seen.append($0.name) }
        ProcessInfo.isTired = true
        await film(camera, (0..<4).map(Double.init))
        XCTAssertEqual(seen.map { $0.split(separator: ",")[1...2].joined() }, [" frame 1 720", " frame 3 720"])
        camera.startClip(stamp: nil, withSound: false)
        await film(camera, [4, 5])
        XCTAssertEqual(ClipRecorder.all[0].times.count, 2)
        XCTAssertTrue(seen.last!.contains("frame 6, 960"), seen.last!)
        camera.endClip()
        await settle()
        ProcessInfo.isTired = false
        seen = []
        await film(camera, (6..<30).map(Double.init))
        XCTAssertEqual(seen.count, 12, "it looks again only once in a while")
        await film(camera, [31, 32])
        XCTAssertEqual(seen.count, 14); XCTAssertTrue(seen.last!.contains("frame 32, 1080"), seen.last!)
        ProcessInfo.heat = .critical
        await film(camera, (33..<62).map(Double.init))
        XCTAssertTrue(seen.last!.contains("frame 61, 720"), seen.last!)

        for (tired, heat, easy) in [(false, .nominal, false), (false, .fair, false), (true, .nominal, true), (false, .serious, true), (false, .critical, true)] as [(Bool, ProcessInfo.ThermalState, Bool)] {
            XCTAssertEqual(CameraController.shouldGoEasy(lowPower: tired, heat: heat), easy)
        }
        XCTAssertEqual(CameraController.liveEdge(easy: false, filming: true), 1080)
    }
}
