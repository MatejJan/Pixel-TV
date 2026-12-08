import AppKit
import IOKit.pwr_mgt
import SwiftUI

/// Native macOS fullscreen for the viewer window, aimed at a chosen display.
///
/// While fullscreen it keeps the display awake (a Spectrum game left idle shouldn't
/// let the Apple Display sleep), hides the mouse pointer until it moves, and Esc exits.
@MainActor
public final class FullscreenController: ObservableObject {
    @Published public private(set) var isFullscreen = false
    public weak var window: NSWindow? {
        didSet { if window !== oldValue { observe(window) } }
    }

    private var observers: [NSObjectProtocol] = []
    private var sleepAssertion: IOPMAssertionID = 0
    private var cursorTimer: Timer?

    public init() {}

    /// Displays the user can choose from, by name.
    public static var displayNames: [String] { NSScreen.screens.map(\.localizedName) }

    /// Toggles fullscreen. When entering, first moves the window to the display named
    /// `displayName` (if connected), since macOS goes fullscreen on the window's display.
    public func toggle(on displayName: String? = nil) {
        guard let window else { return }
        if !isFullscreen, let displayName,
           let screen = NSScreen.screens.first(where: { $0.localizedName == displayName }),
           window.screen != screen {
            let size = window.frame.size
            let visible = screen.visibleFrame
            window.setFrameOrigin(NSPoint(x: visible.midX - size.width / 2, y: visible.midY - size.height / 2))
        }
        window.collectionBehavior.insert(.fullScreenPrimary)
        window.toggleFullScreen(nil)
    }

    public func exit() {
        if isFullscreen { window?.toggleFullScreen(nil) }
    }

    private func observe(_ window: NSWindow?) {
        observers.forEach(NotificationCenter.default.removeObserver)
        observers = []
        guard let window else { return }
        window.collectionBehavior.insert(.fullScreenPrimary)
        let center = NotificationCenter.default
        observers.append(center.addObserver(forName: NSWindow.didEnterFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.didChange(fullscreen: true) }
        })
        observers.append(center.addObserver(forName: NSWindow.didExitFullScreenNotification, object: window, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.didChange(fullscreen: false) }
        })
        didChange(fullscreen: window.styleMask.contains(.fullScreen))
    }

    private func didChange(fullscreen: Bool) {
        isFullscreen = fullscreen
        if fullscreen {
            if sleepAssertion == 0 {
                IOPMAssertionCreateWithName(
                    kIOPMAssertionTypePreventUserIdleDisplaySleep as CFString,
                    IOPMAssertionLevel(kIOPMAssertionLevelOn),
                    "Pixel TV is showing the capture picture fullscreen" as CFString,
                    &sleepAssertion
                )
            }
            // Re-hide the pointer every couple of seconds; it reappears when the mouse moves.
            cursorTimer?.invalidate()
            cursorTimer = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
                NSCursor.setHiddenUntilMouseMoves(true)
            }
            NSCursor.setHiddenUntilMouseMoves(true)
        } else {
            if sleepAssertion != 0 {
                IOPMAssertionRelease(sleepAssertion)
                sleepAssertion = 0
            }
            cursorTimer?.invalidate()
            cursorTimer = nil
        }
    }
}

/// Hands the hosting NSWindow of a SwiftUI view to a `FullscreenController`.
private struct WindowReader: NSViewRepresentable {
    let controller: FullscreenController

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async { controller.window = view.window }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            if controller.window !== view.window { controller.window = view.window }
        }
    }
}

extension View {
    /// Connects this view's window to `controller`, and makes Esc leave fullscreen.
    public func tvFullscreen(_ controller: FullscreenController) -> some View {
        background(WindowReader(controller: controller))
            .onExitCommand { controller.exit() }
    }
}

/// Menu items for the app's View menu. macOS already adds "Enter Full Screen" (⌃⌘F),
/// which uses the window's current display; this adds one that first moves the window
/// to the display chosen in settings (⇧⌘F), plus a toggle for the TV background.
/// Add with `.commands { TVFrameCommands(controller: …, settings: …) }`.
public struct TVFrameCommands: Commands {
    @ObservedObject var controller: FullscreenController
    @ObservedObject var settings: TVFrameSettings

    public init(controller: FullscreenController, settings: TVFrameSettings) {
        self.controller = controller
        self.settings = settings
    }

    public var body: some Commands {
        CommandGroup(replacing: .toolbar) {
            Button(controller.isFullscreen ? "Exit Full Screen" : "Full Screen on Chosen Display") {
                controller.toggle(on: settings.fullscreenDisplayName)
            }
            .keyboardShortcut("f", modifiers: [.shift, .command])

            Toggle("Show TV Background", isOn: $settings.showsBackground)
                .keyboardShortcut("b", modifiers: [.command, .shift])
        }
    }
}
