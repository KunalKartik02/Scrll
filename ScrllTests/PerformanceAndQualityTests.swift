import ImageIO
import UIKit
import XCTest
@testable import Scrll

/// Tests for the performance and image-quality pass: import size limits, transparency,
/// the image cache, background import, one-slide-at-a-time export and visible storage errors.
final class ImportSizeTests: XCTestCase {
    func testOrdinaryPhotosAreNotUpscaled() {
        XCTAssertEqual(ImageStore.importLongSide(for: CGSize(width: 4000, height: 3000)), 4000)
        XCTAssertEqual(ImageStore.importLongSide(for: CGSize(width: 300, height: 200)), 300)
    }

    func testShortSideIsCappedAtTheTallestSlide() {
        // 48 MP camera photo: the short side never needs more than a 2x story slide (3840 px).
        let side = ImageStore.importLongSide(for: CGSize(width: 8064, height: 6048))
        XCTAssertEqual(side, 5120, accuracy: 1)
    }

    func testPanoramasKeepFarMoreThanTheOldCap() {
        // A 20-slide panorama at 2x is 43,200 px wide; keep as much as the pixel budget allows.
        let size = CGSize(width: 43_200, height: 2700)
        let side = ImageStore.importLongSide(for: size)
        XCTAssertGreaterThan(side, 2400 * 10)
        XCTAssertLessThanOrEqual(side, ImageStore.maxImportSide)
        let short = side * size.height / size.width
        XCTAssertLessThanOrEqual(side * short, ImageStore.maxImportPixels + side)
    }

    func testLongSideNeverExceedsTheWidestCanvas() {
        XCTAssertEqual(ImageStore.maxImportSide, 43_200)
        XCTAssertLessThanOrEqual(ImageStore.importLongSide(for: CGSize(width: 200_000, height: 500)), 43_200)
    }

    func testImportKeepsAWidePanoramaSharp() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try XCTUnwrap(TestImages.solid(CGSize(width: 12_000, height: 1000), opaque: true)
            .jpegData(compressionQuality: 0.7))
        let imported = try ImageStore().importImage(data: data, into: folder)
        XCTAssertEqual(imported.pixelSize.width, 12_000, accuracy: 1, "was capped at 2400 before")

        // The editor gets a display copy within the display limits; export gets every pixel.
        let store = ImageStore()
        let display = try XCTUnwrap(store.image(at: folder.appendingPathComponent(imported.imageID)))
        XCTAssertLessThanOrEqual(display.size.width * display.scale, ImageStore.displayMaxSide)
        let full = try XCTUnwrap(ExportImageLoader(folder: folder).image(imported.imageID))
        XCTAssertEqual(full.size.width * full.scale, 12_000, accuracy: 1)
    }
}

final class TransparencyTests: XCTestCase {
    private var folder: URL!

    override func setUp() {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: folder)
    }

    func testTransparentPNGStaysTransparentAfterRelaunch() throws {
        // Left half clear, right half opaque blue.
        let image = UIGraphicsImageRenderer(size: CGSize(width: 200, height: 100), format: TestImages.format(opaque: false))
            .image { context in
                UIColor.blue.setFill()
                context.fill(CGRect(x: 100, y: 0, width: 100, height: 100))
            }
        let imported = try ImageStore().importImage(data: try XCTUnwrap(image.pngData()), into: folder)
        XCTAssertTrue(imported.imageID.hasSuffix(".png"))

        // A fresh store reads the file from disk, as after a relaunch.
        let url = folder.appendingPathComponent(imported.imageID)
        let reloaded = try XCTUnwrap(ImageStore().image(at: url)?.cgImage)
        XCTAssertTrue(ImageStore.hasAlpha(reloaded))
        XCTAssertEqual(TestImages.alpha(of: reloaded, x: 20, y: 50), 0, "transparent area must not turn black")
        XCTAssertEqual(TestImages.alpha(of: reloaded, x: 180, y: 50), 255)
    }

    func testOpaquePhotosAreStoredAsJPEG() throws {
        let data = try XCTUnwrap(TestImages.solid(CGSize(width: 300, height: 200), opaque: true)
            .jpegData(compressionQuality: 0.8))
        let imported = try ImageStore().importImage(data: data, into: folder)
        XCTAssertTrue(imported.imageID.hasSuffix(".jpg"))
    }
}

final class ImageCacheTests: XCTestCase {
    func testCacheHasAPixelByteCostLimit() {
        XCTAssertEqual(ImageStore(cacheCostLimit: 10 << 20).cacheCostLimit, 10 << 20)
        let defaultLimit = ImageStore().cacheCostLimit
        XCTAssertGreaterThanOrEqual(defaultLimit, 64 << 20)
        XCTAssertLessThanOrEqual(defaultLimit, 384 << 20)
    }

