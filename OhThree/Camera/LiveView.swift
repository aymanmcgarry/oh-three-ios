import CoreImage
import MetalKit
import SwiftUI

/// Draws the live frames straight to the screen.
struct LiveView: UIViewRepresentable {
    let camera: CameraController

    func makeCoordinator() -> Painter { Painter() }

    func makeUIView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.framebufferOnly = false
        view.isPaused = true
        view.enableSetNeedsDisplay = false
        view.colorPixelFormat = .bgra8Unorm
        (view.layer as? CAMetalLayer)?.colorspace = LookRenderer.colorSpace
        view.delegate = context.coordinator
        view.isAccessibilityElement = true
        view.accessibilityLabel = String(localized: "Live picture")
        camera.onFrame = { [weak view, painter = context.coordinator] frame in
            painter.frame = frame
            view?.draw()
        }
        return view
    }

    func updateUIView(_ view: MTKView, context: Context) {}

    final class Painter: NSObject, MTKViewDelegate {
        let device = MTLCreateSystemDefaultDevice()
        var frame: CIImage?
        private lazy var commands = device?.makeCommandQueue()
        private lazy var context: CIContext? = commands.map {
            CIContext(mtlCommandQueue: $0, options: [.workingColorSpace: LookRenderer.colorSpace, .cacheIntermediates: false])
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let frame, let context, let buffer = commands?.makeCommandBuffer(), let drawable = view.currentDrawable else { return }
            let size = view.drawableSize
            guard size.width > 0, size.height > 0 else { return }
            let scale = max(size.width / frame.extent.width, size.height / frame.extent.height)
            let picture = frame
                .transformed(by: .init(scaleX: scale, y: scale))
                .transformed(by: .init(translationX: (size.width - frame.extent.width * scale) / 2, y: (size.height - frame.extent.height * scale) / 2))
            let target = CIRenderDestination(width: Int(size.width), height: Int(size.height), pixelFormat: view.colorPixelFormat, commandBuffer: buffer) { drawable.texture }
            target.colorSpace = LookRenderer.colorSpace
            _ = try? context.startTask(toRender: picture, to: target)
            buffer.present(drawable)
            buffer.commit()
        }
    }
}
