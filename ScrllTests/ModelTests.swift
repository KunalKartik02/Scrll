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
            CanvasElement(content: .photo(PhotoContent(imageID: "a")), center: CGPoint(x: 0.5, y: 0.6), size: CGSize(width: 1, height: 1)),
            text,
            CanvasElement(content: .photo(PhotoContent(imageID: "b")), center: CGPoint(x: 1.5, y: 0.6), size: CGSize(width: 1, height: 1)),
        ]
        let result = LayoutTemplate.grid.apply(to: project)
        XCTAssertEqual(result.count, 9) // 8 frames + the text
        XCTAssertEqual(result.compactMap(\.photoImageID), ["a", "b"])
        XCTAssertEqual(result[0].photoImageID, "a")
        XCTAssertEqual(result[1].photoImageID, "b")
        XCTAssertEqual(result.last, text, "Text stays on top and unchanged")
    }
}

final class LayoutSectionTests: XCTestCase {
    private func photo(_ id: String?, x: Double, width: Double = 0.5) -> CanvasElement {
        CanvasElement(content: .photo(PhotoContent(imageID: id)), center: CGPoint(x: x, y: 0.6),
                      size: CGSize(width: width, height: 0.5))
    }

    private func noOverlaps(_ frames: [CGRect], file: StaticString = #filePath, line: UInt = #line) {
        for (i, a) in frames.enumerated() {
            for b in frames[(i + 1)...] {
                XCTAssertFalse(a.insetBy(dx: 0.001, dy: 0.001).intersects(b), "\(a) overlaps \(b)", file: file, line: line)
            }
        }
    }

    func testTightLayoutsCrossSeamsWithoutOverlapping() {
        for layout in [LayoutTemplate.seamlessTight, .bridge, .brick] {
            for format in CanvasFormat.allCases {
                for slides in 1...6 {
                    let frames = layout.frames(slideCount: slides, heightRatio: format.heightRatio)
                    noOverlaps(frames)
                    for seam in 1..<max(slides, 1) {
                        XCTAssertTrue(frames.contains { $0.minX < Double(seam) && $0.maxX > Double(seam) },
                                      "\(layout) \(format) \(slides): nothing crosses seam \(seam)")
                    }
                }
            }
        }
    }

    func testTightLayoutsUseMoreOfTheCanvasThanSeamless() {
        func coverage(_ layout: LayoutTemplate) -> Double {
            layout.frames(slideCount: 4, heightRatio: 1.25).reduce(0) { $0 + $1.width * $1.height } / (4 * 1.25)
        }
        let seamless = coverage(.seamless)
        for layout in [LayoutTemplate.seamlessTight, .bridge, .brick] {
            XCTAssertGreaterThan(coverage(layout), seamless + 0.2, "\(layout)")
        }
    }

    func testChangingLayoutNeverDropsPhotos() {
        var project = Project(title: "T", format: .portrait, slideCount: 3)
        project.elements = [photo("a", x: 0.5), photo("b", x: 1.5), photo("c", x: 2.5), photo(nil, x: 1)]
        for layout in LayoutTemplate.allCases {
            let result = layout.apply(to: project)
            XCTAssertEqual(Set(result.compactMap(\.photoImageID)), ["a", "b", "c"], "\(layout)")
        }
        // Panorama has one frame: the first photo fills it, the others stay where they were.
        let panorama = LayoutTemplate.panorama.apply(to: project)
        XCTAssertEqual(panorama.compactMap(\.photoImageID), ["a", "b", "c"])
        XCTAssertEqual(panorama[0].frame, CGRect(x: 0, y: 0, width: 3, height: 1.25))
        XCTAssertEqual(panorama[2].center, CGPoint(x: 2.5, y: 0.6))
    }

    func testPhotosRefillLeftToRight() {
        var project = Project(title: "T", format: .square, slideCount: 3)
        project.elements = [photo("right", x: 2.5), photo("left", x: 0.5), photo("middle", x: 1.5)]
        let result = LayoutTemplate.fullBleed.apply(to: project)
        XCTAssertEqual(result.map(\.photoImageID), ["left", "middle", "right"])
        XCTAssertEqual(result.map(\.center.x), [0.5, 1.5, 2.5])
    }

    func testCornerRoundingIsKeptWhenPhotosMove() {
        var project = Project(title: "T", format: .square, slideCount: 1)
        project.elements = [CanvasElement(content: .photo(PhotoContent(imageID: "a", cornerFraction: 0.2)),
                                          center: CGPoint(x: 0.5, y: 0.5), size: CGSize(width: 0.5, height: 0.5))]
        let result = LayoutTemplate.framed.apply(to: project)
        XCTAssertEqual(result.first?.content, .photo(PhotoContent(imageID: "a", cornerFraction: 0.2)))
    }

