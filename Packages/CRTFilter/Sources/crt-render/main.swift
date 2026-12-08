import CoreGraphics
import CRTFilter
import Foundation
import ImageIO

// Renders the test image (or --input image) through CRT presets to PNG files.
//
//   swift run crt-render [--preset <id>|all] [--input <image>] [--output <dir>]
//                        [--width 1440] [--height 1080]
//
// Each preset is written to <output>/<preset-id>.png. The picture is fitted
// as 4:3 into the output size, the way the Spectrum Next intends it to look.

func usage() -> Never {
    let ids = CRTPreset.all.map(\.id).joined(separator: ", ")
    print("""
    usage: crt-render [--preset <id>|all] [--input <image>] [--output <dir>] [--width N] [--height N]
    presets: \(ids)
    """)
    exit(2)
}

var presetArg = "all"
var inputPath: String?
var outputDir = "crt-renders"
var width = 1440
var height = 1080

var args = Array(CommandLine.arguments.dropFirst())
while !args.isEmpty {
    let flag = args.removeFirst()
    guard !args.isEmpty else { usage() }
    let value = args.removeFirst()
    switch flag {
    case "--preset": presetArg = value
    case "--input": inputPath = value
    case "--output": outputDir = value
    case "--width": width = Int(value) ?? width
    case "--height": height = Int(value) ?? height
    default: usage()
    }
}

let presets: [CRTPreset]
if presetArg == "all" {
    presets = CRTPreset.all
} else if let preset = CRTPreset.named(presetArg) {
    presets = [preset]
} else {
    usage()
}

do {
    let renderer = try OffscreenRenderer()
    let image: CGImage
    if let inputPath {
        let url = URL(fileURLWithPath: inputPath) as CFURL
        guard let src = CGImageSourceCreateWithURL(url, nil),
              let loaded = CGImageSourceCreateImageAtIndex(src, 0, nil) else {
            print("Could not read \(inputPath)")
            exit(1)
        }
        image = loaded
    } else {
        image = TestPattern.spectrumNextFrame()
    }
    let source = try renderer.makeTexture(from: image)
    let stage = try CRTStage(device: renderer.device)
    let viewport = OffscreenRenderer.fitViewport(width: Double(width), height: Double(height), aspect: 4.0 / 3.0)

    let outURL = URL(fileURLWithPath: outputDir, isDirectory: true)
    try FileManager.default.createDirectory(at: outURL, withIntermediateDirectories: true)

    for preset in presets {
        stage.parameters = preset.parameters
        let start = Date()
        let result = try renderer.render(stage: stage, source: source, width: width, height: height, viewport: viewport)
        let file = outURL.appendingPathComponent("\(preset.id).png")
        try OffscreenRenderer.writePNG(result, to: file)
        print(String(format: "%@ -> %@ (%.1f ms)", preset.name, file.path, Date().timeIntervalSince(start) * 1000))
    }
} catch {
    print("crt-render failed: \(error)")
    exit(1)
}
