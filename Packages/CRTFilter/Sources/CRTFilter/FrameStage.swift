import Foundation
import Metal

/// A pluggable step that draws a source frame into part of a render target.
///
/// The capture viewer owns the drawable and decides where the picture goes
/// (for example a 4:3 rectangle inside the window or inside a TV frame). It
/// passes that rectangle as `viewport`; the stage only draws inside it and
/// leaves the rest of the target alone. Swap stages to switch effects.
public protocol FrameStage: AnyObject {
    /// Pixel format of the render target this stage was built for.
    var outputPixelFormat: MTLPixelFormat { get }

    /// Encodes the work for one frame. `renderPass` must target a texture of
    /// `outputPixelFormat`; its load action is respected (clear it yourself
    /// if you want black around the picture).
    func encode(commandBuffer: MTLCommandBuffer,
                source: MTLTexture,
                renderPass: MTLRenderPassDescriptor,
                viewport: MTLViewport)
}

public enum CRTFilterError: Error, CustomStringConvertible {
    case noMetalDevice
    case cannotCreate(String)

    public var description: String {
        switch self {
        case .noMetalDevice: return "No Metal device available."
        case .cannotCreate(let what): return "Could not create \(what)."
        }
    }
}

/// Shader library compiled once per device.
enum CRTShaderLibrary {
    private static var cache: [UInt64: MTLLibrary] = [:]
    private static let lock = NSLock()

    static func library(for device: MTLDevice) throws -> MTLLibrary {
        lock.lock()
        defer { lock.unlock() }
        if let lib = cache[device.registryID] { return lib }
        let lib = try device.makeLibrary(source: CRTShaderSource.code, options: nil)
        cache[device.registryID] = lib
        return lib
    }

    static func pipeline(device: MTLDevice, fragment: String, pixelFormat: MTLPixelFormat) throws -> MTLRenderPipelineState {
        let lib = try library(for: device)
        guard let vertexFn = lib.makeFunction(name: "crt_fullscreen_vertex"),
              let fragmentFn = lib.makeFunction(name: fragment) else {
            throw CRTFilterError.cannotCreate("shader function \(fragment)")
        }
        let desc = MTLRenderPipelineDescriptor()
        desc.label = fragment
        desc.vertexFunction = vertexFn
        desc.fragmentFunction = fragmentFn
        desc.colorAttachments[0].pixelFormat = pixelFormat
        return try device.makeRenderPipelineState(descriptor: desc)
    }
}

/// Draws the source unchanged (bilinear scaled). Use when the filter is off.
public final class PassthroughStage: FrameStage {
    public let outputPixelFormat: MTLPixelFormat
    private let pipeline: MTLRenderPipelineState

    public init(device: MTLDevice, outputPixelFormat: MTLPixelFormat = .bgra8Unorm) throws {
        self.outputPixelFormat = outputPixelFormat
        self.pipeline = try CRTShaderLibrary.pipeline(device: device, fragment: "crt_passthrough", pixelFormat: outputPixelFormat)
    }

    public func encode(commandBuffer: MTLCommandBuffer, source: MTLTexture,
                       renderPass: MTLRenderPassDescriptor, viewport: MTLViewport) {
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }
        enc.label = "Passthrough"
        enc.setViewport(viewport)
        enc.setRenderPipelineState(pipeline)
        enc.setFragmentTexture(source, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }
}
