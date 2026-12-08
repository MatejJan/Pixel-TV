import Metal

/// Mirrors `struct CRTUniforms` in the shader. Only floats, in the same order.
struct CRTUniforms {
    var sourceWidth: Float
    var sourceHeight: Float
    var viewportX: Float
    var viewportY: Float
    var viewportWidth: Float
    var viewportHeight: Float
    var lineCount: Float
    var scanlineStrength: Float
    var beamWidthDark: Float
    var beamWidthBright: Float
    var maskType: Float
    var maskStrength: Float
    var maskSubpixel: Float
    var bloomStrength: Float
    var curvature: Float
    var cornerRadius: Float
    var vignette: Float
    var overscan: Float
    var horizontalSoftness: Float
    var saturation: Float
    var brightness: Float
    var inputGamma: Float
    var outputGamma: Float

    init(_ p: CRTParameters, source: MTLTexture, viewport: MTLViewport) {
        sourceWidth = Float(source.width)
        sourceHeight = Float(source.height)
        viewportX = Float(viewport.originX)
        viewportY = Float(viewport.originY)
        viewportWidth = Float(viewport.width)
        viewportHeight = Float(viewport.height)
        lineCount = p.resolvedLineCount(sourceHeight: source.height)
        scanlineStrength = p.scanlineStrength
        beamWidthDark = p.beamWidthDark
        beamWidthBright = p.beamWidthBright
        maskType = Float(p.mask.rawValue)
        maskStrength = p.maskStrength
        // Whole display pixels per phosphor stripe, so the mask never shimmers.
        let triadPixels = Float(viewport.width) / max(p.maskTriadCount, 1)
        maskSubpixel = max(1, (triadPixels / 3).rounded())
        bloomStrength = p.bloomStrength
        curvature = p.curvature
        cornerRadius = p.cornerRadius
        vignette = p.vignette
        overscan = p.overscan
        horizontalSoftness = p.horizontalSoftness
        saturation = p.saturation
        brightness = p.brightness
        inputGamma = p.inputGamma
        outputGamma = p.outputGamma
    }
}

/// CRT simulation: scanlines, phosphor mask, bloom, curvature, vignette.
///
/// Per frame it runs up to four passes: bloom extract at half the source
/// resolution, horizontal and vertical blur, then the composite into the
/// caller's viewport. Bloom passes are skipped when bloom is 0.
public final class CRTStage: FrameStage {
    public var parameters: CRTParameters
    public let outputPixelFormat: MTLPixelFormat

    private let device: MTLDevice
    private let compositePipeline: MTLRenderPipelineState
    private let extractPipeline: MTLRenderPipelineState
    private let blurPipeline: MTLRenderPipelineState
    private var bloomA: MTLTexture?
    private var bloomB: MTLTexture?

    private static let bloomFormat: MTLPixelFormat = .rgba16Float

    public init(device: MTLDevice,
                outputPixelFormat: MTLPixelFormat = .bgra8Unorm,
                parameters: CRTParameters = CRTParameters()) throws {
        self.device = device
        self.outputPixelFormat = outputPixelFormat
        self.parameters = parameters
        compositePipeline = try CRTShaderLibrary.pipeline(device: device, fragment: "crt_composite", pixelFormat: outputPixelFormat)
        extractPipeline = try CRTShaderLibrary.pipeline(device: device, fragment: "crt_bloom_extract", pixelFormat: Self.bloomFormat)
        blurPipeline = try CRTShaderLibrary.pipeline(device: device, fragment: "crt_blur", pixelFormat: Self.bloomFormat)
    }

    public func encode(commandBuffer: MTLCommandBuffer, source: MTLTexture,
                       renderPass: MTLRenderPassDescriptor, viewport: MTLViewport) {
        var uniforms = CRTUniforms(parameters, source: source, viewport: viewport)
        let uniformLength = MemoryLayout<CRTUniforms>.stride

        var bloomTexture: MTLTexture = source
        if parameters.bloomStrength > 0.001, let targets = bloomTargets(for: source) {
            let (a, b) = targets
            // Extract (and decode to linear) at half resolution.
            draw(into: a, commandBuffer: commandBuffer, label: "Bloom extract") { enc in
                enc.setRenderPipelineState(extractPipeline)
                enc.setFragmentTexture(source, index: 0)
                enc.setFragmentBytes(&uniforms, length: uniformLength, index: 0)
            }
            // Radius is in source pixels; bloom texture is half size, 4 taps each side.
            let step = max(parameters.bloomRadius, 0.1) / 2 / 4
            var horizontal = SIMD2<Float>(step / Float(a.width), 0)
            var vertical = SIMD2<Float>(0, step / Float(a.height))
            draw(into: b, commandBuffer: commandBuffer, label: "Bloom blur H") { enc in
                enc.setRenderPipelineState(blurPipeline)
                enc.setFragmentTexture(a, index: 0)
                enc.setFragmentBytes(&horizontal, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            }
            draw(into: a, commandBuffer: commandBuffer, label: "Bloom blur V") { enc in
                enc.setRenderPipelineState(blurPipeline)
                enc.setFragmentTexture(b, index: 0)
                enc.setFragmentBytes(&vertical, length: MemoryLayout<SIMD2<Float>>.stride, index: 0)
            }
            bloomTexture = a
        } else {
            uniforms.bloomStrength = 0
        }

        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: renderPass) else { return }
        enc.label = "CRT composite"
        enc.setViewport(viewport)
        enc.setRenderPipelineState(compositePipeline)
        enc.setFragmentTexture(source, index: 0)
        enc.setFragmentTexture(bloomTexture, index: 1)
        enc.setFragmentBytes(&uniforms, length: uniformLength, index: 0)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    // MARK: - Private

    private func draw(into target: MTLTexture, commandBuffer: MTLCommandBuffer, label: String,
                      setup: (MTLRenderCommandEncoder) -> Void) {
        let pass = MTLRenderPassDescriptor()
        pass.colorAttachments[0].texture = target
        pass.colorAttachments[0].loadAction = .dontCare
        pass.colorAttachments[0].storeAction = .store
        guard let enc = commandBuffer.makeRenderCommandEncoder(descriptor: pass) else { return }
        enc.label = label
        setup(enc)
        enc.drawPrimitives(type: .triangle, vertexStart: 0, vertexCount: 3)
        enc.endEncoding()
    }

    private func bloomTargets(for source: MTLTexture) -> (MTLTexture, MTLTexture)? {
        let width = max(source.width / 2, 1)
        let height = max(source.height / 2, 1)
        if let a = bloomA, let b = bloomB, a.width == width, a.height == height {
            return (a, b)
        }
        let desc = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: Self.bloomFormat,
                                                            width: width, height: height, mipmapped: false)
        desc.usage = [.renderTarget, .shaderRead]
        desc.storageMode = .private
        guard let a = device.makeTexture(descriptor: desc),
              let b = device.makeTexture(descriptor: desc) else { return nil }
        a.label = "Bloom A"
        b.label = "Bloom B"
        bloomA = a
        bloomB = b
        return (a, b)
    }
}
