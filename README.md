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

## Verify an export

Run the [export test](MandelbrotGPUTests/ExportTests.swift) on a Mac with Metal. It renders an off-center 1920 × 1080 preview, saves a full-size PNG through the app, then reopens the file and checks its format and dimensions. Allow enough memory for multiple 506 MiB bitmaps.

```sh
xcodebuild test -project MandelbrotGPU.xcodeproj -scheme MandelbrotGPU \
  -destination 'platform=macOS' -only-testing:MandelbrotGPUTests/ExportTests
```

The test compares a grid of preview pixels with PNG pixels at eight times the x and y coordinates. It requires more than 95% overlap between the two sets of nonblack samples. This keeps the large black background from hiding a shifted or cropped image. The console reports the Metal device and GPU time for each render, excluding PNG encoding and disk writes.

### Reference measurements

The [example PNG](mandelbrot_16k.png) decoded at **15360 × 8640**. Its original device and render time are unknown. Against a 1920 × 1080 reference preview at the default center (−0.5, 0), scale 2 and 100 iterations, the nonblack samples overlapped by **97.76%**. A freshly saved reference PNG matched all 2,073,600 corresponding preview pixels.

On Windows with an NVIDIA GeForce RTX 5090, an OpenGL 4.3 port of the shader took **0.020 ms** for the preview and **0.953 ms** for the export render (median GPU time over 31 dispatches after five warm-ups). These timings exclude readback, encoding and disk writes. Native macOS Metal timings remain unmeasured.
