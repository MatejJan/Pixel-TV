import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// Settings section for the TV background and fullscreen. Drop into the app's Settings scene.
public struct TVFrameSettingsView: View {
    @ObservedObject var settings: TVFrameSettings
    @ObservedObject var store: TVBackgroundStore
    @State private var editing: TVBackground?
    @State private var importError: String?

    public init(settings: TVFrameSettings, store: TVBackgroundStore) {
        self.settings = settings
        self.store = store
    }

    public var body: some View {
        Form {
            Section("TV background") {
                Toggle("Show TV background", isOn: $settings.showsBackground)

                Picker("Background", selection: Binding(
                    get: { store.background(withID: settings.backgroundID)?.id ?? "" },
                    set: { settings.backgroundID = $0 }
                )) {
                    ForEach(store.backgrounds) { background in
                        Text(background.hasStoredScreenRect ? background.name : "\(background.name) (screen not set)")
                            .tag(background.id)
                    }
                }
                .disabled(!settings.showsBackground)

                Picker("Background scaling", selection: $settings.backgroundScaling) {
                    ForEach(TVBackgroundScaling.allCases) { Text($0.label).tag($0) }
                }
                Picker("Picture in screen", selection: $settings.pictureFit) {
                    ForEach(TVPictureFit.allCases) { Text($0.label).tag($0) }
                }

                HStack {
                    Button("Edit Screen Area…") {
                        editing = store.background(withID: settings.backgroundID)
                    }
                    .disabled(store.backgrounds.isEmpty)
                    Button("Add Image…", action: importImage)
                    Button("Show Folder") { store.revealInFinder() }
                    Button("Reload") { store.reload() }
                }
                if let importError {
                    Text(importError).foregroundStyle(.red)
                }
            }

            Section("Full screen") {
                Picker("Display", selection: $settings.fullscreenDisplayName) {
                    Text("Window's current display").tag(String?.none)
                    ForEach(FullscreenController.displayNames, id: \.self) { name in
                        Text(name).tag(String?.some(name))
                    }
                }
                Text("⇧⌘F goes full screen on this display. Esc leaves full screen.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .sheet(item: $editing) { background in
            ScreenAreaEditor(store: store, background: background)
        }
    }

    private func importImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .heic, .tiff]
        panel.allowsMultipleSelection = false
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let id = try store.importImage(from: url)
            settings.backgroundID = id
            importError = nil
            if store.background(withID: id)?.hasStoredScreenRect == false {
                editing = store.background(withID: id)
            }
        } catch {
            importError = "Couldn't add the image: \(error.localizedDescription)"
        }
    }
}
