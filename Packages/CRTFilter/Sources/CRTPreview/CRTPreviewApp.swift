import AppKit
import CRTFilter
import ImageIO
import MetalKit
import SwiftUI
import UniformTypeIdentifiers

// Live tuning tool: shows the test image (or any image you open) through the
// CRT filter, with a preset picker and a slider for every parameter.
//   swift run CRTPreview

@main
struct CRTPreviewApp: App {
    init() {
        // Needed when launched from `swift run` rather than as a .app bundle.
        NSApplication.shared.setActivationPolicy(.regular)
        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    var body: some Scene {
        WindowGroup("CRT Preview") {
            ContentView()
                .frame(minWidth: 900, minHeight: 560)
        }
    }
}

final class PreviewModel: ObservableObject {
    @Published var parameters = CRTPreset.livingRoomTV.parameters
    @Published var presetID: String = CRTPreset.livingRoomTV.id
    @Published var bypass = false
    @Published var image: CGImage = TestPattern.spectrumNextFrame()

    func apply(presetID: String) {
        guard let preset = CRTPreset.named(presetID) else { return }
        self.presetID = presetID
        parameters = preset.parameters
    }

    func openImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.image]
        guard panel.runModal() == .OK, let url = panel.url,
              let src = CGImageSourceCreateWithURL(url as CFURL, nil),
              let img = CGImageSourceCreateImageAtIndex(src, 0, nil) else { return }
        image = img
    }

    func copyJSON() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        guard let data = try? encoder.encode(parameters), let text = String(data: data, encoding: .utf8) else { return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
    }
}

struct ContentView: View {
    @StateObject private var model = PreviewModel()

    var body: some View {
        HSplitView {
            CRTMetalView(parameters: model.parameters, bypass: model.bypass, image: model.image)
                .frame(minWidth: 480)
            controls
                .frame(minWidth: 300, idealWidth: 320, maxWidth: 380)
        }
    }

    private var controls: some View {
        Form {
            Section {
                Picker("Preset", selection: Binding(get: { model.presetID }, set: { model.apply(presetID: $0) })) {
                    ForEach(CRTPreset.all) { preset in
                        Text(preset.name).tag(preset.id)
                    }
                }
                Toggle("Bypass filter", isOn: $model.bypass)
                HStack {
                    Button("Open image…") { model.openImage() }
                    Button("Test image") { model.image = TestPattern.spectrumNextFrame() }
                    Button("Copy JSON") { model.copyJSON() }
                }
            }
            Section("Phosphor mask type") {
                Picker("Mask", selection: $model.parameters.mask) {
                    ForEach(CRTParameters.MaskType.allCases) { type in
                        Text(type.displayName).tag(type)
                    }
                }
            }
            ForEach(CRTParameterInfo.Group.allCases, id: \.self) { group in
                Section(group.rawValue) {
                    ForEach(CRTParameterInfo.all.filter { $0.group == group }) { info in
                        VStack(alignment: .leading, spacing: 2) {
                            HStack {
                                Text(info.name)
                                Spacer()
                                Text(String(format: "%.2f", model.parameters[keyPath: info.keyPath]))
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                            Slider(value: Binding(
                                get: { Double(model.parameters[keyPath: info.keyPath]) },
                                set: { model.parameters[keyPath: info.keyPath] = Float($0) }
                            ), in: Double(info.range.lowerBound)...Double(info.range.upperBound))
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

struct CRTMetalView: NSViewRepresentable {
    var parameters: CRTParameters
    var bypass: Bool
    var image: CGImage

    func makeCoordinator() -> Renderer { Renderer() }

    func makeNSView(context: Context) -> MTKView {
        let view = MTKView(frame: .zero, device: context.coordinator.device)
        view.colorPixelFormat = .bgra8Unorm
        view.clearColor = MTLClearColor(red: 0, green: 0, blue: 0, alpha: 1)
        view.preferredFramesPerSecond = 60
        (view.layer as? CAMetalLayer)?.colorspace = CGColorSpace(name: CGColorSpace.sRGB)
        view.delegate = context.coordinator
        return view
    }

    func updateNSView(_ view: MTKView, context: Context) {
        context.coordinator.update(parameters: parameters, bypass: bypass, image: image)
    }

    final class Renderer: NSObject, MTKViewDelegate {
        let device: MTLDevice
        private let queue: MTLCommandQueue
        private let loader: MTKTextureLoader
        private let crt: CRTStage
        private let passthrough: PassthroughStage
        private var bypass = false
        private var image: CGImage?
        private var texture: MTLTexture?

        override init() {
            device = MTLCreateSystemDefaultDevice()!
            queue = device.makeCommandQueue()!
            loader = MTKTextureLoader(device: device)
            do {
                crt = try CRTStage(device: device)
                passthrough = try PassthroughStage(device: device)
            } catch {
                fatalError("Could not build CRT shaders: \(error)")
            }
        }

        func update(parameters: CRTParameters, bypass: Bool, image: CGImage) {
            crt.parameters = parameters
            self.bypass = bypass
            if image !== self.image {
                self.image = image
                texture = try? OffscreenRenderer.makeTexture(from: image, loader: loader)
            }
        }

        func mtkView(_ view: MTKView, drawableSizeWillChange size: CGSize) {}

        func draw(in view: MTKView) {
            guard let texture,
                  let pass = view.currentRenderPassDescriptor,
                  let drawable = view.currentDrawable,
                  let commandBuffer = queue.makeCommandBuffer() else { return }
            pass.colorAttachments[0].loadAction = .clear
            let size = view.drawableSize
            // The Next sends 4:3 content in a 5:4 (720x576) frame; always show it as 4:3.
            let viewport = OffscreenRenderer.fitViewport(width: size.width, height: size.height, aspect: 4.0 / 3.0)
            let stage: FrameStage = bypass ? passthrough : crt
            stage.encode(commandBuffer: commandBuffer, source: texture, renderPass: pass, viewport: viewport)
            commandBuffer.present(drawable)
            commandBuffer.commit()
        }
    }
}
