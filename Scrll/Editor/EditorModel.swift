import PhotosUI
import SwiftUI

/// State and actions for editing one project. Every change goes through `mutate` so it can be
/// undone and is saved automatically.
@MainActor
final class EditorModel: ObservableObject {
    @Published private(set) var project: Project
    @Published var selectedID: UUID?
    @Published private(set) var guideX: Double?
    @Published private(set) var guideY: Double?
    /// Slide currently in view; new items are placed here.
    @Published var visibleSlide = 0
    @Published var errorMessage: String?
    @Published private(set) var isImporting = false

    private var history = History<Project>(limit: 60)
    private let store: ProjectStore
    private let images: ImageStore
    private var saveTask: Task<Void, Never>?

    // Gesture bookkeeping
    private var dragStartCenter: CGPoint?
    private var transformStart: (size: CGSize, rotation: Double, fontSize: Double?)?
    private var resizeStart: (center: CGPoint, size: CGSize, fontSize: Double?)?
    private var isEditingContinuously = false

    init(project: Project, store: ProjectStore, images: ImageStore = .shared) {
        self.project = project
        self.store = store
        self.images = images
    }

    var canUndo: Bool { history.canUndo }
    var canRedo: Bool { history.canRedo }

    var selectedElement: CanvasElement? {
        guard let selectedID, let index = project.index(of: selectedID) else { return nil }
        return project.elements[index]
    }

    var projectFolder: URL { store.folder(for: project.id) }

    func image(for imageID: String) -> UIImage? {
        images.image(at: store.imageURL(projectID: project.id, imageID: imageID))
    }

    var imageProvider: (String) -> UIImage? {
        let folder = store.folder(for: project.id)
        let images = images
        return { imageID in images.image(at: folder.appendingPathComponent(imageID)) }
    }

    // MARK: - Changes, undo and saving

    func mutate(_ change: (inout Project) -> Void) {
        // A discrete change closes any open continuous change (e.g. after using a colour picker).
        isEditingContinuously = false
        let before = project
        var after = project
        change(&after)
        guard after != before else { return }
        history.record(before)
        after.updatedAt = Date()
        project = after
        scheduleSave()
    }

    /// Starts a change made of many small steps (a slider drag); recorded as one undo step.
    func beginContinuousChange() {
        guard !isEditingContinuously else { return }
        isEditingContinuously = true
        history.record(project)
    }

    func continuousChange(_ change: (inout Project) -> Void) {
        if !isEditingContinuously { beginContinuousChange() }
        change(&project)
        project.updatedAt = Date()
    }

    func endContinuousChange() {
        guard isEditingContinuously else { return }
        isEditingContinuously = false
        scheduleSave()
    }

    func undo() {
        isEditingContinuously = false
        guard let previous = history.undo(current: project) else { return }
        project = previous
        dropStaleSelection()
        scheduleSave()
    }

    func redo() {
        isEditingContinuously = false
        guard let next = history.redo(current: project) else { return }
        project = next
        dropStaleSelection()
        scheduleSave()
    }

    private func dropStaleSelection() {
        if let selectedID, project.index(of: selectedID) == nil {
            self.selectedID = nil
        }
    }

