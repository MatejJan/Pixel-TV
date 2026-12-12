import Foundation

/// User choices for the TV frame and fullscreen, saved in UserDefaults.
@MainActor
public final class TVFrameSettings: ObservableObject {
    private let defaults: UserDefaults

    /// Show the picture inside the TV background. Off shows just the picture on black.
    @Published public var showsBackground: Bool { didSet { defaults.set(showsBackground, forKey: Keys.showsBackground) } }
    /// File name of the chosen background in the backgrounds folder.
    @Published public var backgroundID: String? { didSet { defaults.set(backgroundID, forKey: Keys.backgroundID) } }
    @Published public var backgroundScaling: TVBackgroundScaling { didSet { defaults.set(backgroundScaling.rawValue, forKey: Keys.backgroundScaling) } }
    @Published public var pictureFit: TVPictureFit { didSet { defaults.set(pictureFit.rawValue, forKey: Keys.pictureFit) } }
    /// `NSScreen.localizedName` of the display to go fullscreen on; nil uses the window's display.
    @Published public var fullscreenDisplayName: String? { didSet { defaults.set(fullscreenDisplayName, forKey: Keys.fullscreenDisplayName) } }

    private enum Keys {
        static let showsBackground = "tvFrame.showsBackground"
        static let backgroundID = "tvFrame.backgroundID"
        static let backgroundScaling = "tvFrame.backgroundScaling"
        static let pictureFit = "tvFrame.pictureFit"
        static let fullscreenDisplayName = "tvFrame.fullscreenDisplayName"
    }

    public init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        // Guess: the TV frame is on by default, since it's the look the app is for.
        showsBackground = defaults.object(forKey: Keys.showsBackground) as? Bool ?? true
        backgroundID = defaults.string(forKey: Keys.backgroundID)
        backgroundScaling = defaults.string(forKey: Keys.backgroundScaling).flatMap(TVBackgroundScaling.init(rawValue:)) ?? .fit
        pictureFit = defaults.string(forKey: Keys.pictureFit).flatMap(TVPictureFit.init(rawValue:)) ?? .keepAspect
        fullscreenDisplayName = defaults.string(forKey: Keys.fullscreenDisplayName)
    }
}
