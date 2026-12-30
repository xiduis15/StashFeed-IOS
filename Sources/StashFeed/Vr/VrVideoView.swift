import AVFoundation
import MetalKit
import SwiftUI

/// Same layout as in VrShaders.metal.
private struct VrUniforms {
    var view: simd_float3x3
    var halfSize: SIMD2<Float>
    var eyeWidth: Float
}

/// Shows a 180° video; the finger turns the view, pinching zooms. Mirrors VrVideoView.kt and
/// VrRenderer.kt.
final class VrVideoView: MTKView {
    private let camera = VrCamera()
    private var commandQueue: MTLCommandQueue?
    private var pipeline: MTLRenderPipelineState?
    private var textureCache: CVMetalTextureCache?
    private var frame180: CVMetalTexture?
    private var needsRedraw = true
    private var lastRecenter = 0

    var onTap: () -> Void = {}

    var videoOutput: AVPlayerItemVideoOutput?

    var source = VrSource.mono180 {
        didSet {
            // The frame still on screen has the other layout: wait for the new video's first one.
            guard source != oldValue else { return }
            frame180 = nil
            needsRedraw = true
        }
    }

    init() {
        super.init(frame: .zero, device: MTLCreateSystemDefaultDevice())
        backgroundColor = .black
        colorPixelFormat = .bgra8Unorm
        clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        preferredFramesPerSecond = 60
        setUpMetal()

        let pan = UIPanGestureRecognizer(target: self, action: #selector(handlePan))
        pan.maximumNumberOfTouches = 1
        addGestureRecognizer(pan)
        addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(handlePinch)))
        addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(handleTap)))
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) is not used")
    }

    private func setUpMetal() {
        guard let device, let library = device.makeDefaultLibrary() else { return }
        commandQueue = device.makeCommandQueue()
        CVMetalTextureCacheCreate(nil, nil, device, nil, &textureCache)
        let descriptor = MTLRenderPipelineDescriptor()
        descriptor.vertexFunction = library.makeFunction(name: "vrVertex")
        descriptor.fragmentFunction = library.makeFunction(name: "vrFragment")
        descriptor.colorAttachments[0].pixelFormat = colorPixelFormat
        pipeline = try? device.makeRenderPipelineState(descriptor: descriptor)
    }

    /// Recenters each time the count goes up.
    func recenter(count: Int) {
        guard count != lastRecenter else { return }
        lastRecenter = count
        camera.recenter()
        needsRedraw = true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        needsRedraw = true
    }

    @objc private func handlePan(_ gesture: UIPanGestureRecognizer) {
        let moved = gesture.translation(in: self)
        gesture.setTranslation(.zero, in: self)
        // The picture follows the finger.
        let degreesPerPoint = camera.fov / Float(max(bounds.width, bounds.height, 1))
        camera.drag(yawDegrees: -Float(moved.x) * degreesPerPoint, pitchDegrees: Float(moved.y) * degreesPerPoint)
        needsRedraw = true
    }

    @objc private func handlePinch(_ gesture: UIPinchGestureRecognizer) {
        guard gesture.scale > 0 else { return }
        camera.zoom(toDegrees: camera.fov / Float(gesture.scale))
        gesture.scale = 1
        needsRedraw = true
    }

    @objc private func handleTap() {
        onTap()
    }

    /// Called at every screen refresh; draws only when the video or the view has moved.
    override func draw(_ rect: CGRect) {
        takeNewFrame()
        guard needsRedraw, drawableSize.width > 0,
              let pipeline, let commandQueue,
              let descriptor = currentRenderPassDescriptor, let drawable = currentDrawable,
              let commands = commandQueue.makeCommandBuffer(),
              let encoder = commands.makeRenderCommandEncoder(descriptor: descriptor) else { return }
        needsRedraw = false

        if let shown = frame180, let texture = CVMetalTextureGetTexture(shown) {
            let rows = camera.viewRows().map { SIMD3<Float>($0[0], $0[1], $0[2]) }
            let half = camera.halfSize(width: Float(drawableSize.width), height: Float(drawableSize.height))
            var uniforms = VrUniforms(
                view: simd_float3x3(rows: rows),
                halfSize: SIMD2(half.x, half.y),
                eyeWidth: source == .sideBySide180 ? 0.5 : 1
            )
            encoder.setRenderPipelineState(pipeline)
            encoder.setFragmentBytes(&uniforms, length: MemoryLayout<VrUniforms>.stride, index: 0)
            encoder.setFragmentTexture(texture, index: 0)
            encoder.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
            // Keeps the frame alive until the GPU is done with it.
            commands.addCompletedHandler { _ in withExtendedLifetime(shown) {} }
        }
        encoder.endEncoding()
        commands.present(drawable)
        commands.commit()
    }

    private func takeNewFrame() {
        guard let videoOutput, let textureCache else { return }
        let time = videoOutput.itemTime(forHostTime: CACurrentMediaTime())
        guard videoOutput.hasNewPixelBuffer(forItemTime: time),
              let pixels = videoOutput.copyPixelBuffer(forItemTime: time, itemTimeForDisplay: nil) else { return }
        var texture: CVMetalTexture?
        CVMetalTextureCacheCreateTextureFromImage(
            nil, textureCache, pixels, nil, .bgra8Unorm,
            CVPixelBufferGetWidth(pixels), CVPixelBufferGetHeight(pixels), 0, &texture
        )
        guard let texture else { return }
        frame180 = texture
        needsRedraw = true
    }
}

struct VrVideoRepresentable: UIViewRepresentable {
    let videoOutput: AVPlayerItemVideoOutput?
    let source: VrSource
    let recenterCount: Int
    let onTap: () -> Void

    func makeUIView(context: Context) -> VrVideoView {
        VrVideoView()
    }

    func updateUIView(_ view: VrVideoView, context: Context) {
        view.source = source
        view.videoOutput = videoOutput
        view.onTap = onTap
        view.recenter(count: recenterCount)
    }

    static func dismantleUIView(_ view: VrVideoView, coordinator: ()) {
        view.isPaused = true
        view.videoOutput = nil
    }
}
