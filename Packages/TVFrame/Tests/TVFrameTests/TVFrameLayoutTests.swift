import XCTest
@testable import TVFrame

final class TVFrameLayoutTests: XCTestCase {
    func testAspectFitLetterboxesAndPillarboxes() {
        let wide = TVFrameLayout.aspectFit(4.0 / 3.0, in: CGRect(x: 0, y: 0, width: 1600, height: 900))
        XCTAssertEqual(wide, CGRect(x: 200, y: 0, width: 1200, height: 900))
        let tall = TVFrameLayout.aspectFit(4.0 / 3.0, in: CGRect(x: 0, y: 0, width: 800, height: 900))
        XCTAssertEqual(tall, CGRect(x: 0, y: 150, width: 800, height: 600))
    }

    func testAspectFillCovers() {
        let fill = TVFrameLayout.aspectFill(16.0 / 9.0, in: CGRect(x: 0, y: 0, width: 1600, height: 1000))
        XCTAssertEqual(fill.height, 1000)
        XCTAssertEqual(fill.width, 1000 * 16 / 9, accuracy: 0.001)
        XCTAssertEqual(fill.midX, 800, accuracy: 0.001)
    }

    func testScreenRectScalesWithImage() {
        // 2560×1440 image shown at half size in a 1280×720 window.
        let layout = TVFrameLayout(
            container: CGSize(width: 1280, height: 720),
            imagePixelSize: CGSize(width: 2560, height: 1440),
            screenRect: CGRect(x: 600, y: 250, width: 1040, height: 780),
            pictureAspect: 4.0 / 3.0
        )
        XCTAssertEqual(layout.scale, 0.5)
        XCTAssertEqual(layout.imageFrame, CGRect(x: 0, y: 0, width: 1280, height: 720))
        XCTAssertEqual(layout.screenFrame, CGRect(x: 300, y: 125, width: 520, height: 390))
        XCTAssertEqual(layout.pictureFrame, layout.screenFrame) // screen is already 4:3
    }

    func testScreenRectOffsetByLetterbox() {
        // 16:9 image in a 16:10 display (e.g. a MacBook): black bars top and bottom.
        let layout = TVFrameLayout(
            container: CGSize(width: 1600, height: 1000),
            imagePixelSize: CGSize(width: 1600, height: 900),
            screenRect: CGRect(x: 100, y: 100, width: 400, height: 300),
            pictureAspect: 4.0 / 3.0
        )
        XCTAssertEqual(layout.imageFrame.minY, 50)
        XCTAssertEqual(layout.screenFrame, CGRect(x: 100, y: 150, width: 400, height: 300))
    }

    func testPictureKeepsAspectOrStretches() {
        let args = (container: CGSize(width: 1000, height: 1000), image: CGSize(width: 1000, height: 1000),
                    screen: CGRect(x: 0, y: 0, width: 1000, height: 500))
        let keep = TVFrameLayout(container: args.container, imagePixelSize: args.image, screenRect: args.screen,
                                 pictureAspect: 4.0 / 3.0, pictureFit: .keepAspect)
        XCTAssertEqual(keep.pictureFrame.height, 500)
        XCTAssertEqual(keep.pictureFrame.width, 500 * 4 / 3, accuracy: 0.001)
        let stretch = TVFrameLayout(container: args.container, imagePixelSize: args.image, screenRect: args.screen,
                                    pictureAspect: 4.0 / 3.0, pictureFit: .stretchToScreen)
        XCTAssertEqual(stretch.pictureFrame, stretch.screenFrame)
    }
}

final class TVBackgroundTests: XCTestCase {
    func testDescriptorRoundTripAndLoading() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }

        // Write a tiny 40×30 PNG.
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 40, pixelsHigh: 30, bitsPerSample: 8,
                                   samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                   colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let imageURL = folder.appendingPathComponent("Tiny.png")
        try rep.representation(using: .png, properties: [:])!.write(to: imageURL)

        var background = try XCTUnwrap(TVBackground(imageURL: imageURL))
        XCTAssertEqual(background.pixelSize, CGSize(width: 40, height: 30))
        XCTAssertFalse(background.hasStoredScreenRect)

        background.screenRect = CGRect(x: 5, y: 6, width: 20, height: 15)
        background.screenCornerRadius = 3
        background.pictureLayer = .behindImage
        try background.saveDescriptor()

        let reloaded = try XCTUnwrap(TVBackground(imageURL: imageURL))
        XCTAssertTrue(reloaded.hasStoredScreenRect)
        XCTAssertEqual(reloaded.screenRect, CGRect(x: 5, y: 6, width: 20, height: 15))
        XCTAssertEqual(reloaded.screenCornerRadius, 3)
        XCTAssertEqual(reloaded.pictureLayer, .behindImage)
    }

    @MainActor
    func testStoreInstallsPlaceholder() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = TVBackgroundStore(folderURL: folder)
        let placeholder = try XCTUnwrap(store.backgrounds.first { $0.id == "Placeholder80sTV.png" })
        XCTAssertTrue(placeholder.hasStoredScreenRect)
        XCTAssertEqual(placeholder.screenRect, CGRect(x: 600, y: 250, width: 1040, height: 780))
        XCTAssertEqual(placeholder.pictureLayer, .behindImage)
    }
}