    private func scheduleSave() {
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: 600_000_000)
            guard !Task.isCancelled else { return }
            self?.saveNow()
        }
    }

    /// Saves immediately and refreshes the thumbnail (called when leaving the editor).
    func saveNow() {
        saveTask?.cancel()
        store.save(project)
    }

    func finishEditing() {
        saveNow()
        store.removeUnusedImages(in: project)
        if let thumbnail = SlideRenderer.thumbnail(project, imageProvider: imageProvider) {
            store.saveThumbnail(thumbnail, for: project.id)
        }
    }

    // MARK: - Element editing

    func updateSelected(_ change: (inout CanvasElement) -> Void) {
        guard let selectedID else { return }
        mutate { project in
            guard let index = project.index(of: selectedID) else { return }
            change(&project.elements[index])
        }
    }

    func continuousUpdateSelected(_ change: (inout CanvasElement) -> Void) {
        guard let selectedID else { return }
        continuousChange { project in
            guard let index = project.index(of: selectedID) else { return }
            change(&project.elements[index])
        }
    }

    func deleteSelected() {
        guard let selectedID else { return }
        mutate { $0.elements.removeAll { $0.id == selectedID } }
        self.selectedID = nil
    }

    func duplicateSelected() {
        guard let element = selectedElement else { return }
        var copy = element
        copy.id = UUID()
        copy.center.x += 0.05
        copy.center.y += 0.05
        mutate { $0.elements.append(copy) }
        selectedID = copy.id
    }

    enum LayerMove { case forward, backward, front, back }

    func moveSelected(_ move: LayerMove) {
        guard let selectedID else { return }
        mutate { project in
            guard let index = project.index(of: selectedID) else { return }
            let element = project.elements.remove(at: index)
            let target: Int
            switch move {
            case .forward: target = min(index + 1, project.elements.count)
            case .backward: target = max(index - 1, 0)
            case .front: target = project.elements.count
            case .back: target = 0
            }
            project.elements.insert(element, at: target)
        }
    }

    /// Makes the selected element cover the slide it is on.
    func fillSlideWithSelected() {
        guard let element = selectedElement else { return }
        let slide = project.slideIndex(atX: element.center.x)
        let rect = project.slideRect(slide)
        updateSelected {
            $0.center = CGPoint(x: rect.midX, y: rect.midY)
            $0.size = rect.size
            $0.rotation = 0
        }
    }

    // MARK: - Adding things

    private var visibleSlideCenter: CGPoint {
        let rect = project.slideRect(min(visibleSlide, project.slideCount - 1))
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    func addText() {
        let element = CanvasElement(
            content: .text(TextContent(text: "Your text", color: textColorForBackground())),
            center: visibleSlideCenter,
            size: CGSize(width: 0.8, height: 0.2)
        )
        mutate { $0.elements.append(element) }
        selectedID = element.id
    }

    func addShape(_ kind: ShapeKind) {
        let side = 0.4
        let element = CanvasElement(
            content: .shape(ShapeContent(kind: kind, color: RGBAColor(red: 0.95, green: 0.55, blue: 0.45))),
            center: visibleSlideCenter,
            size: CGSize(width: side, height: kind == .ellipse ? side : side * 0.6)
        )
        // Shapes go behind photos and text by default so they work as backdrops.
        mutate { $0.elements.insert(element, at: 0) }
        selectedID = element.id
    }

    func addEmptyPhotoFrame() {
        let element = CanvasElement(
            content: .photo(PhotoContent()),
            center: visibleSlideCenter,
            size: CGSize(width: 0.6, height: 0.6)
        )
        mutate { $0.elements.append(element) }
        selectedID = element.id
    }

    private func textColorForBackground() -> RGBAColor {
        let color: RGBAColor
        switch project.background {
        case let .solid(solid): color = solid
        case let .linear(from, _, _): color = from
        }
        let luminance = 0.299 * color.red + 0.587 * color.green + 0.114 * color.blue
        return luminance > 0.55 ? .black : .white
    }

    /// Imports picked photos: fills empty frames first, then adds new photos to the visible slide.
    func importPhotos(_ items: [PhotosPickerItem], into targetID: UUID? = nil) async {
        guard !items.isEmpty else { return }
        isImporting = true
        defer { isImporting = false }

        var imported: [ImageStore.Imported] = []
        for item in items {
            do {
                guard let data = try await item.loadTransferable(type: Data.self) else { continue }
                imported.append(try images.importImage(data: data, into: projectFolder))
            } catch {
                errorMessage = error.localizedDescription
            }
        }
        guard !imported.isEmpty else { return }

        var lastID: UUID?
        mutate { project in
            var queue = imported[...]
            // A specific frame asked for a photo.
            if let targetID, let index = project.index(of: targetID), let first = queue.popFirst() {
                if case var .photo(photo) = project.elements[index].content {
                    photo.imageID = first.imageID
                    project.elements[index].content = .photo(photo)
                    lastID = targetID
                }
            }
            // Then empty frames, left to right.
            let emptyIndices = project.elements.indices
                .filter { project.elements[$0].isPhotoPlaceholder }
                .sorted { project.elements[$0].center.x < project.elements[$1].center.x }
            for index in emptyIndices {
                guard let next = queue.popFirst() else { break }
                project.elements[index].content = .photo(PhotoContent(imageID: next.imageID))
                lastID = project.elements[index].id
            }
            // Anything left becomes a new photo, one per slide starting at the visible slide.
            var slide = min(visibleSlide, project.slideCount - 1)
            while let next = queue.popFirst() {
                let rect = project.slideRect(slide)
                let aspect = next.pixelSize.height > 0 ? next.pixelSize.width / next.pixelSize.height : 1
                var size = CGSize(width: 0.8, height: 0.8 / aspect)
                if size.height > rect.height * 0.8 {
                    size = CGSize(width: rect.height * 0.8 * aspect, height: rect.height * 0.8)
                }
                let element = CanvasElement(
                    content: .photo(PhotoContent(imageID: next.imageID)),
                    center: CGPoint(x: rect.midX, y: rect.midY),
                    size: size
                )
                project.elements.append(element)
                lastID = element.id
                slide = min(slide + 1, project.slideCount - 1)
            }
        }
        selectedID = lastID
    }

    // MARK: - Canvas-wide changes

    /// Applies a layout to some slides (all when nil), so different runs of slides can use
    /// different layouts, e.g. seamless on 1–3, grid on 4–6.
    func apply(_ layout: LayoutTemplate, slides: Range<Int>? = nil) {
        mutate { project in
            project.elements = layout.apply(to: project, slides: slides)
        }
        selectedID = nil
    }

    func setBackground(_ fill: Fill) {
        mutate { $0.background = fill }
    }

    func setSlideCount(_ count: Int) {
        let clamped = Project.clampSlides(count)
        mutate { $0.slideCount = clamped }
        visibleSlide = min(visibleSlide, clamped - 1)
    }

    /// Changes the slide shape, scaling vertical positions so the layout keeps its look.
    func setFormat(_ format: CanvasFormat) {
        mutate { project in
            let ratio = CGFloat(format.heightRatio / project.format.heightRatio)
            project.format = format
            for index in project.elements.indices {
                project.elements[index].center.y *= ratio
                if case .text = project.elements[index].content { continue }
                project.elements[index].size.height *= ratio
            }
        }
    }

    func rename(_ title: String) {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        mutate { $0.title = trimmed }
    }

    // MARK: - Gestures

    func dragChanged(id: UUID, translation: CGSize, unit: CGFloat) {
        guard let index = project.index(of: id) else { return }
        if dragStartCenter == nil {
            dragStartCenter = project.elements[index].center
            beginContinuousChange()
        }
        guard let start = dragStartCenter else { return }
        let element = project.elements[index]
        var center = CGPoint(x: start.x + translation.width / unit, y: start.y + translation.height / unit)

        let threshold = 10 / Double(unit) // about 10 points on screen
        let snapX = Snapping.snap(
            center: Double(center.x), length: Double(element.size.width),
            targets: Snapping.horizontalTargets(slideCount: project.slideCount), threshold: threshold
        )
        let snapY = Snapping.snap(
            center: Double(center.y), length: Double(element.size.height),
            targets: Snapping.verticalTargets(heightRatio: project.heightRatio), threshold: threshold
        )
        center.x += CGFloat(snapX.offset)
        center.y += CGFloat(snapY.offset)
        guideX = snapX.guide
        guideY = snapY.guide

        continuousChange { $0.elements[index].center = center }
    }

    func dragEnded() {
        dragStartCenter = nil
        guideX = nil
        guideY = nil
        endContinuousChange()
    }

    func transformChanged(scale: CGFloat, rotation: Double) {
        guard let selectedID, let index = project.index(of: selectedID) else { return }
        if transformStart == nil {
            let element = project.elements[index]
            var fontSize: Double?
            if case let .text(text) = element.content { fontSize = text.fontSize }
            transformStart = (element.size, element.rotation, fontSize)
            beginContinuousChange()
        }
        guard let start = transformStart else { return }
        let factor = max(Double(scale), 0.05)
        let newSize = CGSize(
            width: max(start.size.width * CGFloat(factor), 0.03),
            height: max(start.size.height * CGFloat(factor), 0.03)
        )
        let newRotation = Snapping.snapAngle(start.rotation + rotation)
        continuousChange { project in
            project.elements[index].size = newSize
            project.elements[index].rotation = newRotation
            if let fontSize = start.fontSize, case var .text(text) = project.elements[index].content {
                text.fontSize = max(fontSize * factor, 0.01)
                project.elements[index].content = .text(text)
            }
        }
    }

    func transformEnded() {
        transformStart = nil
        endContinuousChange()
    }

    /// One-finger resize from a corner handle. The opposite corner stays put. Photos and shapes
    /// resize freely; text scales evenly so its font grows with the box.
    func resizeChanged(id: UUID, corner: ResizeCorner, translation: CGSize, unit: CGFloat) {
        guard let index = project.index(of: id) else { return }
        if resizeStart == nil {
            let element = project.elements[index]
            var fontSize: Double?
            if case let .text(text) = element.content { fontSize = text.fontSize }
            resizeStart = (element.center, element.size, fontSize)
            beginContinuousChange()
        }
        guard let start = resizeStart else { return }
        let rotation = project.elements[index].rotation
        let result = ResizeMath.resize(
            center: start.center, size: start.size, rotation: rotation, corner: corner,
            translation: CGSize(width: translation.width / unit, height: translation.height / unit),
            keepAspect: start.fontSize != nil
        )
        continuousChange { project in
            project.elements[index].center = result.center
            project.elements[index].size = result.size
            if let fontSize = start.fontSize, case var .text(text) = project.elements[index].content {
                text.fontSize = max(fontSize * Double(result.size.width / start.size.width), 0.01)
                project.elements[index].content = .text(text)
            }
        }
    }

    func resizeEnded() {
        resizeStart = nil
        endContinuousChange()
    }
}
