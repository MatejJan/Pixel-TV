import CoreGraphics

/// How the background image fills the window or display.
public enum TVBackgroundScaling: String, CaseIterable, Codable, Identifiable {
    /// Whole image visible; black bars where the window shape differs.
    case fit
    /// Image covers the whole window; edges of the image are cropped.
    case fill

    public var id: String { rawValue }
    public var label: String { self == .fit ? "Fit (show whole image)" : "Fill (crop edges)" }
}

/// How the picture sits inside the TV's screen area.
public enum TVPictureFit: String, CaseIterable, Codable, Identifiable {
    /// Keep the picture's aspect (4:3 for the Spectrum Next), centered in the screen area.
    case keepAspect
    /// Stretch the picture to cover the screen area exactly.
    case stretchToScreen

    public var id: String { rawValue }
    public var label: String { self == .keepAspect ? "Keep picture aspect" : "Stretch to screen" }
}

/// Pure geometry for placing the background image and the picture in a view.
/// All output rects are in view points, top-left origin (SwiftUI convention).
public struct TVFrameLayout: Equatable {
    public var imageFrame: CGRect
    public var screenFrame: CGRect
    public var pictureFrame: CGRect
    /// View points per image pixel.
    public var scale: CGFloat

    public init(
        container: CGSize,
        imagePixelSize: CGSize,
        screenRect: CGRect,
        pictureAspect: CGFloat,
        backgroundScaling: TVBackgroundScaling = .fit,
        pictureFit: TVPictureFit = .keepAspect
    ) {
        let bounds = CGRect(origin: .zero, size: container)
        let imageAspect = imagePixelSize.width / max(imagePixelSize.height, 1)
        imageFrame = backgroundScaling == .fit
            ? Self.aspectFit(imageAspect, in: bounds)
            : Self.aspectFill(imageAspect, in: bounds)
        scale = imageFrame.width / max(imagePixelSize.width, 1)
        screenFrame = CGRect(
            x: imageFrame.minX + screenRect.minX * scale,
            y: imageFrame.minY + screenRect.minY * scale,
            width: screenRect.width * scale,
            height: screenRect.height * scale
        )
        pictureFrame = pictureFit == .keepAspect
            ? Self.aspectFit(pictureAspect, in: screenFrame)
            : screenFrame
    }

    /// Largest rect of the given aspect (width / height) that fits inside `rect`, centered.
    public static func aspectFit(_ aspect: CGFloat, in rect: CGRect) -> CGRect {
        guard aspect > 0, rect.width > 0, rect.height > 0 else { return rect }
        var size = CGSize(width: rect.width, height: rect.width / aspect)
        if size.height > rect.height {
            size = CGSize(width: rect.height * aspect, height: rect.height)
        }
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }

    /// Smallest rect of the given aspect that covers `rect`, centered.
    public static func aspectFill(_ aspect: CGFloat, in rect: CGRect) -> CGRect {
        guard aspect > 0, rect.width > 0, rect.height > 0 else { return rect }
        var size = CGSize(width: rect.width, height: rect.width / aspect)
        if size.height < rect.height {
            size = CGSize(width: rect.height * aspect, height: rect.height)
        }
        return CGRect(x: rect.midX - size.width / 2, y: rect.midY - size.height / 2, width: size.width, height: size.height)
    }
}
