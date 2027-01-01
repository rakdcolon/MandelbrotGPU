import Metal
import MetalKit
import simd

struct MandelbrotUniforms {
    var center: SIMD2<Float>
    var scale: Float
    var maxIterations: UInt32
}

class MandelbrotRenderer: NSObject, MTKViewDelegate {
    private let device: MTLDevice
    private let commandQueue: MTLCommandQueue
    private var computePipeline: MTLComputePipelineState!

    private static let exportSize = MTLSize(width: 15360, height: 8640, depth: 1)
    static var shared: MandelbrotRenderer?

    // Interaction State
    var center = SIMD2<Float>(-0.5, 0.0)
    var scale: Float = 2.0
    var maxIterations: UInt32 = 100

    var targetScale: Float = 1.5
    var zoomAnimationSpeed: Float = 0.1
    var targetCenter: SIMD2<Float> = SIMD2<Float>(-0.5, 0.0)

    init(view: MTKView) {
        self.device = view.device!
        self.commandQueue = device.makeCommandQueue()!
        self.targetScale = self.scale
        self.targetCenter = self.center
        super.init()
        MandelbrotRenderer.shared = self
        view.delegate = self
        loadShader()
    }

    private func loadShader() {
        guard let library = device.makeDefaultLibrary(),
              let kernel = library.makeFunction(name: "mandelbrotShader") else {
            fatalError("Failed to load shader.")
        }

        computePipeline = try! device.makeComputePipelineState(function: kernel)
    }

    func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {
        // MetalKit resizes the drawable. Each draw uses the acquired texture's pixel size.
    }

    func draw(in view: MTKView) {
        guard view.drawableSize.width > 0, view.drawableSize.height > 0,
              let drawable = view.currentDrawable,
              let commandBuffer = commandQueue.makeCommandBuffer() else { return }

        // Smooth zoom interpolation
        let lerpAmount = zoomAnimationSpeed
        scale += (targetScale - scale) * lerpAmount
        center += (targetCenter - center) * lerpAmount

        guard encodeMandelbrot(to: drawable.texture, in: commandBuffer) != nil else { return }
        commandBuffer.present(drawable)
        commandBuffer.commit()
    }

    func encodeMandelbrot(to texture: MTLTexture, in commandBuffer: MTLCommandBuffer) -> MTLSize? {
        guard let encoder = commandBuffer.makeComputeCommandEncoder() else { return nil }

        var uniforms = MandelbrotUniforms(center: center, scale: scale, maxIterations: maxIterations)
        encoder.setComputePipelineState(computePipeline)
        encoder.setTexture(texture, index: 0)
        encoder.setBytes(&uniforms, length: MemoryLayout<MandelbrotUniforms>.stride, index: 0)

        let w = computePipeline.threadExecutionWidth
        let h = computePipeline.maxTotalThreadsPerThreadgroup / w
        let threadsPerGroup = MTLSize(width: w, height: h, depth: 1)
        let threadsPerGrid = MTLSize(width: texture.width, height: texture.height, depth: 1)

        encoder.dispatchThreads(threadsPerGrid, threadsPerThreadgroup: threadsPerGroup)
        encoder.endEncoding()

        return threadsPerGrid
    }

    func exportCurrentImage(to url: URL) {
        let width = Self.exportSize.width
        let height = Self.exportSize.height
        // Match the RGBA layout of the PNG bitmap context.
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .rgba8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.usage = .shaderWrite
        descriptor.storageMode = device.hasUnifiedMemory ? .shared : .managed
        guard let texture = device.makeTexture(descriptor: descriptor),
              let commandBuffer = commandQueue.makeCommandBuffer(),
              encodeMandelbrot(to: texture, in: commandBuffer) != nil else {
            print("Failed to prepare the export render.")
            return
        }

        if texture.storageMode == .managed {
            guard let blit = commandBuffer.makeBlitCommandEncoder() else {
                print("Failed to synchronize the export texture.")
                return
            }
            blit.synchronize(resource: texture)
            blit.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        guard commandBuffer.status == .completed else {
            print("Export render failed: \(commandBuffer.error?.localizedDescription ?? "Unknown error")")
            return
        }

        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil,
                                      width: width,
                                      height: height,
                                      bitsPerComponent: 8,
                                      bytesPerRow: width * 4,
                                      space: colorSpace,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
              let pixels = context.data else {
            print("Failed to allocate the export bitmap.")
            return
        }
        texture.getBytes(pixels, bytesPerRow: context.bytesPerRow,
                         from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        guard let cgImage = context.makeImage() else {
            print("Failed to create CGImage.")
            return
        }

        let nsImageRep = NSBitmapImageRep(cgImage: cgImage)
        guard let pngData = nsImageRep.representation(using: .png, properties: [:]) else {
            print("Failed to create PNG data.")
            return
        }

        do {
            try pngData.write(to: url)
            let milliseconds = (commandBuffer.gpuEndTime - commandBuffer.gpuStartTime) * 1000
            print("✅ Exported \(width)×\(height) to \(url.path) on \(device.name) (\(milliseconds) ms GPU)")
        } catch {
            print("❌ Failed to write image: \(error)")
        }
    }

}

