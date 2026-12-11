import XCTest
@testable import Scrll

/// Regression tests for bugs found in the December 2026 bug bash.
final class LayoutRegressionTests: XCTestCase {
    private func photo(_ id: String?, x: Double, y: Double = 0.5, size: Double = 0.3) -> CanvasElement {
        CanvasElement(content: .photo(PhotoContent(imageID: id)), center: CGPoint(x: x, y: y),
                      size: CGSize(width: size, height: size))
    }

    private func shape(x: Double) -> CanvasElement {
        CanvasElement(content: .shape(ShapeContent(kind: .rectangle, color: .white)),
                      center: CGPoint(x: x, y: 0.5), size: CGSize(width: 1, height: 1))
    }

    func testApplyingALayoutKeepsBackdropShapesBehindPhotos() {
        var project = Project(title: "T", format: .square, slideCount: 1)
        let backdrop = shape(x: 0.5)
        let text = CanvasElement(content: .text(TextContent(text: "Hi", color: .black)),
                                 center: CGPoint(x: 0.5, y: 0.5), size: CGSize(width: 0.5, height: 0.2))
        project.elements = [backdrop, photo("a", x: 0.3), photo("b", x: 0.7), text]
        project.elements = LayoutTemplate.grid.apply(to: project)
        XCTAssertEqual(project.elements.first?.id, backdrop.id, "Backdrop stays at the back")
        XCTAssertEqual(project.elements.last?.id, text.id, "Text stays in front")
    }

    func testLayoutOnABlankProjectPutsPhotosAboveBackdropShapes() {
        var project = Project(title: "T", format: .square, slideCount: 1)
        let backdrop = shape(x: 0.5)
        project.elements = [backdrop]
        project.elements = LayoutTemplate.grid.apply(to: project)
        XCTAssertEqual(project.elements.first?.id, backdrop.id)
        XCTAssertTrue(project.elements.dropFirst().allSatisfy { $0.isPhotoPlaceholder })
    }

    func testReapplyingALayoutKeepsEveryPhotoInItsFrame() {
        for layout in LayoutTemplate.allCases {
            var project = Project(title: "T", format: .portrait, slideCount: 3)
            project.elements = layout.apply(to: project)
            var ids = (0..<project.elements.count).map { "img-\($0)" }[...]
            project.fillEmptyPhotoFrames(with: &ids)
            let before = project.elements.map { ($0.photoImageID, $0.center) }
            project.elements = layout.apply(to: project)
            let after = project.elements.map { ($0.photoImageID, $0.center) }
            XCTAssertEqual(before.count, after.count, "\(layout)")
            for (old, new) in zip(before.sorted { $0.0 ?? "" < $1.0 ?? "" }, after.sorted { $0.0 ?? "" < $1.0 ?? "" }) {
                XCTAssertEqual(old.0, new.0, "\(layout)")
                XCTAssertEqual(old.1.x, new.1.x, accuracy: 1e-9, "\(layout): \(old.0 ?? "") moved")
                XCTAssertEqual(old.1.y, new.1.y, accuracy: 1e-9, "\(layout): \(old.0 ?? "") moved")
            }
        }
    }

    func testGridFillsInReadingOrder() {
        var project = Project(title: "T", format: .square, slideCount: 1)
        project.elements = LayoutTemplate.grid.apply(to: project)
        var ids = ["1", "2", "3", "4"][...]
        project.fillEmptyPhotoFrames(with: &ids)
        let byID = Dictionary(uniqueKeysWithValues: project.elements.compactMap { e in e.photoImageID.map { ($0, e.center) } })
        XCTAssertLessThan(byID["1"]!.x, byID["2"]!.x, "1 then 2 across the top row")
        XCTAssertEqual(byID["1"]!.y, byID["2"]!.y, accuracy: 1e-9)
        XCTAssertLessThan(byID["2"]!.y, byID["3"]!.y, "then the second row")
    }

    func testApplyingALayoutKeepsPhotoOpacity() {
        var project = Project(title: "T", format: .square, slideCount: 1)
        var faded = photo("a", x: 0.5)
        faded.opacity = 0.3
        project.elements = [faded]
        project.elements = LayoutTemplate.fullBleed.apply(to: project)
        XCTAssertEqual(project.elements.first { $0.photoImageID == "a" }?.opacity, 0.3)
    }

    func testFramesOnRemovedSlidesAreNotFilled() {
        var project = Project(title: "T", format: .square, slideCount: 3)
        project.elements = LayoutTemplate.fullBleed.apply(to: project)
        project.slideCount = 1
        var ids = ["a", "b", "c"][...]
        project.fillEmptyPhotoFrames(with: &ids)
        XCTAssertEqual(Array(ids), ["b", "c"], "Only the visible frame takes a photo")
        XCTAssertFalse(project.isOnCanvas(project.elements[2]))
        XCTAssertTrue(project.isOnCanvas(project.elements[0]))
    }

