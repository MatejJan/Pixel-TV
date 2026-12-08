# CRTFilter

Self-contained Metal CRT filter for Pixel TV. It has no dependency on the capture code, so the app links it as a local Swift package.

## What it does

- **Scanlines**: a gaussian beam per emulated line. Bright lines get a wider beam than dark ones, like a real CRT. The line count is automatic: the Spectrum Next's 720x576 HDMI output is line-doubled, so it gets 288 lines. You can also set it by hand.
- **Phosphor mask**: aperture grille, shadow mask or slot mask, drawn in display pixels. The triad size is rounded to whole pixels so the mask doesn't shimmer.
- **Bloom**: a half-resolution two-pass gaussian glow, added in linear light.
- **Geometry**: screen curvature, rounded corners, vignette and overscan.
- **Colour**: horizontal beam softness, saturation, brightness, and input/output gamma.

Each of these is a field on `CRTParameters`. `CRTParameterInfo.all` describes the sliders (name, group, range), so a settings UI can be generated from it. `CRTPreset.all` holds the presets: Off, Scanlines only, Studio monitor, 80s living room TV, Portable TV and Arcade cabinet.

## Using it from the app

```swift
let crt = try CRTStage(device: device, outputPixelFormat: view.colorPixelFormat)
crt.parameters = CRTPreset.livingRoomTV.parameters

// per frame, with the captured frame as an MTLTexture:
let viewport = /* the 4:3 rectangle where the picture goes (e.g. inside the TV frame) */
crt.encode(commandBuffer: cb, source: capturedTexture, renderPass: pass, viewport: viewport)
```

`FrameStage` is the pluggable piece. `CRTStage` and `PassthroughStage` both implement it, so the viewer can switch effects (or add new ones) without changing its render loop. A stage only draws inside the viewport it is given. Clearing the rest, and drawing anything around it such as a TV background, is the caller's job.

The shader source is compiled at runtime (`makeLibrary(source:)`), so `swift build` works without Xcode's Metal toolchain.

## Tools

```sh
cd Packages/CRTFilter
swift run crt-render --output /tmp/crt     # renders the test image through every preset to PNG
swift run CRTPreview                        # live preview with a slider for every parameter
```

`crt-render --input some-capture.png` runs a real screenshot through the presets.

## Known guesses

- The preset values were tuned by eye against the built-in test image, not compared with real TVs.
- The test image assumes a 360x288 picture pixel-doubled to 720x576 (the Next's 50 Hz HDMI mode). The exact border size depends on the Next's video timing.
- The source texture is treated as gamma 2.2 encoded RGB in a non-sRGB texture. If the capture path delivers sRGB textures or YUV, the gamma handling needs revisiting.
