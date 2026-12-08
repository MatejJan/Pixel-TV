import SwiftUI

/// Draws `picture` inside the screen of a TV background image.
///
/// With `background == nil` the picture is just centred on black at `pictureAspect`,
/// so the same view can be used whether the TV frame is on or off.
public struct TVFrameView<Picture: View>: View {
    private let background: TVBackground?
    private let pictureAspect: CGFloat
    private let backgroundScaling: TVBackgroundScaling
    private let pictureFit: TVPictureFit
    private let picture: Picture

    public init(
        background: TVBackground?,
        pictureAspect: CGFloat = 4.0 / 3.0,
        backgroundScaling: TVBackgroundScaling = .fit,
        pictureFit: TVPictureFit = .keepAspect,
        @ViewBuilder picture: () -> Picture
    ) {
        self.background = background
        self.pictureAspect = pictureAspect
        self.backgroundScaling = backgroundScaling
        self.pictureFit = pictureFit
        self.picture = picture()
    }

    public var body: some View {
        GeometryReader { geometry in
            ZStack(alignment: .topLeading) {
                Color.black
                if let background {
                    framed(background, in: geometry.size)
                } else {
                    let frame = TVFrameLayout.aspectFit(pictureAspect, in: CGRect(origin: .zero, size: geometry.size))
                    picture.place(in: frame)
                }
            }
        }
        .clipped()
        .ignoresSafeArea()
    }

    @ViewBuilder
    private func framed(_ background: TVBackground, in size: CGSize) -> some View {
        let layout = TVFrameLayout(
            container: size,
            imagePixelSize: background.pixelSize,
            screenRect: background.screenRect,
            pictureAspect: pictureAspect,
            backgroundScaling: backgroundScaling,
            pictureFit: pictureFit
        )
        let screenShape = RoundedRectangle(cornerRadius: background.screenCornerRadius * layout.scale, style: .continuous)

        let image = Image(nsImage: background.image)
            .resizable()
            .interpolation(.high)
            .place(in: layout.imageFrame)

        let screen = ZStack(alignment: .topLeading) {
            Color.black
            picture.place(in: layout.pictureFrame.offsetBy(dx: -layout.screenFrame.minX, dy: -layout.screenFrame.minY))
        }
        .frame(width: layout.screenFrame.width, height: layout.screenFrame.height)
        .clipShape(screenShape)
        .place(in: layout.screenFrame)

        switch background.pictureLayer {
        case .behindImage:
            screen
            image
        case .aboveImage:
            image
            screen
        }
    }
}

extension View {
    /// Sizes the view to `rect` and positions it there inside a top-leading ZStack.
    func place(in rect: CGRect) -> some View {
        frame(width: max(rect.width, 0), height: max(rect.height, 0))
            .position(x: rect.midX, y: rect.midY)
    }
}

/// `TVFrameView` wired to the user's settings and background folder. This is what the
/// app's main window should show, with the capture picture as `picture`.
public struct TVFramedPicture<Picture: View>: View {
    @ObservedObject var settings: TVFrameSettings
    @ObservedObject var store: TVBackgroundStore
    private let pictureAspect: CGFloat
    private let picture: Picture

    public init(
        settings: TVFrameSettings,
        store: TVBackgroundStore,
        pictureAspect: CGFloat = 4.0 / 3.0,
        @ViewBuilder picture: () -> Picture
    ) {
        self.settings = settings
        self.store = store
        self.pictureAspect = pictureAspect
        self.picture = picture()
    }

    public var body: some View {
        TVFrameView(
            background: settings.showsBackground ? store.background(withID: settings.backgroundID) : nil,
            pictureAspect: pictureAspect,
            backgroundScaling: settings.backgroundScaling,
            pictureFit: settings.pictureFit
        ) {
            picture
        }
    }
}
