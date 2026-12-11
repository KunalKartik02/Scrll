import UIKit
import XCTest
@testable import Scrll

@MainActor
final class ProjectStoreTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    func testCreateSaveReload() {
        let store = ProjectStore(rootURL: root)
        let project = store.create(format: .square, slideCount: 4, layout: .fullBleed)
        XCTAssertEqual(project.title, "Carousel 1")
        XCTAssertEqual(project.elements.count, 4)

        let reloaded = ProjectStore(rootURL: root)
        XCTAssertEqual(reloaded.projects, [project])
    }

    func testRenameDuplicateDelete() {
        let store = ProjectStore(rootURL: root)
        let project = store.create(format: .portrait, slideCount: 2)
        store.rename(project.id, to: "  Summer  ")
        XCTAssertEqual(store.project(withID: project.id)?.title, "Summer")

        let copy = store.duplicate(project.id)
        XCTAssertEqual(copy?.title, "Summer Copy")
        XCTAssertEqual(store.projects.count, 2)

        store.delete(project.id)
        XCTAssertEqual(store.projects.map(\.id), [copy?.id].compactMap { $0 })
        XCTAssertEqual(ProjectStore(rootURL: root).projects.count, 1)
    }

    func testUnusedImagesAreRemoved() throws {
        let store = ProjectStore(rootURL: root)
        var project = store.create(format: .square, slideCount: 1, layout: nil)
        let folder = store.folder(for: project.id)
        try Data([1]).write(to: folder.appendingPathComponent("img-used.jpg"))
        try Data([1]).write(to: folder.appendingPathComponent("img-unused.jpg"))
        project.elements = [CanvasElement(content: .photo(PhotoContent(imageID: "img-used.jpg")),
                                          center: .zero, size: CGSize(width: 1, height: 1))]
        try store.save(project)
        store.removeUnusedImages(in: project)
        let files = try FileManager.default.contentsOfDirectory(atPath: folder.path)
        XCTAssertTrue(files.contains("img-used.jpg"))
        XCTAssertFalse(files.contains("img-unused.jpg"))
        XCTAssertTrue(files.contains("project.json"))
    }
}

final class ImageImportTests: XCTestCase {
    func testDownsampleKeepsAspectAndLimitsSize() throws {
        let original = UIGraphicsImageRenderer(size: CGSize(width: 4000, height: 3000), format: {
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            return format
        }()).image { context in
            UIColor.red.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 4000, height: 3000))
        }
        let data = try XCTUnwrap(original.jpegData(compressionQuality: 0.8))
        let image = try XCTUnwrap(ImageStore.downsample(data: data, maxSide: 2400))
        XCTAssertEqual(image.size.width * image.scale, 2400, accuracy: 1)
        XCTAssertEqual(image.size.height * image.scale, 1800, accuracy: 1)
    }

    func testImportWritesFile() throws {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: folder) }
        let png = UIGraphicsImageRenderer(size: CGSize(width: 300, height: 200)).pngData { context in
            UIColor.blue.setFill()
            context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        }
        let imported = try ImageStore().importImage(data: png, into: folder)
        XCTAssertTrue(FileManager.default.fileExists(atPath: folder.appendingPathComponent(imported.imageID).path))
        XCTAssertEqual(imported.pixelSize.width / imported.pixelSize.height, 1.5, accuracy: 0.01)
    }
}

@MainActor
final class RenderingTests: XCTestCase {
    private func project(slides: Int, format: CanvasFormat = .portrait) -> Project {
        var project = Project(title: "R", format: format, slideCount: slides)
        project.background = .solid(RGBAColor(red: 1, green: 0, blue: 0))
        // A blue square straddling the seam between slide 1 and 2.
        project.elements = [
            CanvasElement(content: .shape(ShapeContent(kind: .rectangle, color: RGBAColor(red: 0, green: 0, blue: 1))),
                          center: CGPoint(x: 1, y: project.heightRatio / 2), size: CGSize(width: 0.4, height: 0.4)),
        ]
        return project
    }

    func testRendersOneImagePerSlideAtInstagramSize() {
        let slides = SlideRenderer.renderSlides(project(slides: 3), imageProvider: { _ in nil })
        XCTAssertEqual(slides.count, 3)
        for slide in slides {
            XCTAssertEqual(slide.size.width * slide.scale, 1080, accuracy: 0.5)
            XCTAssertEqual(slide.size.height * slide.scale, 1350, accuracy: 0.5)
        }
    }

    func testHighResolutionDoublesSize() {
        let slides = SlideRenderer.renderSlides(project(slides: 1, format: .square), widthMultiplier: 2,
                                                imageProvider: { _ in nil })
        XCTAssertEqual(slides.first.map { $0.size.width * $0.scale }, 2160)
    }

    func testShapeAcrossSeamAppearsOnBothSlides() throws {
        let slides = SlideRenderer.renderSlides(project(slides: 2), imageProvider: { _ in nil })
        XCTAssertEqual(slides.count, 2)
        let first = try XCTUnwrap(slides.first)
        let second = try XCTUnwrap(slides.last)
        let midY = 675

        // Background is red away from the square.
        assertColor(first, x: 100, y: midY, isRed: true)
        // Right edge of slide 1 and left edge of slide 2 both show the blue square.
        assertColor(first, x: 1070, y: midY, isRed: false)
        assertColor(second, x: 10, y: midY, isRed: false)
        assertColor(second, x: 900, y: midY, isRed: true)
    }

    func testPlaceholdersAreNotExported() throws {
        var project = Project(title: "P", format: .square, slideCount: 1)
        project.background = .solid(RGBAColor(red: 1, green: 0, blue: 0))
        project.elements = LayoutTemplate.fullBleed.apply(to: project)
        let slide = try XCTUnwrap(SlideRenderer.renderSlides(project, imageProvider: { _ in nil }).first)
        assertColor(slide, x: 540, y: 540, isRed: true)
    }

    func testThumbnail() {
        XCTAssertNotNil(SlideRenderer.thumbnail(project(slides: 5), imageProvider: { _ in nil }))
    }

    private func assertColor(_ image: UIImage, x: Int, y: Int, isRed: Bool, file: StaticString = #filePath, line: UInt = #line) {
        guard case let (r, _, b)? = pixel(image, x: x, y: y) else {
            XCTFail("Could not read pixel", file: file, line: line)
            return
        }
        if isRed {
            XCTAssertGreaterThan(r, 200, "expected red at \(x),\(y)", file: file, line: line)
            XCTAssertLessThan(b, 60, "expected red at \(x),\(y)", file: file, line: line)
        } else {
            XCTAssertGreaterThan(b, 200, "expected blue at \(x),\(y)", file: file, line: line)
            XCTAssertLessThan(r, 60, "expected blue at \(x),\(y)", file: file, line: line)
        }
    }

    private func pixel(_ image: UIImage, x: Int, y: Int) -> (UInt8, UInt8, UInt8)? {
        guard let cgImage = image.cgImage else { return nil }
        var data = [UInt8](repeating: 0, count: 4)
        let drawn: Bool = data.withUnsafeMutableBytes { buffer in
            guard let context = CGContext(
                data: buffer.baseAddress, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            // Draw so that pixel (x, y) from the top-left lands on the single output pixel.
            context.draw(cgImage, in: CGRect(x: -x, y: -(cgImage.height - 1 - y),
                                             width: cgImage.width, height: cgImage.height))
            return true
        }
        return drawn ? (data[0], data[1], data[2]) : nil
    }
}
