import MetalKit
import XCTest
@testable import MandelbrotGPU

final class PreviewResizeTests: XCTestCase {
    @MainActor
    func testDispatchAndFramingAcrossTwoResizes() throws {
        guard let device = MTLCreateSystemDefaultDevice(), device.hasUnifiedMemory else {
            throw XCTSkip("Requires a Metal device with shared textures.")
        }
        let queue = try XCTUnwrap(device.makeCommandQueue())
        let view = MTKView(frame: .zero, device: device)
        view.isPaused = true
        view.autoResizeDrawable = false
        let previousRenderer = MandelbrotRenderer.shared
        defer { MandelbrotRenderer.shared = previousRenderer }
        let renderer = MandelbrotRenderer(view: view)
        renderer.center = SIMD2(0.5, 0.25)
        renderer.scale = 1
        renderer.maxIterations = 8

        // Use offscreen textures so the test doesn't need an onscreen window or a display link.
        var reference: [SIMD4<UInt8>]?
        for (width, height) in [(120, 80), (216, 144), (168, 112)] {
            view.drawableSize = CGSize(width: width, height: height)
            let descriptor = MTLTextureDescriptor.texture2DDescriptor(
                pixelFormat: .bgra8Unorm,
                width: Int(view.drawableSize.width), height: Int(view.drawableSize.height),
                mipmapped: false
            )
            descriptor.storageMode = .shared
            descriptor.usage = .shaderWrite
            let texture = try XCTUnwrap(device.makeTexture(descriptor: descriptor))
            let buffer = try XCTUnwrap(queue.makeCommandBuffer())
            let grid = try XCTUnwrap(renderer.encodeMandelbrot(to: texture, in: buffer))
            XCTAssertEqual(grid.width, width)
            XCTAssertEqual(grid.height, height)
            XCTAssertEqual(grid.depth, 1)
            XCTAssertEqual(renderer.center, SIMD2(0.5, 0.25))
            XCTAssertEqual(renderer.scale, 1)
            buffer.commit()
            buffer.waitUntilCompleted()
            guard buffer.status == .completed else {
                XCTFail("Metal render failed: \(String(describing: buffer.error))")
                return
            }

            func pixel(_ x: Int, _ y: Int) -> SIMD4<UInt8> {
                var value = SIMD4<UInt8>()
                texture.getBytes(&value, bytesPerRow: 4, from: MTLRegionMake2D(x, y, 1, 1), mipmapLevel: 0)
                return value
            }

            // Probe the center and two fixed complex coordinates on opposite sides of the boundary.
            let samples = [
                pixel(width / 2, height / 2),
                pixel(5 * width / 8, height / 4),
                pixel(width / 4, height / 2)
            ]
            print("Preview \(texture.width)×\(texture.height), grid \(grid.width)×\(grid.height), "
                  + "center \(renderer.center), scale \(renderer.scale), BGRA \(samples)")
            XCTAssertNotEqual(samples[0], samples[2])
            XCTAssertEqual(samples[2], SIMD4(0, 0, 0, 255))
            XCTAssertEqual(pixel(width - 1, height - 1).w, 255)
            if let reference {
                for (actual, expected) in zip(samples, reference) {
                    for channel in 0..<4 {
                        XCTAssertEqual(actual[channel], expected[channel], accuracy: 1)
                    }
                }
            } else {
                reference = samples
            }
        }
    }
}
