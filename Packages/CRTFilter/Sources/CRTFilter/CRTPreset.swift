import Foundation

/// A named set of CRT parameters.
///
/// NOTE: these values are a first pass tuned by eye against the built-in test
/// image, not measured from real hardware. Expect to tweak them once real
/// Spectrum Next capture is running.
public struct CRTPreset: Identifiable, Hashable, Sendable {
    public let id: String
    public let name: String
    public let summary: String
    public let parameters: CRTParameters

    public init(id: String, name: String, summary: String, parameters: CRTParameters) {
        self.id = id
        self.name = name
        self.summary = summary
        self.parameters = parameters
    }

    public static func named(_ id: String) -> CRTPreset? {
        all.first { $0.id == id }
    }

    public static let all: [CRTPreset] = [off, scanlines, studioMonitor, livingRoomTV, portableTV, arcade]

    /// Untouched digital picture.
    public static let off = CRTPreset(
        id: "off", name: "Off", summary: "Clean digital picture, no effects.",
        parameters: CRTParameters())

    /// Just scanlines on a flat screen, for people who want the lines and nothing else.
    public static let scanlines: CRTPreset = {
        var p = CRTParameters()
        p.scanlineStrength = 0.7
        p.beamWidthDark = 0.22
        p.beamWidthBright = 0.42
        p.brightness = 1.15
        return CRTPreset(id: "scanlines", name: "Scanlines only",
                         summary: "Flat screen with clean scanlines.", parameters: p)
    }()

    /// Sharp, high-end monitor with an aperture grille and a nearly flat tube.
    public static let studioMonitor: CRTPreset = {
        var p = CRTParameters()
        p.scanlineStrength = 0.85
        p.beamWidthDark = 0.18
        p.beamWidthBright = 0.4
        p.mask = .apertureGrille
        p.maskStrength = 0.35
        p.maskTriadCount = 600
        p.bloomStrength = 0.08
        p.bloomRadius = 3
        p.curvature = 0.15
        p.cornerRadius = 0.08
        p.vignette = 0.1
        p.horizontalSoftness = 0.2
        p.brightness = 1.15
        return CRTPreset(id: "studio-monitor", name: "Studio monitor",
                         summary: "Sharp aperture-grille monitor, almost flat.", parameters: p)
    }()

    /// The family TV the Spectrum was plugged into: shadow mask, curved glass, soft glow.
    public static let livingRoomTV: CRTPreset = {
        var p = CRTParameters()
        p.scanlineStrength = 0.55
        p.beamWidthDark = 0.25
        p.beamWidthBright = 0.5
        p.mask = .shadowMask
        p.maskStrength = 0.4
        p.maskTriadCount = 450
        p.bloomStrength = 0.22
        p.bloomRadius = 5
        p.curvature = 0.55
        p.cornerRadius = 0.25
        p.vignette = 0.35
        p.overscan = 0.03
        p.horizontalSoftness = 0.7
        p.saturation = 1.1
        p.brightness = 1.15
        p.inputGamma = 2.4
        return CRTPreset(id: "living-room-tv", name: "80s living room TV",
                         summary: "Shadow-mask family TV with curved glass and soft glow.", parameters: p)
    }()

    /// Small portable set: very curved, blurry, washed out.
    public static let portableTV: CRTPreset = {
        var p = CRTParameters()
        p.scanlineStrength = 0.45
        p.beamWidthDark = 0.3
        p.beamWidthBright = 0.55
        p.mask = .shadowMask
        p.maskStrength = 0.3
        p.maskTriadCount = 320
        p.bloomStrength = 0.35
        p.bloomRadius = 7
        p.curvature = 0.85
        p.cornerRadius = 0.4
        p.vignette = 0.55
        p.overscan = 0.05
        p.horizontalSoftness = 1.2
        p.saturation = 0.85
        p.brightness = 1.1
        p.inputGamma = 2.5
        return CRTPreset(id: "portable-tv", name: "Portable TV",
                         summary: "Small, very curved and soft bedroom portable.", parameters: p)
    }()

    /// Arcade-style slot mask with strong scanlines.
    public static let arcade: CRTPreset = {
        var p = CRTParameters()
        p.scanlineStrength = 1
        p.beamWidthDark = 0.15
        p.beamWidthBright = 0.45
        p.mask = .slotMask
        p.maskStrength = 0.45
        p.maskTriadCount = 400
        p.bloomStrength = 0.18
        p.bloomRadius = 4
        p.curvature = 0.35
        p.cornerRadius = 0.12
        p.vignette = 0.2
        p.horizontalSoftness = 0.4
        p.saturation = 1.15
        p.brightness = 1.25
        return CRTPreset(id: "arcade", name: "Arcade cabinet",
                         summary: "Slot mask with deep scanlines and saturated colour.", parameters: p)
    }()
}
