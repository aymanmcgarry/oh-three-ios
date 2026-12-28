import AVFoundation
import CoreImage
import XCTest
@testable import OhThree

final class PictureTests: XCTestCase {
    private func sample(_ name: String) throws -> CIImage {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "jpg"))
        return try XCTUnwrap(CIImage(contentsOf: url))
    }

    /// Average color, 0...255.
    private func average(_ image: CIImage) -> [Double] {
        var pixel = [UInt8](repeating: 0, count: 4)
        let one = image.applyingFilter("CIAreaAverage", parameters: [kCIInputExtentKey: CIVector(cgRect: image.extent)])
        LookRenderer.shared.context.render(one, toBitmap: &pixel, rowBytes: 4, bounds: CGRect(x: 0, y: 0, width: 1, height: 1),
                                           format: .RGBA8, colorSpace: LookRenderer.colorSpace)
        return pixel.prefix(3).map(Double.init)
    }

    /// Every camera makes a full-size photo, and the pictures are attached to the test report to look at.
    func testEveryCameraMakesAPhoto() throws {
        for name in ["lifeguard", "neon"] {
            let picture = LookRenderer.croppedToCameraShape(try sample(name))
            for look in CameraLook.all {
                let data = try XCTUnwrap(LookRenderer.shared.photo(from: picture, look: look, stamp: "'03 12 24", frame: 1), look.name)
                let photo = try XCTUnwrap(UIImage(data: data))
                XCTAssertEqual(max(photo.size.width, photo.size.height), 2048, look.name)
                XCTAssertEqual(photo.size.width / photo.size.height, 0.75, accuracy: 0.01, look.name)
                let color = average(try XCTUnwrap(CIImage(data: data)))
                XCTAssertGreaterThan(color.max()!, 12, "\(look.name) came out black")
                XCTAssertLessThan(color.min()!, 243, "\(look.name) came out white")
                let shot = XCTAttachment(data: data, uniformTypeIdentifier: "public.jpeg")
                shot.name = "look-\(name)-\(look.id.rawValue).jpg"
                shot.lifetime = .keepAlways
                add(shot)
            }
        }
    }

    /// 2003 is the look as it was approved. Going back takes away detail, going forward adds it, and the light stays about the same.
    func testThePictureAgesWithTheYear() throws {
        let picture = LookRenderer.croppedToCameraShape(try sample("lifeguard"))
        for look in CameraLook.all {
            XCTAssertEqual(look.recipe.taken(in: 2003), look.recipe, look.name)
            let row = DateStamp.years.map { look.recipe.taken(in: $0) }
            for (older, newer) in zip(row, row.dropFirst()) {
                XCTAssertLessThan(older.longEdge, newer.longEdge, look.name)
                XCTAssertLessThanOrEqual(older.jpegQuality, newer.jpegQuality, look.name)
                XCTAssertGreaterThanOrEqual(older.grain, newer.grain, look.name)
                XCTAssertGreaterThanOrEqual(older.colorNoise, newer.colorNoise, look.name)
            }
        }
        XCTAssertEqual(CameraLook.look(.handheld).recipe.taken(in: 1998).grain, 0, "a clean camera stays clean")
        XCTAssertEqual(CameraLook.look(.mono).recipe.taken(in: 1998).colorNoise, 0, "black and white stays without color")
        XCTAssertEqual(CameraLook.all[0].recipe.taken(in: 1900), CameraLook.all[0].recipe.taken(in: 1998))

        let now = average(LookRenderer.shared.apply(CameraLook.all[0].recipe, to: picture))
        for year in [1998, 2000, 2003, 2006, 2009] {
            let data = try XCTUnwrap(LookRenderer.shared.photo(from: picture, look: CameraLook.all[0], year: year, stamp: DateStamp.text(for: .now, year: year), frame: 1))
            let photo = try XCTUnwrap(UIImage(data: data))
            XCTAssertEqual(max(photo.size.width, photo.size.height), 2048, "\(year)")
            let color = average(LookRenderer.shared.apply(CameraLook.all[0].recipe.taken(in: year), to: picture))
            for i in 0..<3 { XCTAssertEqual(color[i], now[i], accuracy: 16, "\(year)") }
            let shot = XCTAttachment(data: data, uniformTypeIdentifier: "public.jpeg")
            shot.name = "year-\(year).jpg"
            shot.lifetime = .keepAlways
            add(shot)
        }
    }

    /// How much of the bottom right corner has the color of the date.
    private func orange(_ image: CIImage) -> Int {
        let e = image.extent, w = Int(e.width / 2), h = Int(e.height / 6)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        LookRenderer.shared.context.render(image, toBitmap: &pixels, rowBytes: w * 4, bounds: CGRect(x: e.maxX - CGFloat(w), y: e.minY, width: CGFloat(w), height: CGFloat(h)),
                                           format: .RGBA8, colorSpace: LookRenderer.colorSpace)
        return stride(from: 0, to: pixels.count, by: 4).filter { pixels[$0] > 225 && (110...190).contains(pixels[$0 + 1]) && pixels[$0 + 2] < 90 }.count * 1000 / (w * h)
    }

    /// The whole way through the app: the date is on the photo when it is switched on, never on an old photo, and a clip has it too.
    @MainActor
    func testTheDateIsOnThePictureOnlyWhenWanted() async throws {
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "date"))
        defaults.removePersistentDomain(forName: "date")
        let model = AppModel(defaults: defaults, folder: FileManager.default.temporaryDirectory.appending(path: UUID().uuidString))
        await model.startShooting()
        model.prefs.oneAfter = false
        model.choose(.mono) // black and white, so the date is the only orange
        var seen: [Bool: Int] = [:]
        for isOn in [true, false] {
            model.prefs.stampOn = isOn
            model.finished = nil
            model.pressButton()
            for _ in 0..<600 where model.finished == nil { try await Task.sleep(for: .milliseconds(50)) }
            seen[isOn] = orange(try XCTUnwrap(CIImage(contentsOf: XCTUnwrap(model.finished?.item.url))))
            for _ in 0..<100 where model.isTaking { try await Task.sleep(for: .milliseconds(50)) }
            try await Task.sleep(for: .milliseconds(100))
        }
        print("AUDIT date on the photo: \(seen)")
        XCTAssertGreaterThan(seen[true]!, 15)
        XCTAssertEqual(seen[false]!, 0)
        model.prefs.stampOn = true
        let isSaved = await model.saveCopy(of: .forTests, look: .look(.mono)) == .saved
        XCTAssertTrue(isSaved)
        XCTAssertEqual(orange(try XCTUnwrap(CIImage(contentsOf: XCTUnwrap(model.finished?.item.url)))), 0, "an old photo has its own date")

        for stamp in ["'03 12 24", nil] {
            let gray = CIImage(color: .init(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 720, height: 960))
            let recorder = ClipRecorder(stamp: stamp, turn: 0, withSound: false)
            for i in 0..<30 {
                recorder.add(gray, at: CMTime(value: CMTimeValue(i), timescale: 30))
                try await Task.sleep(for: .milliseconds(20))
            }
            let url = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
            let maker = AVAssetImageGenerator(asset: AVURLAsset(url: url))
            let frame = orange(CIImage(cgImage: try await maker.image(at: .zero).image))
            print("AUDIT date on the clip: \(frame)")
            if stamp == nil { XCTAssertEqual(frame, 0) } else { XCTAssertGreaterThan(frame, 15) }
        }
    }

    func testGrainDoesNotShiftBrightness() {
        let gray = CIImage(color: CIColor(red: 0.5, green: 0.5, blue: 0.5, colorSpace: LookRenderer.colorSpace)!)
            .cropped(to: CGRect(x: 0, y: 0, width: 600, height: 800))
        let quiet = CameraLook.Recipe(longEdge: 800, sharpness: 0)
        let noisy = CameraLook.Recipe(grain: 8, colorNoise: 8, longEdge: 800, sharpness: 0)
        let a = average(LookRenderer.shared.apply(quiet, to: gray)), b = average(LookRenderer.shared.apply(noisy, to: gray))
        for i in 0..<3 {
            XCTAssertEqual(a[i], 127.5, accuracy: 2)
            XCTAssertEqual(a[i], b[i], accuracy: 3)
        }
    }

    /// The handheld draws with exactly four shades, in square dots.
    func testHandheldHasFourShades() throws {
        let image = LookRenderer.shared.apply(CameraLook.look(.handheld).recipe, to: LookRenderer.croppedToCameraShape(try sample("lifeguard")))
        let w = Int(image.extent.width), h = Int(image.extent.height)
        XCTAssertGreaterThan(h, 900)
        var pixels = [UInt8](repeating: 0, count: w * h * 4)
        LookRenderer.shared.context.render(image, toBitmap: &pixels, rowBytes: w * 4, bounds: image.extent, format: .RGBA8, colorSpace: LookRenderer.colorSpace)
        var shades: [UInt32: Int] = [:]
        for i in stride(from: 0, to: pixels.count, by: 4) { shades[UInt32(pixels[i]) << 16 | UInt32(pixels[i + 1]) << 8 | UInt32(pixels[i + 2]), default: 0] += 1 }
        XCTAssertEqual(shades.count, 4, "\(shades)")
        XCTAssertGreaterThan(shades.values.min()!, w * h / 100, "every shade is used")
    }

    /// A camera that prints in two inks leans toward its light ink, like a brown or a green print.
    func testInkedCamerasTakeTheirInkColor() throws {
        for look in CameraLook.all {
            guard let ink = look.recipe.inks?.light else { continue }
            let seen = average(LookRenderer.shared.apply(look.recipe, to: LookRenderer.croppedToCameraShape(try sample("lifeguard"))))
            let wanted = [ink.red, ink.green, ink.blue]
            XCTAssertEqual(seen.indices.max { seen[$0] < seen[$1] }, wanted.indices.max { wanted[$0] < wanted[$1] }, look.name)
            XCTAssertGreaterThan(seen.max()! - seen.min()!, 15, look.name)
        }
    }

    func testMonoHasNoColor() throws {
        let color = average(LookRenderer.shared.apply(CameraLook.look(.mono).recipe, to: try sample("lifeguard")))
        XCTAssertLessThan(color.max()! - color.min()!, 3)
    }

    func testWidePicturesStayWide() {
        let wide = CIImage(color: .red).cropped(to: CGRect(x: 10, y: 20, width: 1920, height: 1080))
        let e = LookRenderer.croppedToCameraShape(wide).extent
        XCTAssertEqual(e.width / e.height, 4.0 / 3, accuracy: 0.01)
    }

    func testLiveFrameIsQuick() throws {
        let picture = LookRenderer.croppedToCameraShape(try sample("lifeguard"))
        measure {
            let image = LookRenderer.shared.apply(CameraLook.look(.flash).recipe, to: picture, maxEdge: 900)
            _ = LookRenderer.shared.context.createCGImage(image, from: image.extent)
        }
    }

    func testClipIsWritten() async throws {
        let picture = LookRenderer.shared.apply(CameraLook.look(.tape).recipe, to: LookRenderer.croppedToCameraShape(try sample("neon")))
        let recorder = ClipRecorder(stamp: "'03 12 24", turn: 0, withSound: false)
        for i in 0..<30 {
            recorder.add(picture, at: CMTime(value: CMTimeValue(i), timescale: 30))
            try await Task.sleep(for: .milliseconds(20))
        }
        XCTAssertGreaterThan(recorder.seconds, 0.7)
        let url = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
        let track = try await AVURLAsset(url: url).loadTracks(withMediaType: .video).first
        let size = try await XCTUnwrap(track).load(.naturalSize)
        XCTAssertEqual(size, CGSize(width: 720, height: 960))
    }

    /// Reads a clip back and looks at the top and the bottom of every frame, so a spoiled stripe can't hide in the file.
    func testEveryFrameOfAClipIsWhole() async throws {
        let picture = LookRenderer.shared.apply(CameraLook.look(.pocket).recipe, to: LookRenderer.croppedToCameraShape(try sample("lifeguard")))
        let recorder = ClipRecorder(stamp: nil, turn: 0, withSound: false)
        for i in 0..<90 {
            recorder.add(picture, at: CMTime(value: CMTimeValue(i), timescale: 30))
            try await Task.sleep(for: .milliseconds(20))
        }
        let url = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
        let asset = AVURLAsset(url: url)
        let track = try await asset.loadTracks(withMediaType: .video)[0]
        let reader = try AVAssetReader(asset: asset)
        let output = AVAssetReaderTrackOutput(track: track, outputSettings: [kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA])
        reader.add(output)
        XCTAssertTrue(reader.startReading())
        func ends(_ image: CIImage) -> [Double] {
            let e = image.extent, part = e.height / 8
            return average(image.cropped(to: CGRect(x: e.minX, y: e.maxY - part, width: e.width, height: part)))
                + average(image.cropped(to: CGRect(x: e.minX, y: e.minY, width: e.width, height: part)))
        }
        let wanted = ends(picture)
        var count = 0
        while let sample = output.copyNextSampleBuffer(), let pixels = CMSampleBufferGetImageBuffer(sample) {
            for (seen, want) in zip(ends(CIImage(cvPixelBuffer: pixels)), wanted) { XCTAssertEqual(seen, want, accuracy: 25, "frame \(count)") }
            count += 1
        }
        XCTAssertGreaterThan(count, 20)
    }

    /// The app dies in the middle of a video. What was filmed until then is in the album at the next opening.
    func testAClipCutOffByACrashIsRescued() async throws {
        let picture = LookRenderer.shared.apply(CameraLook.look(.pocket).recipe, to: LookRenderer.croppedToCameraShape(try sample("neon")))
        let recorder = ClipRecorder(stamp: nil, turn: 0, withSound: false)
        for i in 0..<100 {
            recorder.add(picture, at: CMTime(value: CMTimeValue(i), timescale: 10))
            try await Task.sleep(for: .milliseconds(20))
        }
        try await Task.sleep(for: .seconds(1))
        let place = FileManager.default.temporaryDirectory.appending(path: "crash-\(UUID().uuidString)")
        let left = place.appending(path: "left"), albumFolder = place.appending(path: "album")
        try FileManager.default.createDirectory(at: left, withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: recorder.url, to: left.appending(path: "clip.mov"))
        try Data("not a video".utf8).write(to: left.appending(path: "broken.mov"))
        recorder.finish { _ in }

        let album = Album(folder: albumFolder)
        await album.rescueClips(from: left)
        XCTAssertEqual(album.items.count, 1, "the video is kept and the broken file is not")
        let length = try await AVURLAsset(url: XCTUnwrap(album.items.first).url).load(.duration).seconds
        XCTAssertGreaterThan(length, 5, "at most a few seconds are missing")
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: left.path), [])
    }

    /// Another app holds the microphone, so no sound ever comes. The pictures have to be filmed all the same.
    func testASilentMicrophoneDoesNotStopTheVideo() async throws {
        let picture = LookRenderer.shared.apply(CameraLook.look(.pocket).recipe, to: LookRenderer.croppedToCameraShape(try sample("neon")))
        let recorder = ClipRecorder(stamp: nil, turn: 0, withSound: true)
        let start = CMClockGetTime(CMClockGetHostTimeClock())
        var now = start
        while (now - start).seconds < 8 {
            recorder.add(picture, at: now)
            try await Task.sleep(for: .milliseconds(33))
            now = CMClockGetTime(CMClockGetHostTimeClock())
        }
        XCTAssertGreaterThan(recorder.seconds, 7)
        let url = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
        let length = try await AVURLAsset(url: url).load(.duration).seconds
        XCTAssertGreaterThan(length, 7)
    }

    /// More than two minutes, held sideways. The length goes on counting after a minute, the file says how to turn it, and the date is upright in its corner.
    func testALongClipHeldSideways() async throws {
        let gray = CIImage(color: .init(red: 0.3, green: 0.3, blue: 0.3)).cropped(to: CGRect(x: 0, y: 0, width: 720, height: 960))
        for turn in [90.0, -90, 180] {
            let recorder = ClipRecorder(stamp: "'03 12 24", turn: turn, withSound: false)
            XCTAssertEqual(recorder.seconds, 0); XCTAssertFalse(recorder.hasFailed)
            for second in [0.0, 0.1, 0.2, 59, 61, 60.5, 124.9, 125] { // The last frame stays as long as the one before it.
                recorder.add(gray, at: CMTime(seconds: 500 + second, preferredTimescale: 600))
                try await Task.sleep(for: .milliseconds(60))
                XCTAssertEqual(recorder.seconds, second == 60.5 ? 61 : second, accuracy: 0.01, "a frame from the past is left out")
            }
            let url = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
            let asset = AVURLAsset(url: url)
            let length = try await asset.load(.duration).seconds
            XCTAssertEqual(length, 125, accuracy: 1)
            let sounds = try await asset.loadTracks(withMediaType: .audio)
            XCTAssertEqual(sounds.count, 0)
            let maker = AVAssetImageGenerator(asset: asset)
            maker.appliesPreferredTrackTransform = true
            let frame = try await maker.image(at: .zero).image
            XCTAssertEqual(frame.width > frame.height, abs(turn) == 90, "\(turn)")
            XCTAssertGreaterThan(orange(CIImage(cgImage: frame)), 15, "the date in its corner, \(turn)")
        }
    }

    /// One tenth of a second of a quiet tone.
    private func tone(at seconds: Double) throws -> CMSampleBuffer {
        let count = 4410
        var samples = (0..<count).map { Int16(3000 * sin(Double($0) * 0.06)) }
        var kind = AudioStreamBasicDescription(mSampleRate: 44_100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
                                               mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var format: CMAudioFormatDescription?
        CMAudioFormatDescriptionCreate(allocator: nil, asbd: &kind, layoutSize: 0, layout: nil, magicCookieSize: 0, magicCookie: nil, extensions: nil, formatDescriptionOut: &format)
        var block: CMBlockBuffer?
        CMBlockBufferCreateWithMemoryBlock(allocator: nil, memoryBlock: nil, blockLength: count * 2, blockAllocator: nil, customBlockSource: nil, offsetToData: 0, dataLength: count * 2,
                                           flags: kCMBlockBufferAssureMemoryNowFlag, blockBufferOut: &block)
        CMBlockBufferReplaceDataBytes(with: &samples, blockBuffer: try XCTUnwrap(block), offsetIntoDestination: 0, dataLength: count * 2)
        var made: CMSampleBuffer?
        CMAudioSampleBufferCreateReadyWithPacketDescriptions(allocator: nil, dataBuffer: try XCTUnwrap(block), formatDescription: try XCTUnwrap(format), sampleCount: count,
                                                             presentationTimeStamp: CMTime(seconds: seconds, preferredTimescale: 44_100), packetDescriptions: nil, sampleBufferOut: &made)
        return try XCTUnwrap(made)
    }

    func testAClipHasItsSound() async throws {
        for withSound in [true, false] {
            let recorder = ClipRecorder(stamp: nil, turn: 0, withSound: withSound)
            recorder.add(sound: try tone(at: 9.9)) // before there is a picture
            for tenth in 0..<30 {
                let now = 10 + Double(tenth) / 10
                recorder.add(.forTests, at: CMTime(seconds: now, preferredTimescale: 600))
                if tenth == 0 { recorder.add(sound: try tone(at: 9.5)) } // from before the clip began
                recorder.add(sound: try tone(at: now))
                try await Task.sleep(for: .milliseconds(30))
            }
            XCTAssertFalse(recorder.hasFailed)
            let url = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
            let sounds = try await AVURLAsset(url: url).loadTracks(withMediaType: .audio)
            XCTAssertEqual(sounds.count, withSound ? 1 : 0)
            if let sound = sounds.first {
                let length = try await sound.load(.timeRange).duration.seconds
                XCTAssertGreaterThan(length, 2)
            }
        }
    }

    func testAFailedClipSaysSo() async {
        let recorder = ClipRecorder(stamp: nil, turn: 0, withSound: false)
        do {
            _ = try await withCheckedThrowingContinuation { (done: CheckedContinuation<URL, Error>) in recorder.finish { done.resume(with: $0) } }
            XCTFail("a clip with no pictures in it should fail")
        } catch {}
    }

    /// Very wide, very tall and tiny old photos all get a look and keep their shape.
    func testOddOldPhotos() throws {
        for (width, height) in [(4000.0, 400.0), (300, 4000), (24, 24), (1, 1)] {
            let picture = CIImage(color: .init(red: 0.4, green: 0.6, blue: 0.8)).cropped(to: CGRect(x: 0, y: 0, width: width, height: height))
            let data = try XCTUnwrap(LookRenderer.shared.photo(from: picture, look: .look(.web), stamp: nil), "\(width) x \(height)")
            let made = try XCTUnwrap(UIImage(data: data)).size
            XCTAssertEqual(made.width / made.height, width / height, accuracy: width / height * 0.1)
        }
    }

    /// Two thousand frames, about a minute of filming. Memory must level off instead of climbing.
    func testFilmingDoesNotEatMemory() async throws {
        func used() -> Double {
            var info = task_vm_info_data_t()
            var count = mach_msg_type_number_t(MemoryLayout<task_vm_info_data_t>.size / MemoryLayout<natural_t>.size)
            _ = withUnsafeMutablePointer(to: &info) {
                $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) { task_info(mach_task_self_, task_flavor_t(TASK_VM_INFO), $0, &count) }
            }
            return Double(info.phys_footprint) / 1_000_000
        }
        let picture = LookRenderer.croppedToCameraShape(try sample("lifeguard"))
        let recorder = ClipRecorder(stamp: "'03 12 24", turn: 0, withSound: false)
        var early = 0.0
        for i in 0..<2000 {
            autoreleasepool {
                recorder.add(LookRenderer.shared.apply(CameraLook.look(.tape).recipe, to: picture, frame: i, maxEdge: 960), at: CMTime(value: CMTimeValue(i), timescale: 30))
            }
            if i == 500 { early = used() }
        }
        let late = used()
        print("memory: \(Int(early)) MB, then \(Int(late)) MB")
        XCTAssertLessThan(late - early, 60)
        _ = try await withCheckedThrowingContinuation { done in recorder.finish { done.resume(with: $0) } }
    }
}
