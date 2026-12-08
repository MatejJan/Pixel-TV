import AppKit
import SwiftUI
import TVFrame

/// Try the TV frame without a capture card: `swift run TVFrameDemo`.
/// Shows a 4:3 test pattern in the TV. ⇧⌘F for full screen, ⌘, for settings.
@main
struct TVFrameDemoApp: App {
    @StateObject private var settings = TVFrameSettings()
    @StateObject private var store = TVBackgroundStore()
    @StateObject private var fullscreen = FullscreenController()

    init() {
        // Needed for a SwiftUI app launched from `swift run` to get a Dock icon and menu bar.
        NSApplication.shared.setActivationPolicy(.regular)
        DispatchQueue.main.async { NSApplication.shared.activate(ignoringOtherApps: true) }
    }

    var body: some Scene {
        WindowGroup("Pixel TV – TV Frame Demo") {
            TVFramedPicture(settings: settings, store: store) {
                TVTestPattern()
            }
            .frame(minWidth: 480, minHeight: 270)
            .tvFullscreen(fullscreen)
        }
        .defaultSize(width: 1280, height: 720)
        .commands { TVFrameCommands(controller: fullscreen, settings: settings) }

        Settings {
            TVFrameSettingsView(settings: settings, store: store)
                .frame(width: 520)
        }
    }
}