    func testCostIsDecodedPixelBytes() throws {
        let image = TestImages.solid(CGSize(width: 100, height: 50), opaque: true)
        let cgImage = try XCTUnwrap(image.cgImage)
        XCTAssertEqual(ImageStore.cost(of: image), cgImage.bytesPerRow * 50)
        XCTAssertGreaterThanOrEqual(ImageStore.cost(of: image), 100 * 50 * 4)
    }

    func testMemoryWarningClearsTheCache() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let store = ImageStore()
        let data = try XCTUnwrap(TestImages.solid(CGSize(width: 300, height: 200), opaque: true).pngData())
        let imported = try store.importImage(data: data, into: folder)
        let url = folder.appendingPathComponent(imported.imageID)
        XCTAssertNotNil(store.image(at: url))
        XCTAssertTrue(store.isCached(url))

        NotificationCenter.default.post(name: UIApplication.didReceiveMemoryWarningNotification, object: nil)
        XCTAssertFalse(store.isCached(url))
        XCTAssertNotNil(store.image(at: url), "images reload from disk after a warning")
    }
}

@MainActor
final class BackgroundImportTests: XCTestCase {
    func testImportWorkRunsOffTheMainThread() async throws {
        XCTAssertTrue(Thread.isMainThread)
        let ranOnMain = try await EditorModel.runOffMain { Thread.isMainThread }
        XCTAssertFalse(ranOnMain)
    }

    func testBackgroundImportWritesTheFile() async throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let data = try XCTUnwrap(TestImages.solid(CGSize(width: 400, height: 300), opaque: true)
            .jpegData(compressionQuality: 0.8))
        let imported = try await EditorModel.importInBackground(data, store: ImageStore(), folder: folder)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(imported.imageID).path))
    }

    func testUnreadableDataThrows() async {
        do {
            _ = try await EditorModel.importInBackground(Data([1, 2, 3]), store: ImageStore(),
                                                         folder: FileManager.default.temporaryDirectory)
            XCTFail("expected an error")
        } catch {
            XCTAssertTrue(error is ImageStore.ImportError)
        }
    }
}

@MainActor
final class SlideExporterTests: XCTestCase {
    private var folder: URL!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: folder)
    }

    func testExportsOneFilePerSlideInOrderOneAtATime() async throws {
        let project = Project(title: "E", format: .square, slideCount: 3)
        var events: [String] = []
        let exporter = SlideExporter(project: project, loader: ExportImageLoader(folder: folder),
                                     folder: folder.appendingPathComponent("out"))
        let urls = try await exporter.export(
            progress: { events.append("progress \($0)") },
            handle: { index, url in
                // Each slide is handed on as a finished file before the next one is rendered.
                XCTAssertTrue(FileManager.default.fileExists(atPath: url.path))
                XCTAssertFalse(FileManager.default.fileExists(
                    atPath: url.deletingLastPathComponent().appendingPathComponent(SlideExporter.fileName(for: index + 1)).path))
                events.append("slide \(index)")
            }
        )
        XCTAssertEqual(events, ["slide 0", "progress 1", "slide 1", "progress 2", "slide 2", "progress 3"])
        XCTAssertEqual(urls.map(\.lastPathComponent), ["Slide-01.jpg", "Slide-02.jpg", "Slide-03.jpg"])
        let size = try XCTUnwrap(TestImages.pixelSize(of: urls[0]))
        XCTAssertEqual(size, CGSize(width: 1080, height: 1080))
    }

    func testHighResolutionExport() async throws {
        let project = Project(title: "E", format: .portrait, slideCount: 1)
        let exporter = SlideExporter(project: project, widthMultiplier: 2, loader: ExportImageLoader(folder: folder),
                                     folder: folder)
        let url = try await exporter.exportSlide(0)
        XCTAssertEqual(TestImages.pixelSize(of: url), CGSize(width: 2160, height: 2700))
    }

    func testCancellingStopsTheExport() async throws {
        let project = Project(title: "E", format: .square, slideCount: 5)
        let exporter = SlideExporter(project: project, loader: ExportImageLoader(folder: folder), folder: folder)
        final class Counter { var value = 0 }
        let handled = Counter()
        let task = Task { @MainActor in
            try await exporter.export(handle: { _, _ in
                handled.value += 1
                if handled.value == 2 { withUnsafeCurrentTask { $0?.cancel() } }
            })
        }
        do {
            _ = try await task.value
            XCTFail("expected cancellation")
        } catch {
            XCTAssertTrue(error is CancellationError)
        }
        XCTAssertEqual(handled.value, 2)
    }

    func testOnlyPhotosOnASlideArePreloaded() {
        var project = Project(title: "P", format: .square, slideCount: 4)
        project.elements = [
            // A panorama across slides 1–3.
            CanvasElement(content: .photo(PhotoContent(imageID: "pano")), center: CGPoint(x: 1.5, y: 0.5),
                          size: CGSize(width: 2.6, height: 1)),
            CanvasElement(content: .photo(PhotoContent(imageID: "last")), center: CGPoint(x: 3.5, y: 0.5),
                          size: CGSize(width: 0.5, height: 0.5)),
            CanvasElement(content: .photo(PhotoContent()), center: CGPoint(x: 0.5, y: 0.5),
                          size: CGSize(width: 0.5, height: 0.5)),
        ]
        XCTAssertEqual(SlideExporter.imageIDs(onSlide: 0, of: project), ["pano"])
        XCTAssertEqual(SlideExporter.imageIDs(onSlide: 2, of: project), ["pano"])
        XCTAssertEqual(SlideExporter.imageIDs(onSlide: 3, of: project), ["last"])
    }

    func testExportUsesFullResolutionPhotos() async throws {
        let imported = try ImageStore().importImage(
            data: try XCTUnwrap(TestImages.solid(CGSize(width: 9000, height: 1500), opaque: true).jpegData(compressionQuality: 0.5)),
            into: folder
        )
        let loader = ExportImageLoader(folder: folder)
        await loader.preload([imported.imageID])
        let image = try XCTUnwrap(loader.image(imported.imageID))
        XCTAssertEqual(image.size.width * image.scale, 9000, accuracy: 1)
    }
}