    func testStackingLayoutsOnRunsOfSlides() {
        // Seamless on 1–3, grid on 4–6, seamless on 7–9.
        var project = Project(title: "T", format: .portrait, slideCount: 9)
        project.elements = LayoutTemplate.seamless.apply(to: project)
        let text = CanvasElement(content: .text(TextContent(text: "Hi")), center: CGPoint(x: 4.5, y: 0.3),
                                 size: CGSize(width: 0.5, height: 0.2))
        project.elements.append(text)
        project.elements = LayoutTemplate.grid.apply(to: project, slides: 3..<6)

        let photos = project.elements.filter { if case .photo = $0.content { return true } else { return false } }
        let inGrid = photos.filter { $0.frame.minX >= 3 && $0.frame.maxX <= 6 }
        XCTAssertEqual(inGrid.count, 12, "4 grid cells on each of slides 4–6")
        // Seamless photos remain on seams 1|2, 2|3, 7|8 and 8|9; the ones touching slides 4–6 were replaced.
        let seamless = photos.filter { !($0.frame.minX >= 3 && $0.frame.maxX <= 6) }
        XCTAssertEqual(seamless.map { $0.center.x }.sorted(), [1, 2, 7, 8])
        XCTAssertTrue(project.elements.contains(text), "Text is untouched")
    }

    func testSectionKeepsItsPhotos() {
        var project = Project(title: "T", format: .square, slideCount: 4)
        project.elements = [photo("a", x: 0.5), photo("b", x: 2.5), photo("c", x: 3.5)]
        let result = LayoutTemplate.sideBySide.apply(to: project, slides: 2..<4)
        XCTAssertEqual(Set(result.compactMap(\.photoImageID)), ["a", "b", "c"])
        XCTAssertEqual(result.first { $0.photoImageID == "a" }?.center, CGPoint(x: 0.5, y: 0.6), "Slide 1 untouched")
        let b = try? XCTUnwrap(result.first { $0.photoImageID == "b" })
        XCTAssertEqual(b?.frame.minX ?? 0, 2.02, accuracy: 0.0001, "b moved into the first new frame")
    }

    func testRangeIsClamped() {
        XCTAssertEqual(LayoutTemplate.clamped(nil, slideCount: 3), 0..<3)
        XCTAssertEqual(LayoutTemplate.clamped(2..<9, slideCount: 3), 2..<3)
        XCTAssertEqual(LayoutTemplate.clamped(5..<9, slideCount: 3), 2..<3)
    }
}

final class OverlapLayoutTests: XCTestCase {
    private let overlapping: [LayoutTemplate] = [.overlap, .scattered, .layered]

    func testPhotosOverlapAndHaveDepth() {
        for layout in overlapping {
            for format in CanvasFormat.allCases {
                for slides in 1...6 {
                    let slots = layout.slots(slideCount: slides, heightRatio: format.heightRatio)
                    let rects = slots.map(\.rect)
                    let overlaps = rects.indices.contains { i in
                        rects.indices.contains { j in i < j && rects[i].intersection(rects[j]).width > 0.05 }
                    }
                    XCTAssertTrue(overlaps, "\(layout) \(format) \(slides): photos should overlap")
                    XCTAssertTrue(slots.contains { $0.shadow > 0 }, "\(layout): needs shadows for depth")
                    for seam in 1..<max(slides, 1) {
                        XCTAssertTrue(rects.contains { $0.minX < Double(seam) && $0.maxX > Double(seam) },
                                      "\(layout) \(format) \(slides): nothing crosses seam \(seam)")
                    }
                }
            }
        }
    }

    func testScatteredPhotosAreTiltedPrints() {
        let slots = LayoutTemplate.scattered.slots(slideCount: 3, heightRatio: 1.25)
        XCTAssertEqual(slots.count, 5, "One per slide and one per seam")
        XCTAssertTrue(slots.allSatisfy { $0.rotation != 0 && $0.border > 0 })
    }

    func testFlatLayoutsHaveNoStyling() {
        for layout in LayoutTemplate.allCases where !overlapping.contains(layout) {
            XCTAssertTrue(layout.slots(slideCount: 3, heightRatio: 1).allSatisfy {
                $0.rotation == 0 && $0.shadow == 0 && $0.border == 0
            }, "\(layout)")
        }
    }

    func testApplyingCarriesTiltAndStyleThenGridClearsIt() {
        var project = Project(title: "T", format: .portrait, slideCount: 2)
        project.elements = [CanvasElement(content: .photo(PhotoContent(imageID: "a", cornerFraction: 0.1)),
                                          center: CGPoint(x: 0.5, y: 0.5), size: CGSize(width: 0.5, height: 0.5))]
        project.elements = LayoutTemplate.scattered.apply(to: project)
        let first = project.elements[0]
        XCTAssertEqual(first.photoImageID, "a")
        XCTAssertNotEqual(first.rotation, 0)
        XCTAssertEqual(first.content, .photo(PhotoContent(imageID: "a", cornerFraction: 0.1, shadow: 0.9, border: 0.03)))

        project.elements = LayoutTemplate.grid.apply(to: project)
        let gridFirst = project.elements[0]
        XCTAssertEqual(gridFirst.photoImageID, "a")
        XCTAssertEqual(gridFirst.rotation, 0)
        XCTAssertEqual(gridFirst.content, .photo(PhotoContent(imageID: "a", cornerFraction: 0.1)))
    }

