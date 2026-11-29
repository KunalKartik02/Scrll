import XCTest
@testable import Scrll

final class ModelTests: XCTestCase {
    func testFormatsMatchInstagramSizes() {
        XCTAssertEqual(CanvasFormat.portrait.pixelSize, CGSize(width: 1080, height: 1350))
        XCTAssertEqual(CanvasFormat.square.pixelSize, CGSize(width: 1080, height: 1080))
        XCTAssertEqual(CanvasFormat.story.pixelSize, CGSize(width: 1080, height: 1920))
        XCTAssertEqual(CanvasFormat.portrait.heightRatio, 1.25, accuracy: 0.0001)
        XCTAssertEqual(CanvasFormat.square.heightRatio, 1, accuracy: 0.0001)
    }

    func testSlideGeometry() {
        let project = Project(title: "T", format: .portrait, slideCount: 3)
        XCTAssertEqual(project.canvasSize.width, 3)
        XCTAssertEqual(project.canvasSize.height, 1.25, accuracy: 0.0001)
        XCTAssertEqual(project.slideRect(1), CGRect(x: 1, y: 0, width: 1, height: 1.25))
        XCTAssertEqual(project.slideIndex(atX: -0.5), 0)
        XCTAssertEqual(project.slideIndex(atX: 1.5), 1)
        XCTAssertEqual(project.slideIndex(atX: 9), 2)
    }

    func testSlideCountIsClamped() {
        XCTAssertEqual(Project(title: "T", format: .square, slideCount: 0).slideCount, 1)
        XCTAssertEqual(Project(title: "T", format: .square, slideCount: 99).slideCount, Project.maxSlides)
    }

    func testCodableRoundTrip() throws {
        var project = Project(title: "Trip", format: .square, slideCount: 2)
        project.background = .linear(.white, .black, angle: 30)
        project.elements = [
            CanvasElement(content: .photo(PhotoContent(imageID: "img-1.jpg", cornerFraction: 0.2)),
                          center: CGPoint(x: 1, y: 0.5), size: CGSize(width: 0.8, height: 0.6), rotation: 0.3),
            CanvasElement(content: .text(TextContent(text: "Hello", font: .didot, background: .white)),
                          center: CGPoint(x: 0.5, y: 0.2), size: CGSize(width: 0.8, height: 0.2)),
            CanvasElement(content: .shape(ShapeContent(kind: .ellipse, color: .black)),
                          center: CGPoint(x: 1.5, y: 0.5), size: CGSize(width: 0.3, height: 0.3), opacity: 0.5),
        ]
        let data = try JSONEncoder().encode(project)
        let decoded = try JSONDecoder().decode(Project.self, from: data)
        XCTAssertEqual(decoded, project)
        XCTAssertEqual(decoded.referencedImageIDs, ["img-1.jpg"])
    }

    func testPlaceholderDetection() {
        let empty = CanvasElement(content: .photo(PhotoContent()), center: .zero, size: CGSize(width: 1, height: 1))
        let filled = CanvasElement(content: .photo(PhotoContent(imageID: "x")), center: .zero, size: CGSize(width: 1, height: 1))
        XCTAssertTrue(empty.isPhotoPlaceholder)
        XCTAssertFalse(filled.isPhotoPlaceholder)
    }
}

final class LayoutTests: XCTestCase {
    func testEveryLayoutStaysInsideTheCanvas() {
        for format in CanvasFormat.allCases {
            for slides in 1...6 {
                for layout in LayoutTemplate.allCases {
                    let frames = layout.frames(slideCount: slides, heightRatio: format.heightRatio)
                    XCTAssertFalse(frames.isEmpty, "\(layout) \(format) \(slides)")
                    let canvas = CGRect(x: 0, y: 0, width: Double(slides), height: format.heightRatio)
                        .insetBy(dx: -0.0001, dy: -0.0001)
                    for frame in frames {
                        XCTAssertTrue(canvas.contains(frame), "\(layout) \(format) \(slides): \(frame)")
                        XCTAssertGreaterThan(frame.width, 0)
                        XCTAssertGreaterThan(frame.height, 0)
                    }
                }
            }
        }
    }

