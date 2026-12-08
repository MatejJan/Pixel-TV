import Foundation

/// Every adjustable knob of the CRT filter. The default value is a clean
/// passthrough (all effects off), so presets only need to set what they use.
public struct CRTParameters: Codable, Hashable, Sendable {
    public enum MaskType: Int, Codable, CaseIterable, Identifiable, Sendable {
        case none
        case apertureGrille
        case shadowMask
        case slotMask

        public var id: Int { rawValue }

        public var displayName: String {
            switch self {
            case .none: return "None"
            case .apertureGrille: return "Aperture grille"
            case .shadowMask: return "Shadow mask"
            case .slotMask: return "Slot mask"
            }
        }
    }

    // MARK: Scanlines

    /// 0 = no scanlines, 1 = full gaussian beam profile.
    public var scanlineStrength: Float = 0
    /// Beam half-width (in line spacings) for dark pixels. Smaller = deeper gaps.
    public var beamWidthDark: Float = 0.2
    /// Beam half-width (in line spacings) for bright pixels. Bright lines bloom into the gaps.
    public var beamWidthBright: Float = 0.45
    /// Number of emulated scanlines over the picture height. 0 = automatic:
    /// half the source height for line-doubled sources (>= 400 lines, e.g. the
    /// Spectrum Next's 720x576 HDMI output gives 288), otherwise the source height.
    public var lineCount: Float = 0

    // MARK: Phosphor mask

    public var mask: MaskType = .none
    public var maskStrength: Float = 0
    /// RGB triads across the picture width (a 14" 80s TV has roughly 400–550).
    /// Rounded so each phosphor is a whole number of display pixels.
    public var maskTriadCount: Float = 480

    // MARK: Glow and geometry

    public var bloomStrength: Float = 0
    /// Bloom blur radius in source pixels.
    public var bloomRadius: Float = 4
    /// 0 = flat screen, 1 = strongly curved tube.
    public var curvature: Float = 0
    /// 0 = square corners, 1 = very round corners.
    public var cornerRadius: Float = 0
    public var vignette: Float = 0
    /// Zooms in so the edges of the picture fall outside the tube, like a real TV.
    public var overscan: Float = 0

    // MARK: Colour

    /// Horizontal beam spread in source pixels. Softens hard pixel edges.
    public var horizontalSoftness: Float = 0
    public var saturation: Float = 1
    public var brightness: Float = 1
    /// Gamma used to decode the captured signal into linear light.
    public var inputGamma: Float = 2.2
    /// Gamma used to encode the result for the Mac display.
    public var outputGamma: Float = 2.2

    public init() {}

    /// Number of emulated scanlines for a given source height.
    public func resolvedLineCount(sourceHeight: Int) -> Float {
        if lineCount > 0 { return lineCount }
        return Float(sourceHeight >= 400 ? sourceHeight / 2 : sourceHeight)
    }
}

/// Describes one slider-style parameter so UIs can be generated generically.
public struct CRTParameterInfo: Identifiable {
    public enum Group: String, CaseIterable {
        case scanlines = "Scanlines"
        case mask = "Phosphor mask"
        case glow = "Glow"
        case geometry = "Geometry"
        case colour = "Colour"
    }

    public let id: String
    public let name: String
    public let group: Group
    public let keyPath: WritableKeyPath<CRTParameters, Float>
    public let range: ClosedRange<Float>

    public static var all: [CRTParameterInfo] {
        [
            .init(id: "scanlineStrength", name: "Scanline strength", group: .scanlines, keyPath: \.scanlineStrength, range: 0...1),
            .init(id: "beamWidthDark", name: "Beam width (dark)", group: .scanlines, keyPath: \.beamWidthDark, range: 0.05...0.6),
            .init(id: "beamWidthBright", name: "Beam width (bright)", group: .scanlines, keyPath: \.beamWidthBright, range: 0.05...0.8),
            .init(id: "lineCount", name: "Line count (0 = auto)", group: .scanlines, keyPath: \.lineCount, range: 0...600),
            .init(id: "maskStrength", name: "Mask strength", group: .mask, keyPath: \.maskStrength, range: 0...1),
            .init(id: "maskTriadCount", name: "Triads across", group: .mask, keyPath: \.maskTriadCount, range: 100...1200),
            .init(id: "bloomStrength", name: "Bloom", group: .glow, keyPath: \.bloomStrength, range: 0...1),
            .init(id: "bloomRadius", name: "Bloom radius", group: .glow, keyPath: \.bloomRadius, range: 0.5...16),
            .init(id: "curvature", name: "Curvature", group: .geometry, keyPath: \.curvature, range: 0...1),
            .init(id: "cornerRadius", name: "Corner radius", group: .geometry, keyPath: \.cornerRadius, range: 0...1),
            .init(id: "vignette", name: "Vignette", group: .geometry, keyPath: \.vignette, range: 0...1),
            .init(id: "overscan", name: "Overscan", group: .geometry, keyPath: \.overscan, range: 0...0.15),
            .init(id: "horizontalSoftness", name: "Horizontal softness", group: .colour, keyPath: \.horizontalSoftness, range: 0...2),
            .init(id: "saturation", name: "Saturation", group: .colour, keyPath: \.saturation, range: 0...2),
            .init(id: "brightness", name: "Brightness", group: .colour, keyPath: \.brightness, range: 0.5...2),
            .init(id: "inputGamma", name: "Input gamma", group: .colour, keyPath: \.inputGamma, range: 1.6...3),
            .init(id: "outputGamma", name: "Output gamma", group: .colour, keyPath: \.outputGamma, range: 1.6...3),
        ]
    }
}
