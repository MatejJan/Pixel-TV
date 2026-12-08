import SwiftUI

/// Lets the user mark where the screen is in a background image: drag the rectangle to
/// move it, drag its corners to resize, or type exact pixel values. Saves to the image's
/// sidecar JSON.
public struct ScreenAreaEditor: View {
    @ObservedObject var store: TVBackgroundStore
    @State private var draft: TVBackground
    @State private var dragStart: CGRect?
    @State private var errorMessage: String?
    @Environment(\.dismiss) private var dismiss

    public init(store: TVBackgroundStore, background: TVBackground) {
        self.store = store
        _draft = State(initialValue: background)
    }

    private enum Handle: CaseIterable { case topLeft, topRight, bottomLeft, bottomRight }

    public var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Screen area for “\(draft.name)”").font(.headline)
            Text("Drag the yellow rectangle over the TV's screen. Corners resize it. Values are in image pixels (\(Int(draft.pixelSize.width)) × \(Int(draft.pixelSize.height))).")
                .font(.callout)
                .foregroundStyle(.secondary)

            GeometryReader { geometry in
                let layout = TVFrameLayout(
                    container: geometry.size,
                    imagePixelSize: draft.pixelSize,
                    screenRect: draft.screenRect,
                    pictureAspect: 4.0 / 3.0,
                    pictureFit: .stretchToScreen
                )
                ZStack(alignment: .topLeading) {
                    TVFrameView(background: draft, pictureFit: .stretchToScreen) {
                        TVTestPattern()
                    }
                    Rectangle()
                        .strokeBorder(Color.yellow, lineWidth: 2)
                        .contentShape(Rectangle())
                        .place(in: layout.screenFrame)
                        .gesture(dragGesture(scale: layout.scale) { start, delta in
                            start.offsetBy(dx: delta.width, dy: delta.height)
                        })
                    ForEach(Handle.allCases, id: \.self) { handle in
                        let point = point(of: handle, in: layout.screenFrame)
                        Circle()
                            .fill(Color.yellow)
                            .frame(width: 14, height: 14)
                            .position(point)
                            .gesture(dragGesture(scale: layout.scale) { start, delta in
                                resized(start, handle: handle, by: delta)
                            })
                    }
                }
            }
            .frame(minWidth: 640, minHeight: 360)

            HStack {
                pixelField("X", value: \.origin.x)
                pixelField("Y", value: \.origin.y)
                pixelField("Width", value: \.size.width)
                pixelField("Height", value: \.size.height)
                Button("Make 4:3") {
                    let rect = draft.screenRect
                    draft.screenRect = TVFrameLayout.aspectFit(4.0 / 3.0, in: rect)
                }
            }
            HStack {
                Text("Corner radius")
                TextField("", value: Binding(
                    get: { Double(draft.screenCornerRadius) },
                    set: { draft.screenCornerRadius = CGFloat($0) }
                ), format: .number)
                    .frame(width: 60)
                Picker("Picture", selection: $draft.pictureLayer) {
                    Text("Behind image (transparent screen)").tag(TVBackground.PictureLayer.behindImage)
                    Text("On top of image").tag(TVBackground.PictureLayer.aboveImage)
                }
                .fixedSize()
            }
            if let errorMessage {
                Text(errorMessage).foregroundStyle(.red)
            }
            HStack {
                Spacer()
                Button("Cancel", role: .cancel) { dismiss() }
                    .keyboardShortcut(.cancelAction)
                Button("Save") {
                    do {
                        try store.save(draft)
                        dismiss()
                    } catch {
                        errorMessage = "Couldn't save: \(error.localizedDescription)"
                    }
                }
                .keyboardShortcut(.defaultAction)
            }
        }
        .padding()
        .frame(minWidth: 720, minHeight: 560)
    }

    private func pixelField(_ label: String, value: WritableKeyPath<CGRect, CGFloat>) -> some View {
        HStack(spacing: 4) {
            Text(label)
            TextField(label, value: Binding(
                get: { Double(draft.screenRect[keyPath: value].rounded()) },
                set: { draft.screenRect[keyPath: value] = CGFloat($0) }
            ), format: .number)
            .frame(width: 64)
        }
    }

    private func dragGesture(scale: CGFloat, update: @escaping (CGRect, CGSize) -> CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                let start = dragStart ?? draft.screenRect
                dragStart = start
                let delta = CGSize(width: value.translation.width / scale, height: value.translation.height / scale)
                draft.screenRect = clamp(update(start, delta).standardized)
            }
            .onEnded { _ in
                dragStart = nil
                draft.screenRect = draft.screenRect.integral
            }
    }

    private func point(of handle: Handle, in rect: CGRect) -> CGPoint {
        switch handle {
        case .topLeft: return CGPoint(x: rect.minX, y: rect.minY)
        case .topRight: return CGPoint(x: rect.maxX, y: rect.minY)
        case .bottomLeft: return CGPoint(x: rect.minX, y: rect.maxY)
        case .bottomRight: return CGPoint(x: rect.maxX, y: rect.maxY)
        }
    }

    private func resized(_ rect: CGRect, handle: Handle, by delta: CGSize) -> CGRect {
        var minX = rect.minX, minY = rect.minY, maxX = rect.maxX, maxY = rect.maxY
        switch handle {
        case .topLeft: minX += delta.width; minY += delta.height
        case .topRight: maxX += delta.width; minY += delta.height
        case .bottomLeft: minX += delta.width; maxY += delta.height
        case .bottomRight: maxX += delta.width; maxY += delta.height
        }
        return CGRect(x: minX, y: minY, width: max(maxX - minX, 16), height: max(maxY - minY, 16))
    }

    private func clamp(_ rect: CGRect) -> CGRect {
        let bounds = CGRect(origin: .zero, size: draft.pixelSize)
        return rect.intersection(bounds).isNull ? rect : rect.intersection(bounds)
    }
}