@MainActor
final class StorageErrorTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testUnreadableProjectStaysVisibleWithAMessage() throws {
        let store = ProjectStore(rootURL: root)
        let good = store.create(format: .square, slideCount: 2)
        let broken = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: broken, withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: broken.appendingPathComponent("project.json"))

        let reloaded = ProjectStore(rootURL: root)
        XCTAssertEqual(reloaded.projects.map(\.id), [good.id])
        XCTAssertEqual(reloaded.unreadable.count, 1)
        XCTAssertEqual(reloaded.unreadable.first?.folder.lastPathComponent, broken.lastPathComponent)
        XCTAssertEqual(reloaded.unreadable.first?.reason, "The project file is damaged.")

        reloaded.deleteFolder(broken)
        XCTAssertTrue(reloaded.unreadable.isEmpty)
        XCTAssertFalse(FileManager.default.fileExists(atPath: broken.path))
        XCTAssertEqual(reloaded.projects.map(\.id), [good.id])
    }

    func testProjectFromANewerVersionExplainsWhatIsMissing() throws {
        let folder = root.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try Data(#"{"title": "Old"}"#.utf8).write(to: folder.appendingPathComponent("project.json"))
        let store = ProjectStore(rootURL: root)
        XCTAssertEqual(store.unreadable.count, 1)
        XCTAssertTrue(store.unreadable[0].reason.contains("missing"), store.unreadable[0].reason)
    }

    func testFoldersWithoutADocumentAreIgnored() throws {
        try FileManager.default.createDirectory(at: root.appendingPathComponent("empty"), withIntermediateDirectories: true)
        let store = ProjectStore(rootURL: root)
        XCTAssertTrue(store.projects.isEmpty)
        XCTAssertTrue(store.unreadable.isEmpty)
    }

    func testSaveFailureIsReported() throws {
        // A file where the projects folder should be makes every save fail.
        try FileManager.default.createDirectory(at: root.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data([1]).write(to: root)
        let store = ProjectStore(rootURL: root)
        let project = store.create(format: .square, slideCount: 1)
        XCTAssertNotNil(store.errorMessage)
        XCTAssertTrue(store.errorMessage?.contains(project.title) == true)
        XCTAssertThrowsError(try store.save(project))
    }

    func testEditorShowsSaveFailureOnce() throws {
        try Data([1]).write(to: root)
        let store = ProjectStore(rootURL: root)
        let project = Project(title: "T", format: .square, slideCount: 1)
        let model = EditorModel(project: project, store: store, images: ImageStore())
        model.saveNow()
        XCTAssertNotNil(model.errorMessage)
        model.errorMessage = nil
        model.saveNow()
        XCTAssertNil(model.errorMessage, "a failing autosave shouldn't alert on every attempt")
    }
}

enum TestImages {
    static func format(opaque: Bool) -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = opaque
        return format
    }

    static func solid(_ size: CGSize, opaque: Bool) -> UIImage {
        UIGraphicsImageRenderer(size: size, format: format(opaque: opaque)).image { context in
            UIColor.systemTeal.setFill()
            context.fill(CGRect(origin: .zero, size: size))
        }
    }

    static func pixelSize(of url: URL) -> CGSize? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { return nil }
        return ImageStore.pixelSize(of: source)
    }

    /// Alpha (0–255) of pixel (x, y) from the top-left.
    static func alpha(of image: CGImage, x: Int, y: Int) -> UInt8? {
        var data = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: -x, y: -(image.height - 1 - y), width: image.width, height: image.height))
            return true
        }
        return drawn ? data[3] : nil
    }
}
