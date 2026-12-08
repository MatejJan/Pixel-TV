import CoreGraphics
import Foundation
import ImageIO
import Metal
import MetalKit

/// Renders a stage into an image without a window. Used by `crt-render` and
/// handy for tests and screenshots.
public final class OffscreenRenderer {
    public let device: MTLDevice
    private let queue: MTLCommandQueue
    private let loader: MTKTextureLoader

    public init(device: MTLDevice? = MTLCreateSystemDefaultDevice()) throws {
        guard let device else { throw CRTFilterError.noMetalDevice }
        guard let queue = device.makeCommandQueue() else { throw CRTFilterError.cannotCreate("command queue") }
        self.device = device
        self.queue = queue
        self.loader = MTKTextureLoader(device: device)
    }

    /// Uploads an image as a raw (non-sRGB) texture: the shaders do their own gamma.
    public func makeTexture(from image: CGImage) throws -> MTLTexture {
        try Self.makeTexture(from: image, loader: loader)
    }

    public static func makeTexture(from image: CGImage, loader: MTKTextureLoader) throws -> MTLTexture {
        try loader.newTexture(cgImage: image, options: [
            .SRGB: false,
            .textureUsage: NSNumber(value: MTLTextureUsage.shaderRead.rawValue),
            .textureStorageMode: NSNumber(value: MTLStorageMode.private.rawValue),
        ])
    }

    /// Renders `source` through `stage` into a black `width` x `height` image,
    /// with the picture filling `viewport` (defaults to the whole image).
    public func render(stage: FrameStage, source: MTLTexture, width: Int, height: Int,
                       viewport: MTLViewport? = nil) throws -> CGImage {
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: stage.outputPixelFormat,
                                                            width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .managed
        guard let target = device.makeTexture(descriptor: desc),
              let commandBuffer = queue.makeCommandBuffer() else {
            throw CRTFilterError.cannotCreate("render target")
        }

        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .clear
        pass.colorAttachments[0].clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        pass.colorAttachments[0].storeAction = .store

        let vp = viewport ?? MTLViewport(originX: 0, originY: 0, width: Double(width), height: Double(height), znear: 0, zfar: 1)
        stage.encode(commandBuffer: commandBuffer, source: source, renderPass: pass, viewport: vp)

        if let blit = commandBuffer.makeBlitCommandEncoder() {
            blit.synchronize(resource: target)
            blit.endEncoding()
        }
        commandBuffer.commit()
        commandBuffer.waitUntilCompleted()
        if let error = commandBuffer.error { throw error }

        let bytesPerRow = width * 4
        var bytes = [UInt8](repeating: 0, count: bytesPerRow * height)
        target.getBytes(&bytes, bytesPerRow: bytesPerRow, from: MTLRegionMake2D(0, 0, width, height), mipmapLevel: 0)

        let bitmapInfo: UInt32
        switch stage.outputPixelFormat {
        case .bgra8Unorm, .bgra8Unorm_srgb:
            bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.noneSkipFirst.rawValue
        default:
            bitmapInfo = CGImageAlphaInfo.noneSkipLast.rawValue
        }
        guard let provider = CGDataProvider(data: Data(bytes) as CFData),
              let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: bytesPerRow, space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                  bitmapInfo: CGBitmapInfo(rawValue: bitmapInfo), provider: provider,
                                  decode: nil, shouldInterpolate: false, intent: .defaultIntent) else {
            throw CRTFilterError.cannotCreate("output image")
        }
        return image
    }

    /// Fits a rectangle of `aspect` (width / height) centred inside `size`.
    public static func fitViewport(width: Double, height: Double, aspect: Double) -> MTLViewport {
        var w = width
        var h = width / aspect
        if h > height {
            h = height
            w = height * aspect
        }
        return MTLViewport(originX: ((width - w) / 2).rounded(), originY: ((height - h) / 2).rounded(),
                           width: w.rounded(), height: h.rounded(), znear: 0, zfar: 1)
    }

    public static func writePNG(_ image: CGImage, to url: URL) throws {
        guard let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw CRTFilterError.cannotCreate("PNG at \(url.path)")
        }
        CGImageDestinationAddImage(dest, image, nil)
        if !CGImageDestinationFinalize(dest) {
            throw CRTFilterError.cannotCreate("PNG at \(url.path)")
        }
    }
}
