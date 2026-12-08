import AppKit
import Foundation

/// Finds background images in `~/Library/Application Support/Pixel TV/Backgrounds`.
///
/// Each image (`.png`, `.jpg`, `.heic`, `.tiff`) may have a sidecar `.json` with the same
/// name that stores its screen rectangle. The built-in placeholder is copied into that
/// folder on first run so it can be edited like any other background.
@MainActor
public final class TVBackgroundStore: ObservableObject {
    @Published public private(set) var backgrounds: [TVBackground] = []
    public let folderURL: URL

    static let imageExtensions: Set<String> = ["png", "jpg", "jpeg", "heic", "tif", "tiff"]

    public init(folderURL: URL = TVBackgroundStore.defaultFolderURL) {
        self.folderURL = folderURL
        reload()
    }

    nonisolated public static var defaultFolderURL: URL {
        let support = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        return support.appendingPathComponent("Pixel TV/Backgrounds", isDirectory: true)
    }

    public func background(withID id: String?) -> TVBackground? {
        guard let id else { return backgrounds.first }
        return backgrounds.first { $0.id == id } ?? backgrounds.first
    }

    public func reload() {
        installBuiltIns()
        let files = (try? FileManager.default.contentsOfDirectory(at: folderURL, includingPropertiesForKeys: nil)) ?? []
        backgrounds = files
            .filter { Self.imageExtensions.contains($0.pathExtension.lowercased()) }
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .compactMap(TVBackground.init(imageURL:))
    }

    /// Saves the screen rectangle (and other settings) of `background` to its sidecar JSON.
    public func save(_ background: TVBackground) throws {
        var saved = background
        saved.hasStoredScreenRect = true
        try saved.saveDescriptor()
        if let index = backgrounds.firstIndex(where: { $0.id == saved.id }) {
            backgrounds[index] = saved
        }
    }

    /// Copies an image picked by the user into the backgrounds folder and returns its id.
    @discardableResult
    public func importImage(from url: URL) throws -> String {
        try FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        let destination = folderURL.appendingPathComponent(url.lastPathComponent)
        if FileManager.default.fileExists(atPath: destination.path) {
            try FileManager.default.removeItem(at: destination)
        }
        try FileManager.default.copyItem(at: url, to: destination)
        let sidecar = TVBackground.descriptorURL(for: url)
        let sidecarDestination = TVBackground.descriptorURL(for: destination)
        if FileManager.default.fileExists(atPath: sidecar.path), !FileManager.default.fileExists(atPath: sidecarDestination.path) {
            try? FileManager.default.copyItem(at: sidecar, to: sidecarDestination)
        }
        reload()
        return destination.lastPathComponent
    }

    public func revealInFinder() {
        try? FileManager.default.createDirectory(at: folderURL, withIntermediateDirectories: true)
        NSWorkspace.shared.activateFileViewerSelecting([folderURL])
    }

    private func installBuiltIns() {
        let fm = FileManager.default
        guard let builtIns = Bundle.module.url(forResource: "Backgrounds", withExtension: nil),
              let files = try? fm.contentsOfDirectory(at: builtIns, includingPropertiesForKeys: nil)
        else { return }
        try? fm.createDirectory(at: folderURL, withIntermediateDirectories: true)
        for file in files {
            let destination = folderURL.appendingPathComponent(file.lastPathComponent)
            if !fm.fileExists(atPath: destination.path) {
                try? fm.copyItem(at: file, to: destination)
            }
        }
    }
}
