import CoreGraphics
import CoreText
import Foundation

/// Static stand-in for a captured frame until the capture viewer exists.
///
/// Mimics what the Spectrum Next sends over HDMI in its 50 Hz mode: a 360x288
/// picture (256x192 paper plus border) with every pixel doubled to 720x576.
/// GUESS: the exact border size differs per Next video mode/timing; this only
/// needs to look plausible for tuning the filter.
public enum TestPattern {
    public static let logicalWidth = 360
    public static let logicalHeight = 288

    /// ZX Spectrum palette (normal intensity 0xD7, bright 0xFF).
    static func spectrum(_ index: Int, bright: Bool) -> CGColor {
        let v: CGFloat = bright ? 1.0 : 0xD7 / 255.0
        let b: CGFloat = (index & 1) != 0 ? v : 0
        let r: CGFloat = (index & 2) != 0 ? v : 0
        let g: CGFloat = (index & 4) != 0 ? v : 0
        return CGColor(srgbRed: r, green: g, blue: b, alpha: 1)
    }

    /// The test frame at the Next's HDMI resolution (720x576).
    public static func spectrumNextFrame() -> CGImage {
        let small = logicalFrame()
        let w = logicalWidth * 2
        let h = logicalHeight * 2
        let ctx = makeContext(width: w, height: h)
        ctx.interpolationQuality = .none
        ctx.draw(small, in: CGRect(x: 0, y: 0, width: w, height: h))
        return ctx.makeImage()!
    }

    /// The 360x288 picture before pixel doubling.
    public static func logicalFrame() -> CGImage {
        let W = logicalWidth, H = logicalHeight
        let ctx = makeContext(width: W, height: H)
        ctx.setShouldAntialias(false)
        ctx.setAllowsAntialiasing(false)

        // Top-left based rectangle helper (CoreGraphics is bottom-left based).
        func fill(_ x: Int, _ y: Int, _ w: Int, _ h: Int, _ color: CGColor) {
            ctx.setFillColor(color)
            ctx.fill(CGRect(x: x, y: H - y - h, width: w, height: h))
        }

        let paperX = (W - 256) / 2
        let paperY = (H - 192) / 2

        // Border and paper.
        fill(0, 0, W, H, spectrum(1, bright: false))
        fill(paperX, paperY, 256, 192, spectrum(7, bright: false))

        // Colour bars: normal row then bright row, 8 colours each.
        for i in 0..<8 {
            fill(paperX + i * 32, paperY, 32, 24, spectrum(i, bright: false))
            fill(paperX + i * 32, paperY + 24, 32, 24, spectrum(i, bright: true))
        }

        // Text, Spectrum style: black ink on paper.
        drawText("PIXEL TV  CRT TEST", ctx: ctx, x: paperX + 8, baselineFromTop: paperY + 64, height: H, size: 12)
        drawText("10 PRINT \"HELLO\": GO TO 10", ctx: ctx, x: paperX + 8, baselineFromTop: paperY + 82, height: H, size: 10)

        // Fine detail: 1px checkerboard, vertical and horizontal 1px stripes.
        let detailY = paperY + 96
        for y in 0..<32 {
            for x in 0..<32 where (x + y) % 2 == 0 {
                fill(paperX + 8 + x, detailY + y, 1, 1, spectrum(0, bright: false))
            }
        }
        for x in stride(from: 0, to: 32, by: 2) {
            fill(paperX + 48 + x, detailY, 1, 32, spectrum(0, bright: false))
        }
        for y in stride(from: 0, to: 32, by: 2) {
            fill(paperX + 88, detailY + y, 32, 1, spectrum(0, bright: false))
        }

        // A white-on-black block and a grey ramp (not a real Spectrum thing,
        // but handy to see how the beam width reacts to brightness).
        fill(paperX + 128, detailY, 120, 32, spectrum(0, bright: false))
        fill(paperX + 136, detailY + 8, 48, 16, spectrum(7, bright: true))
        for i in 0..<8 {
            let v = CGFloat(i) / 7
            fill(paperX + 192 + i * 7, detailY + 4, 7, 24, CGColor(srgbRed: v, green: v, blue: v, alpha: 1))
        }

        // Geometry check: a circle and a frame around the paper.
        ctx.setStrokeColor(spectrum(2, bright: true))
        ctx.setLineWidth(1)
        ctx.strokeEllipse(in: CGRect(x: paperX + 8, y: H - (paperY + 186), width: 56, height: 56))
        ctx.setStrokeColor(spectrum(6, bright: true))
        ctx.stroke(CGRect(x: 2.5, y: 2.5, width: CGFloat(W) - 5, height: CGFloat(H) - 5))

        // Big bright sprite-ish blocks to show bloom.
        let colours = [2, 4, 6, 5, 3]
        for (i, c) in colours.enumerated() {
            fill(paperX + 80 + i * 34, paperY + 140, 24, 40, spectrum(c, bright: true))
        }

        return ctx.makeImage()!
    }

    private static func makeContext(width: Int, height: Int) -> CGContext {
        CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                  space: CGColorSpace(name: CGColorSpace.sRGB)!,
                  bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    }

    private static func drawText(_ text: String, ctx: CGContext, x: Int, baselineFromTop: Int, height: Int, size: CGFloat) {
        let font = CTFontCreateWithName("Menlo-Bold" as CFString, size, nil)
        let attrs: [NSAttributedString.Key: Any] = [
            NSAttributedString.Key(kCTFontAttributeName as String): font,
            NSAttributedString.Key(kCTForegroundColorAttributeName as String): spectrum(0, bright: false),
        ]
        let line = CTLineCreateWithAttributedString(NSAttributedString(string: text, attributes: attrs))
        ctx.saveGState()
        ctx.setShouldAntialias(false)
        ctx.setShouldSmoothFonts(false)
        ctx.textPosition = CGPoint(x: x, y: height - baselineFromTop)
        CTLineDraw(line, ctx)
        ctx.restoreGState()
    }
}
