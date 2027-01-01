<p align="center">
  <img src="banner.png" width="350"/>
</p>


# MandelbrotGPU

Explore the Mandelbrot set on macOS with Swift and Metal. Scroll to zoom, drag to pan, and click **Export Image** to save a PNG.

## Preview and export

| Mode | Resolution in pixels | When it renders |
| --- | --- | --- |
| Interactive preview | Current Metal drawable size, for example 1920 × 1080 | Every frame, including after a resize |
| PNG export | 15360 × 8640 (16K, 16:9) | Once per save, in a separate texture |

The preview uses backing pixels, so its dimensions can differ from the window size in points. At 1920 × 1080, the preview has 1/64 as many pixels as the export.

Both modes use the same center, vertical span and iteration limit. For identical framing, use a **16:9 preview** and let the zoom settle before saving. A narrower preview shows less of the scene on the left and right than the PNG. A wider preview shows more.

## Example Render
<p align="center">
  <img src="mandelbrot_16k.png" width="1200" alt="Mandelbrot set at the default camera position"/>
</p>

## Getting Started

### Requirements

- Apple silicon Mac with macOS 15.2 or later
- Xcode 16.2 or later

### Build Instructions

1. Clone the repository and open `MandelbrotGPU.xcodeproj` in Xcode.
2. Select the **MandelbrotGPU** scheme and run it on **My Mac**.

## Verify preview resizing and PNG export

Run the [resize](MandelbrotGPUTests/PreviewResizeTests.swift) and [export](MandelbrotGPUTests/ExportTests.swift) tests on an Apple silicon Mac with Metal. Allow enough memory for multiple 506 MiB bitmaps.

```sh
xcodebuild test -project MandelbrotGPU.xcodeproj -scheme MandelbrotGPU \
  -destination 'platform=macOS' \
  -only-testing:MandelbrotGPUTests/PreviewResizeTests \
  -only-testing:MandelbrotGPUTests/ExportTests
```

If the project's development certificate is unavailable, append `CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=""` to sign locally. Check that both tests passed with zero skips. The export test prints the Metal device, GPU times and overlap in the Xcode test log.

### Native Metal results

Both tests passed with zero skips in two runs of [`31d753c`](https://github.com/rakdcolon/MandelbrotGPU/commit/31d753c6849e4ecebac02a2ff2eb64c2a1393149) on a MacBook Pro with **Apple M4 Pro**, macOS 27.3 and Xcode 26.4.1.

- **Resize** — The offscreen dispatch grid followed **120 × 80 → 216 × 144 → 168 × 112**. All three views kept the same 3:2 framing. The center and scale stayed fixed, and three pixel probes agreed within one level per channel.
- **Export** — The app saved a PNG that reopened at **15360 × 8640**. At center (−0.625, 0.125) and scale 1.5, the PNG and the **1920 × 1080** preview had **100% foreground overlap** (required >95%). The test compares 32,400 preview locations with PNG pixels at eight times the x and y coordinates. It divides the intersection of nonblack samples by their union, so shared black background cannot inflate the score.
- **Live app** — After a pan settled in a **3072 × 1728** preview, the PNG saved with **Export Image** showed the same framing and orientation with no visible cropping, shift or flip.

| Render | Pixels | GPU time, run 1 | GPU time, run 2 |
| --- | --- | ---: | ---: |
| Off-center preview | 1920 × 1080 | 4.85 ms | 0.77 ms |
| PNG export render | 15360 × 8640 | 69.65 ms | 44.22 ms |

Each time covers one Metal command buffer in the export test. It excludes CPU readback, PNG encoding and disk writes.

### Reference measurements

The [example PNG](mandelbrot_16k.png) decoded at **15360 × 8640**. Its original device and render time are unknown. Against a 1920 × 1080 reference preview at the default center (−0.5, 0), scale 2 and 100 iterations, the nonblack samples overlapped by **97.76%**. A freshly saved reference PNG matched all 2,073,600 corresponding preview pixels.

On Windows with an NVIDIA GeForce RTX 5090, an OpenGL 4.3 port of the shader took **0.020 ms** for the preview and **0.953 ms** for the export render (median GPU time over 31 dispatches after five warm-ups). These timings exclude readback, encoding and disk writes.