    func testPerSlideLayoutCounts() {
        XCTAssertEqual(LayoutTemplate.fullBleed.frames(slideCount: 3, heightRatio: 1.25).count, 3)
        XCTAssertEqual(LayoutTemplate.sideBySide.frames(slideCount: 3, heightRatio: 1.25).count, 6)
        XCTAssertEqual(LayoutTemplate.grid.frames(slideCount: 2, heightRatio: 1).count, 8)
        XCTAssertEqual(LayoutTemplate.panorama.frames(slideCount: 4, heightRatio: 1),
                       [CGRect(x: 0, y: 0, width: 4, height: 1)])
    }

    func testSeamlessPhotosCrossEverySeam() {
        let frames = LayoutTemplate.seamless.frames(slideCount: 4, heightRatio: 1.25)
        XCTAssertEqual(frames.count, 3)
        for (offset, frame) in frames.enumerated() {
            let seam = Double(offset + 1)
            XCTAssertLessThan(frame.minX, seam)
            XCTAssertGreaterThan(frame.maxX, seam)
        }
    }

    func testApplyKeepsTextAndRefillsPhotosInOrder() {
        var project = Project(title: "T", format: .portrait, slideCount: 2)
        let text = CanvasElement(content: .text(TextContent(text: "Hi")), center: CGPoint(x: 0.5, y: 0.5),
                                 size: CGSize(width: 0.5, height: 0.2))
        project.elements = [
            CanvasElement(content: .photo(PhotoContent(imageID: "a")), center: .zero, size: CGSize(width: 1, height: 1)),
            text,
            CanvasElement(content: .photo(PhotoContent(imageID: "b")), center: .zero, size: CGSize(width: 1, height: 1)),
        ]
        let result = LayoutTemplate.grid.apply(to: project)
        XCTAssertEqual(result.count, 9) // 8 frames + the text
        XCTAssertEqual(result.compactMap(\.photoImageID), ["a", "b"])
        XCTAssertEqual(result[0].photoImageID, "a")
        XCTAssertEqual(result[1].photoImageID, "b")
        XCTAssertEqual(result.last, text, "Text stays on top and unchanged")
    }
}

final class HistoryTests: XCTestCase {
    func testUndoRedo() {
        var history = History<Int>()
        history.record(1)
        history.record(2)
        XCTAssertEqual(history.undo(current: 3), 2)
        XCTAssertEqual(history.undo(current: 2), 1)
        XCTAssertNil(history.undo(current: 1))
        XCTAssertEqual(history.redo(current: 1), 2)
        XCTAssertEqual(history.redo(current: 2), 3)
        XCTAssertNil(history.redo(current: 3))
    }

    func testNewChangeClearsRedo() {
        var history = History<Int>()
        history.record(1)
        _ = history.undo(current: 2)
        XCTAssertTrue(history.canRedo)
        history.record(1)
        XCTAssertFalse(history.canRedo)
    }

    func testLimit() {
        var history = History<Int>(limit: 3)
        for value in 0..<10 { history.record(value) }
        XCTAssertEqual(history.past, [7, 8, 9])
    }
}

final class SnappingTests: XCTestCase {
    func testTargets() {
        XCTAssertEqual(Snapping.horizontalTargets(slideCount: 2), [0, 0.5, 1, 1.5, 2])
        XCTAssertEqual(Snapping.verticalTargets(heightRatio: 1.25), [0, 0.625, 1.25])
    }

    func testCenterSnapsToSeam() {
        let result = Snapping.snap(center: 1.01, length: 0.3, targets: [0, 1, 2], threshold: 0.02)
        XCTAssertEqual(result.offset, -0.01, accuracy: 0.0001)
        XCTAssertEqual(result.guide, 1)
    }

    func testEdgeSnapsToSlideEdge() {
        // Left edge at 0.995 snaps to the seam at 1.
        let result = Snapping.snap(center: 1.145, length: 0.3, targets: [1], threshold: 0.01)
        XCTAssertEqual(result.offset, 0.005, accuracy: 0.0001)
        XCTAssertEqual(result.guide, 1)
    }

    func testNoSnapOutsideThreshold() {
        let result = Snapping.snap(center: 0.7, length: 0.1, targets: [0, 1], threshold: 0.02)
        XCTAssertEqual(result, Snapping.Result(offset: 0, guide: nil))
    }

    func testAngleSnapping() {
        XCTAssertEqual(Snapping.snapAngle(0.02), 0)
        XCTAssertEqual(Snapping.snapAngle(.pi / 2 + 0.01), .pi / 2, accuracy: 0.0001)
        XCTAssertEqual(Snapping.snapAngle(0.5), 0.5)
    }
}
