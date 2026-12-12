import AppKit
import Foundation
import ImageIO

/// The sidecar file stored next to each background image (`MyTV.png` + `MyTV.json`).
///
/// The screen rectangle is in the image's own pixels with a top-left origin, so it can be
/// read straight off an image editor's ruler.
public struct TVBackgroundDescriptor: Codable, Equatable {
    public struct PixelRect: Codable, Equatable {
        public var x: Double
        public var y: Double
        public var width: Double
        public var height: Double

        public init(x: Double, y: Double, width: Double, height: Double) {
            self.x = x
            self.y = y
            self.width = width
            self.height = height
        }

        public init(_ rect: CGRect) {
            self.init(x: rect.minX, y: rect.minY, width: rect.width, height: rect.height)
        }

        public var cgRect: CGRect { CGRect(x: x, y: y, width: width, height: height) }
    }

    /// Where the picture goes relative to the background image.
    public enum PictureLayer: String, Codable, CaseIterable {
        /// Picture is drawn under the image. Use for PNGs with a transparent screen hole,
        /// so the bezel overlaps the picture's edges like real glass in a cabinet.
        case behindImage
        /// Picture is drawn on top of the image. Works with any image, including JPEGs.
        case aboveImage
    }

    public var name: String?
    public var screen: PixelRect
    /// Corner rounding of the screen, in image pixels.
    public var screenCornerRadius: Double?
    public var pictureLayer: PictureLayer?

    public init(name: String? = nil, screen: PixelRect, screenCornerRadius: Double? = nil, pictureLayer: PictureLayer? = nil) {
        self.name = name
        self.screen = screen
        self.screenCornerRadius = screenCornerRadius
        self.pictureLayer = pictureLayer
    }
}

/// A loaded background image and where its screen is.
public struct TVBackground: Identifiable {
    public typealias PictureLayer = TVBackgroundDescriptor.PictureLayer

    /// The image's file name, unique inside the backgrounds folder.
    public let id: String
    public var name: String
    public let imageURL: URL
    public let image: NSImage
    /// Size of the image in pixels (not points).
    public let pixelSize: CGSize
    /// Screen area in image pixels, top-left origin.
    public var screenRect: CGRect
    public var screenCornerRadius: CGFloat
    public var pictureLayer: PictureLayer
    /// False when the image had no sidecar JSON and `screenRect` is only a guess.
    public var hasStoredScreenRect: Bool

    public var descriptorURL: URL { Self.descriptorURL(for: imageURL) }

    public static func descriptorURL(for imageURL: URL) -> URL {
        imageURL.deletingPathExtension().appendingPathExtension("json")
    }

    public init?(imageURL: URL) {
        guard let source = CGImageSourceCreateWithURL(imageURL as CFURL, nil),
              let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = props[kCGImagePropertyPixelWidth] as? Int,
              let height = props[kCGImagePropertyPixelHeight] as? Int,
              width > 0, height > 0,
              let image = NSImage(contentsOf: imageURL)
        else { return nil }

        self.id = imageURL.lastPathComponent
        self.imageURL = imageURL
        self.image = image
        self.pixelSize = CGSize(width: width, height: height)

        let descriptor = (try? Data(contentsOf: Self.descriptorURL(for: imageURL)))
            .flatMap { try? JSONDecoder().decode(TVBackgroundDescriptor.self, from: $0) }

        self.name = descriptor?.name ?? imageURL.deletingPathExtension().lastPathComponent
        if let descriptor {
            self.screenRect = descriptor.screen.cgRect
            self.hasStoredScreenRect = true
        } else {
            self.screenRect = Self.defaultScreenRect(for: pixelSize)
            self.hasStoredScreenRect = false
        }
        self.screenCornerRadius = CGFloat(descriptor?.screenCornerRadius ?? 0)
        // Guess: images without a sidecar are most likely opaque photos/renders, so the
        // picture goes on top where it is always visible.
        self.pictureLayer = descriptor?.pictureLayer ?? .aboveImage
    }

    /// A starting guess for an image with no stored screen: a centered 4:3 area covering
    /// half the image height. Meant to be adjusted in the screen area editor.
    public static func defaultScreenRect(for pixelSize: CGSize) -> CGRect {
        let height = pixelSize.height * 0.5
        let width = min(pixelSize.width * 0.8, height * 4 / 3)
        return CGRect(x: (pixelSize.width - width) / 2, y: (pixelSize.height - height) / 2, width: width, height: height)
    }

    public var descriptor: TVBackgroundDescriptor {
        TVBackgroundDescriptor(
            name: name,
            screen: .init(screenRect.integral),
            screenCornerRadius: Double(screenCornerRadius),
            pictureLayer: pictureLayer
        )
    }

    /// Writes the sidecar JSON next to the image.
    public func saveDescriptor() throws {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(descriptor).write(to: descriptorURL, options: .atomic)
    }
}