    func testRotatedBoundingSize() {
        var element = photo("a", x: 0.5)
        element.size = CGSize(width: 0.8, height: 0.2)
        element.rotation = .pi / 2
        XCTAssertEqual(element.rotatedBoundingSize.width, 0.2, accuracy: 1e-9)
        XCTAssertEqual(element.rotatedBoundingSize.height, 0.8, accuracy: 1e-9)
    }
}

@MainActor
final class EditorModelRegressionTests: XCTestCase {
    private var root: URL!

    override func setUp() async throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func makeModel(slides: Int = 3) -> (EditorModel, UUID, UUID) {
        var project = Project(title: "T", format: .square, slideCount: slides)
        let a = CanvasElement(content: .shape(ShapeContent(kind: .rectangle, color: .white)),
                              center: CGPoint(x: 0.5, y: 0.5), size: CGSize(width: 0.3, height: 0.3))
        let b = CanvasElement(content: .shape(ShapeContent(kind: .rectangle, color: .white)),
                              center: CGPoint(x: 2.5, y: 0.5), size: CGSize(width: 0.3, height: 0.3))
        project.elements = [a, b]
        let model = EditorModel(project: project, store: ProjectStore(rootURL: root))
        return (model, a.id, b.id)
    }

    private func color(of id: UUID, in model: EditorModel) -> RGBAColor? {
        guard let index = model.project.index(of: id), case let .shape(shape) = model.project.elements[index].content else { return nil }
        return shape.color
    }

    func testColourChangeAndNextDragAreSeparateUndoSteps() {
        let (model, a, b) = makeModel()
        model.selectedID = a
        model.continuousUpdateSelected("shapeColor") { element in
            if case var .shape(shape) = element.content { shape.color = .black; element.content = .shape(shape) }
        }
        model.selectedID = b
        model.dragChanged(id: b, translation: CGSize(width: 10, height: 0), unit: 100)
        model.dragEnded()

        model.undo()
        XCTAssertEqual(model.project.elements[1].center.x, 2.5, accuracy: 1e-9, "Drag undone")
        XCTAssertEqual(color(of: a, in: model), .black, "Colour change still there after one undo")
        model.undo()
        XCTAssertEqual(color(of: a, in: model), .white)
    }

    func testDragThatTurnsIntoAPinchIsOneUndoStep() {
        let (model, a, _) = makeModel()
        model.selectedID = a
        model.dragChanged(id: a, translation: CGSize(width: 10, height: 0), unit: 100)
        model.transformChanged(scale: 1.5, rotation: 0)
        model.dragEnded()
        model.transformChanged(scale: 2, rotation: 0)
        model.transformEnded()
        model.undo()
        XCTAssertEqual(model.project.elements[0].center.x, 0.5, accuracy: 1e-9)
        XCTAssertEqual(model.project.elements[0].size.width, 0.3, accuracy: 1e-9)
        XCTAssertFalse(model.canUndo)
    }

    func testCancelledDragDoesNotMakeTheNextElementJump() {
        let (model, a, b) = makeModel()
        model.selectedID = a
        model.dragChanged(id: a, translation: CGSize(width: 10, height: 0), unit: 100)
        // The system cancels the drag: no dragEnded. The user picks another element.
        model.selectedID = b
        model.dragChanged(id: b, translation: CGSize(width: 1, height: 0), unit: 100)
        XCTAssertEqual(model.project.elements[1].center.x, 2.51, accuracy: 0.02, "Starts from its own centre")
    }

    func testElementsCannotBeDraggedOffTheCanvas() {
        let (model, a, _) = makeModel()
        model.selectedID = a
        model.dragChanged(id: a, translation: CGSize(width: 10_000, height: 10_000), unit: 100)
        model.dragEnded()
        let center = model.project.elements[0].center
        XCTAssertLessThanOrEqual(center.x, 3)
        XCTAssertLessThanOrEqual(center.y, model.project.heightRatio)
    }

    func testRemovingTheSlideOfTheSelectionDeselectsIt() {
        let (model, _, b) = makeModel()
        model.selectedID = b
        model.setSlideCount(1)
        XCTAssertNil(model.selectedID)
    }

    func testPinchCannotShrinkTextBelowTheResizeMinimum() {
        var project = Project(title: "T", format: .square, slideCount: 1)
        let text = CanvasElement(content: .text(TextContent(text: "Hi", color: .black)),
                                 center: CGPoint(x: 0.5, y: 0.5), size: CGSize(width: 0.5, height: 0.2))
        project.elements = [text]
        let model = EditorModel(project: project, store: ProjectStore(rootURL: root))
        model.selectedID = text.id
        model.transformChanged(scale: 0.01, rotation: 0)
        model.transformEnded()
        let element = model.project.elements[0]
        XCTAssertGreaterThanOrEqual(element.size.height, ResizeMath.minimumSide - 1e-9)
        guard case let .text(content) = element.content, case let .text(original) = text.content else { return XCTFail() }
        XCTAssertEqual(content.fontSize / original.fontSize, Double(element.size.width / text.size.width), accuracy: 1e-6,
                       "Font shrinks with the box, no further")
    }
}
