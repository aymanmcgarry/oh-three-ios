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
        for name in ["umbrella", "neon"] {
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

    func testMonoHasNoColor() throws {
        let color = average(LookRenderer.shared.apply(CameraLook.look(.mono).recipe, to: try sample("umbrella")))
        XCTAssertLessThan(color.max()! - color.min()!, 3)
    }

    func testWidePicturesStayWide() {
        let wide = CIImage(color: .red).cropped(to: CGRect(x: 10, y: 20, width: 1920, height: 1080))
        let e = LookRenderer.croppedToCameraShape(wide).extent
        XCTAssertEqual(e.width / e.height, 4.0 / 3, accuracy: 0.01)
    }

    func testLiveFrameIsQuick() throws {
        let picture = LookRenderer.croppedToCameraShape(try sample("umbrella"))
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
}