    func testOldProjectsWithoutShadowOrBorderStillLoad() throws {
        let json = #"{"imageID":"x.jpg","cornerFraction":0.2}"#
        let photo = try JSONDecoder().decode(PhotoContent.self, from: Data(json.utf8))
        XCTAssertEqual(photo, PhotoContent(imageID: "x.jpg", cornerFraction: 0.2))
        let empty = try JSONDecoder().decode(PhotoContent.self, from: Data("{}".utf8))
        XCTAssertEqual(empty, PhotoContent())
    }

    func testFillingEmptyFramesKeepsTheirLook() {
        var project = Project(title: "T", format: .portrait, slideCount: 3)
        project.elements = LayoutTemplate.scattered.apply(to: project)
        var ids = ["a", "b"][...]
        project.fillEmptyPhotoFrames(with: &ids)
        XCTAssertTrue(ids.isEmpty)
        let filled = project.elements.filter { $0.photoImageID != nil }
        XCTAssertEqual(filled.count, 2)
        for element in filled {
            guard case let .photo(photo) = element.content else { return XCTFail() }
            XCTAssertEqual(photo.border, 0.03)
            XCTAssertEqual(photo.shadow, 0.9)
            XCTAssertNotEqual(element.rotation, 0)
        }
        XCTAssertEqual(filled.map(\.photoImageID), ["a", "b"], "Filled left to right")
        XCTAssertLessThan(filled[0].center.x, filled[1].center.x)
    }

    func testShadowAndBorderRoundTrip() throws {
        let photo = PhotoContent(imageID: "y", cornerFraction: 0.1, shadow: 0.7, border: 0.04)
        let decoded = try JSONDecoder().decode(PhotoContent.self, from: JSONEncoder().encode(photo))
        XCTAssertEqual(decoded, photo)
    }
}

final class ResizeMathTests: XCTestCase {
    func testDraggingCornerKeepsOppositeCornerFixed() {
        let result = ResizeMath.resize(center: CGPoint(x: 1, y: 1), size: CGSize(width: 0.4, height: 0.4), rotation: 0,
                                       corner: .bottomTrailing, translation: CGSize(width: 0.2, height: 0.1), keepAspect: false)
        XCTAssertEqual(result.size.width, 0.6, accuracy: 0.0001)
        XCTAssertEqual(result.size.height, 0.5, accuracy: 0.0001)
        // Top-left corner stays at (0.8, 0.8).
        XCTAssertEqual(result.center.x - result.size.width / 2, 0.8, accuracy: 0.0001)
        XCTAssertEqual(result.center.y - result.size.height / 2, 0.8, accuracy: 0.0001)
    }

    func testTopLeadingShrinks() {
        let result = ResizeMath.resize(center: CGPoint(x: 1, y: 1), size: CGSize(width: 0.4, height: 0.4), rotation: 0,
                                       corner: .topLeading, translation: CGSize(width: 0.1, height: 0.1), keepAspect: false)
        XCTAssertEqual(result.size.width, 0.3, accuracy: 0.0001)
        XCTAssertEqual(result.center.x + result.size.width / 2, 1.2, accuracy: 0.0001, "Right edge fixed")
    }

    func testSizeNeverCollapses() {
        let result = ResizeMath.resize(center: .zero, size: CGSize(width: 0.4, height: 0.4), rotation: 0,
                                       corner: .bottomTrailing, translation: CGSize(width: -5, height: -5), keepAspect: false)
        XCTAssertEqual(result.size.width, ResizeMath.minimumSide)
        XCTAssertEqual(result.size.height, ResizeMath.minimumSide)
    }

    func testKeepAspectScalesEvenly() {
        let result = ResizeMath.resize(center: .zero, size: CGSize(width: 0.8, height: 0.2), rotation: 0,
                                       corner: .bottomTrailing, translation: CGSize(width: 0.8, height: 0), keepAspect: true)
        XCTAssertEqual(result.size.width / result.size.height, 4, accuracy: 0.0001)
    }

    func testRotatedElementResizesAlongItsOwnAxes() {
        // Rotated 90°: dragging the bottom-trailing corner straight down lengthens the element's width.
        let result = ResizeMath.resize(center: .zero, size: CGSize(width: 0.4, height: 0.2), rotation: .pi / 2,
                                       corner: .bottomTrailing, translation: CGSize(width: 0, height: 0.2), keepAspect: false)
        XCTAssertEqual(result.size.width, 0.6, accuracy: 0.0001)
        XCTAssertEqual(result.size.height, 0.2, accuracy: 0.0001)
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
