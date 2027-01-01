import AppKit
import MetalKit
import XCTest
@testable import MandelbrotGPU

final class ExportTests: XCTestCase {
    // Observe the destination and dispatch from the real export and draw paths.
    private final class RecordingRenderer: MandelbrotRenderer {
        var lastDispatch: (texture: MTLTexture, grid: MTLSize, buffer: MTLCommandBuffer)?

        override func encodeMandelbrot(to texture: MTLTexture, in commandBuffer: MTLCommandBuffer) -> MTLSize? {
            guard let grid = super.encodeMandelbrot(to: texture, in: commandBuffer) else { return nil }
            lastDispatch = (texture, grid, commandBuffer)
            return grid
        }
    }

    @MainActor
    func testSavedPNGMatchesPreview() throws {
        guard let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory else {
            throw XCTSkip("Requires a Metal device with shared textures.")
        }
        let width = 1920, height = 1080
        let view = MTKView(frame: CGRect(x: 0, y: 0, width: width, height: height), device: device)
        view.isPaused = true
        view.framebufferOnly = false
        let previousRenderer = MandelbrotRenderer.shared
        defer { MandelbrotRenderer.shared = previousRenderer }
        let renderer = RecordingRenderer(view: view)
        // An off-center view catches a reset to the default camera or a vertical flip.
        let center = SIMD2<Float>(-0.625, 0.125)
        let scale: Float = 1.5
        renderer.center = center
        renderer.targetCenter = center
        renderer.scale = scale
        renderer.targetScale = scale

        view.autoResizeDrawable = false
        view.drawableSize = CGSize(width: width, height: height)
        let descriptor = MTLTextureDescriptor.texture2DDescriptor(
            pixelFormat: .bgra8Unorm, width: width, height: height, mipmapped: false
        )
        descriptor.storageMode = .shared
        descriptor.usage = .shaderWrite
        let preview = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let buffer = try XCTUnwrap(queue.makeCommandBuffer())
        let grid = try XCTUnwrap(renderer.encodeMandelbrot(to: preview, in: buffer))
        XCTAssertEqual(grid.width, width)
        XCTAssertEqual(grid.height, height)
        buffer.commit()
        buffer.waitUntilCompleted()
        guard buffer.status == .completed else {
            return XCTFail("Preview render failed: \(String(describing: buffer.error))")
        }
        let milliseconds = (buffer.gpuEndTime - buffer.gpuStartTime) * 1000
        print("Preview \(width)×\(height) on \(device.name) (\(milliseconds) ms GPU)")

        let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).png")
        defer { try? FileManager.default.removeItem(at: url) }
        autoreleasepool { renderer.exportCurrentImage(to: url) }
        XCTAssertEqual(renderer.lastDispatch?.grid.width, 15360)
        XCTAssertEqual(renderer.lastDispatch?.grid.height, 8640)
        renderer.lastDispatch = nil

        // Acquire the next drawable before drawing so we can check the actual shader destination.
        let drawable = try XCTUnwrap(view.currentDrawable)
        view.draw()
        let next = try XCTUnwrap(renderer.lastDispatch)
        XCTAssertTrue(next.texture === drawable.texture)
        XCTAssertEqual(next.texture.width, width)
        XCTAssertEqual(next.texture.height, height)
        XCTAssertEqual(next.grid.width, next.texture.width)
        XCTAssertEqual(next.grid.height, next.texture.height)
        XCTAssertEqual(next.grid.depth, 1)
        XCTAssertEqual(renderer.center, center)
        XCTAssertEqual(renderer.scale, scale)
        next.buffer.waitUntilCompleted()
        XCTAssertEqual(next.buffer.status, .completed, String(describing: next.buffer.error))
        print("After export: drawable \(next.texture.width)×\(next.texture.height), "
              + "grid \(next.grid.width)×\(next.grid.height)")

        let data = try Data(contentsOf: url)
        XCTAssertTrue(data.starts(with: [137, 80, 78, 71, 13, 10, 26, 10]), "Expected a PNG")
        let png = try XCTUnwrap(NSBitmapImageRep(data: data))
        guard png.pixelsWide == 15360, png.pixelsHigh == 8640 else {
            return XCTFail("Expected 15360×8640, got \(png.pixelsWide)×\(png.pixelsHigh)")
        }

        var pixels = [SIMD4<UInt8>](repeating: .zero, count: width * height)
        pixels.withUnsafeMutableBytes { bytes in
            preview.getBytes(bytes.baseAddress!, bytesPerRow: width * 4,
                             from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)
        }

        // The shader divides integer pixel coordinates by texture size. Every eighth
        // export pixel therefore samples the same point as its preview counterpart.
        var sample = [Int](repeating: 0, count: png.samplesPerPixel)
        let first = png.bitmapFormat.contains(.alphaFirst) ? 1 : 0
        guard sample.count >= first + 3 else { return XCTFail("Expected an RGB image") }
        var intersection = 0, union = 0, background = 0
        for y in stride(from: 0, to: height, by: 8) {
            for x in stride(from: 0, to: width, by: 8) {
                let pixel = pixels[y * width + x]
                let inPreview = pixel.x != 0 || pixel.y != 0 || pixel.z != 0
                png.getPixel(&sample, atX: x * 8, y: y * 8)
                let inPNG = sample[first] != 0 || sample[first + 1] != 0 || sample[first + 2] != 0
                if inPreview || inPNG { union += 1 } else { background += 1 }
                if inPreview && inPNG { intersection += 1 }
            }
        }
        // Most pixels are black. Counting those as matches would hide framing errors.
        guard union > 0, background > 0 else { return XCTFail("Missing foreground or background") }
        let overlap = Double(intersection) / Double(union)
        print("PNG/preview foreground overlap: \(overlap * 100)%")
        XCTAssertGreaterThan(overlap, 0.95)
    }
}
