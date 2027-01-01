# Native Metal verification

Both test suites passed with **2 tests, 0 failures and 0 skips** on [PR #2](https://github.com/rakdcolon/MandelbrotGPU/pull/2) at `31d753c6849e4ecebac02a2ff2eb64c2a1393149`. The live window check used the same clean revision.

The machine was a MacBook Pro (Mac16,8) with a 16-core Apple M4 Pro GPU and 24 GB of unified memory, running macOS 27.3 (26C5035r), Xcode 26.4.1 (17E202) and Metal compiler 32023.883. Xcode compiled the shader and linked `default.metallib`.

## Repeat the tests

The first build stopped at signing because the Mac lacked a development certificate for the project's team. These command-line overrides use local ad hoc signing without changing the project.

```sh
TEST_RUNNER_MTL_DEBUG_LAYER=1 xcodebuild test \
  -project MandelbrotGPU.xcodeproj -scheme MandelbrotGPU \
  -destination 'platform=macOS' \
  -only-testing:MandelbrotGPUTests/PreviewResizeTests \
  -only-testing:MandelbrotGPUTests/ExportTests \
  CODE_SIGN_IDENTITY=- DEVELOPMENT_TEAM=
```

The resize test dispatched **120 × 80 → 216 × 144 → 168 × 112**. Center (0.5, 0.25) and scale 1 stayed fixed. The export test decoded a 15360 × 8640 PNG with **100% foreground overlap** against the off-center 1920 × 1080 preview.

The extended tests also passed with Metal API Validation enabled. All three sizes returned the same BGRA probes, `(16, 148, 40, 255)`, `(120, 16, 39, 255)` and `(0, 0, 0, 255)`. After the 16K dispatch, the first manual draw on the paused Metal view wrote directly to its 1920 × 1080 drawable with a matching grid and unchanged camera.

## Live window

With `MTL_DEBUG_LAYER=1`, LLDB delivered drag and scroll events to the running view. After the camera settled, the center was (−0.749999762, 0.14814809), scale 0.800000309 and iteration limit 100. These values stayed fixed through both resizes and the save. At each `dispatchThreads` breakpoint, compare `threadsPerGrid` with the acquired `drawable.texture` in the calling `draw(in:)` frame.

| Stage | View in points | Drawable in pixels | Compute grid |
| --- | --- | --- | --- |
| Settled | 1536 × 864 | 3072 × 1728 | 3072 × 1728 × 1 |
| Grown | 1728 × 972 | 3456 × 1944 | 3456 × 1944 × 1 |
| Shrunk | 1536 × 864 | 3072 × 1728 | 3072 × 1728 × 1 |
| First draw after export | 1536 × 864 | 3072 × 1728 | 3072 × 1728 × 1 |

For each capture, LLDB added a blit from the drawable to a shared buffer before presentation. After command completion, the comparison used RGB channel order and integer pixel coordinates without filtering.

- The two sizes share a 384 × 216 sampling grid. All 82,944 RGB samples matched at strides 8 and 9. Shrinking back reproduced the entire first frame.
- LLDB called the running renderer's `exportCurrentImage(to:)` directly, bypassing the save panel. The fresh PNG decoded at 15360 × 8640. All 5,308,416 preview pixels matched PNG coordinates (5x, 5y), including 242,345 nonblack pixels.
- The first frame after saving matched the pre-export frame exactly. Another drag moved the center to (−0.838888645, 0.14814809) and scrolling changed the scale to 0.320000172. Both changed the rendered pixels. Metal API Validation reported no errors.

## GPU time on the clean revision

| Run | Preview | 15360 × 8640 export |
| --- | --- | --- |
| Export test | 1.788 ms at 1920 × 1080 | 66.867 ms |
| Live window with validation | 12.159 ms at 3072 × 1728 | 60.728 ms |

Each value is one completed command buffer's `gpuEndTime - gpuStartTime` in milliseconds. The live preview timing used a separate frame without the capture blit. Readback, PNG encoding and disk writes are excluded. The two runs used different cameras.
