import PhotosUI
import SwiftUI

/// State and actions for editing one project. Every change goes through `mutate` so it can be
/// undone and is saved automatically.
@MainActor
final class EditorModel: ObservableObject {
    @Published private(set) var project: Project
    @Published var selectedID: UUID? {
        // A gesture that never ended (cancelled by the system) must not leak into the next one.
        didSet { if selectedID != oldValue { resetGestureState() } }
    }
    @Published private(set) var guideX: Double?
    @Published private(set) var guideY: Double?
    /// Slide currently in view; new items are placed here.
    @Published var visibleSlide = 0
    @Published var errorMessage: String?
    @Published private(set) var isImporting = false
    /// Photos finished and total in the running import, for the progress overlay.
    @Published private(set) var importProgress = (done: 0, total: 0)

    private var history = History<Project>(limit: 60)
    private let store: ProjectStore
    private let images: ImageStore
    private var saveTask: Task<Void, Never>?
    private var lastSaveFailed = false

    // Gesture bookkeeping, keyed by element so a cancelled gesture can't affect another element.
    private var dragStart: (id: UUID, center: CGPoint)?
    private var transformStart: (id: UUID, size: CGSize, rotation: Double, fontSize: Double?)?
    private var resizeStart: (id: UUID, center: CGPoint, size: CGSize, fontSize: Double?)?
    private var isEditingContinuously = false
    /// What the open continuous change is about (e.g. a colour picker on one element). A change
    /// about something else starts a new undo step.
    private var continuousKey: String?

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

    /// Full-resolution photos for one export. Make a new one per export so its cache is freed after.
    func makeExportImageLoader() -> ExportImageLoader {
        images.fullResolutionLoader(folder: store.folder(for: project.id))
    }

    // MARK: - Changes, undo and saving

    func mutate(_ change: (inout Project) -> Void) {
        // A discrete change closes any open continuous change (e.g. after using a colour picker).
        isEditingContinuously = false
        continuousKey = nil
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
    func beginContinuousChange(key: String = "") {
        if isEditingContinuously && continuousKey == key { return }
        isEditingContinuously = true
        continuousKey = key
        history.record(project)
    }

    /// Part of a change made of many small steps. Steps with the same key share one undo step.
    /// Saving is scheduled every time, so a change with no clear end (a colour picker) is kept.
    func continuousChange(key: String = "", _ change: (inout Project) -> Void) {
        beginContinuousChange(key: key)
        change(&project)
        project.updatedAt = Date()
        scheduleSave()
    }

    func endContinuousChange() {
        guard isEditingContinuously else { return }
        isEditingContinuously = false
        continuousKey = nil
        scheduleSave()
    }

    func undo() {
        isEditingContinuously = false
        continuousKey = nil
        guard let previous = history.undo(current: project) else { return }
        project = previous
        dropStaleSelection()
        scheduleSave()
    }

    func redo() {
        isEditingContinuously = false
        continuousKey = nil
        guard let next = history.redo(current: project) else { return }
        project = next
        dropStaleSelection()
        scheduleSave()
    }

    /// Clears the selection when the element is gone or no longer on any slide.
    private func dropStaleSelection() {
        if let selectedID, let index = project.index(of: selectedID) {
            if !project.isOnCanvas(project.elements[index]) { self.selectedID = nil }
        } else if selectedID != nil {
            selectedID = nil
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
        do {
            try store.save(project)
            lastSaveFailed = false
        } catch {
            // Autosave retries on the next change; tell the user once rather than on every attempt.
            if !lastSaveFailed {
                errorMessage = "Your changes couldn't be saved. \(error.localizedDescription)"
            }
            lastSaveFailed = true
        }
    }

    func finishEditing() {
        saveNow()
        // Photos still being imported are on disk but not in the project yet; cleaning up now
        // would delete them. Unused files are removed next time instead.
        if !isImporting {
            store.removeUnusedImages(in: project)
        }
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

    /// `property` names what is being changed, so e.g. a colour change and the next slider
    /// drag become separate undo steps.
    func continuousUpdateSelected(_ property: String = "", _ change: (inout CanvasElement) -> Void) {
        guard let selectedID else { return }
        continuousChange(key: "\(property):\(selectedID)") { project in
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
        importProgress = (0, items.count)
        defer {
            isImporting = false
            importProgress = (0, 0)
        }

        let images = images
        let folder = projectFolder
        var imported: [ImageStore.Imported] = []
        var failures: [String] = []
        for item in items {
            do {
                if let data = try await item.loadTransferable(type: Data.self) {
                    // Decoding, downsampling and encoding run off the main actor.
                    imported.append(try await Self.importInBackground(data, store: images, folder: folder))
                }
            } catch {
                failures.append(error.localizedDescription)
            }
            importProgress.done += 1
        }
        if let first = failures.first {
            errorMessage = failures.count == 1 ? first : "\(failures.count) photos couldn't be added. \(first)"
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
            var ids = queue.map(\.imageID)[...]
            if let filledID = project.fillEmptyPhotoFrames(with: &ids) { lastID = filledID }
            queue = queue.suffix(ids.count)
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

    nonisolated static func importInBackground(
        _ data: Data, store: ImageStore, folder: URL
    ) async throws -> ImageStore.Imported {
        try await runOffMain { try store.importImage(data: data, into: folder) }
    }

    /// Runs slow synchronous work on a background thread and waits for it without blocking the main actor.
    nonisolated static func runOffMain<T: Sendable>(_ work: @escaping @Sendable () throws -> T) async throws -> T {
        try await Task.detached(priority: .userInitiated, operation: work).value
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
        dropStaleSelection()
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

    private func resetGestureState() {
        let wasActive = dragStart != nil || transformStart != nil || resizeStart != nil
        dragStart = nil
        transformStart = nil
        resizeStart = nil
        guideX = nil
        guideY = nil
        if wasActive { endContinuousChange() }
    }

    /// Closes the undo step once no finger gesture is still running (a drag can turn into a pinch).
    private func endGestureIfIdle() {
        if dragStart == nil && transformStart == nil && resizeStart == nil {
            guideX = nil
            guideY = nil
            endContinuousChange()
        }
    }

    private func gestureKey(_ id: UUID) -> String { "gesture:\(id)" }

    func dragChanged(id: UUID, translation: CGSize, unit: CGFloat) {
        guard let index = project.index(of: id) else { return }
        if dragStart?.id != id {
            dragStart = (id, project.elements[index].center)
        }
        guard let start = dragStart?.center else { return }
        let element = project.elements[index]
        var center = CGPoint(x: start.x + translation.width / unit, y: start.y + translation.height / unit)

        // Snap the edges of what is actually drawn, which for a tilted element is its bounding box.
        let bounds = element.rotatedBoundingSize
        let threshold = 10 / Double(unit) // about 10 points on screen
        let snapX = Snapping.snap(
            center: Double(center.x), length: Double(bounds.width),
            targets: Snapping.horizontalTargets(slideCount: project.slideCount), threshold: threshold
        )
        let snapY = Snapping.snap(
            center: Double(center.y), length: Double(bounds.height),
            targets: Snapping.verticalTargets(heightRatio: project.heightRatio), threshold: threshold
        )
        center.x += CGFloat(snapX.offset)
        center.y += CGFloat(snapY.offset)
        // Keep the middle of the element on the canvas so it can't be lost off the edge.
        center.x = min(max(center.x, 0), project.canvasSize.width)
        center.y = min(max(center.y, 0), project.canvasSize.height)
        guideX = snapX.guide
        guideY = snapY.guide

        continuousChange(key: gestureKey(id)) { $0.elements[index].center = center }
    }

    func dragEnded() {
        dragStart = nil
        endGestureIfIdle()
    }

    func transformChanged(scale: CGFloat, rotation: Double) {
        guard let selectedID, let index = project.index(of: selectedID) else { return }
        if transformStart?.id != selectedID {
            let element = project.elements[index]
            var fontSize: Double?
            if case let .text(text) = element.content { fontSize = text.fontSize }
            transformStart = (selectedID, element.size, element.rotation, fontSize)
        }
        guard let start = transformStart else { return }
        // Same limits as corner resizing; text keeps its font in step with its box.
        let shortest = Double(min(start.size.width, start.size.height))
        let longest = Double(max(start.size.width, start.size.height))
        let minFactor = Double(ResizeMath.minimumSide) / max(shortest, 0.0001)
        let maxFactor = max(Double(project.canvasSize.width), project.heightRatio) * 2 / max(longest, 0.0001)
        let factor = min(max(Double(scale), minFactor), max(maxFactor, minFactor))
        let newSize = CGSize(width: start.size.width * CGFloat(factor), height: start.size.height * CGFloat(factor))
        let newRotation = Snapping.snapAngle(start.rotation + rotation)
        continuousChange(key: gestureKey(selectedID)) { project in
            project.elements[index].size = newSize
            project.elements[index].rotation = newRotation
            if let fontSize = start.fontSize, case var .text(text) = project.elements[index].content {
                text.fontSize = fontSize * factor
                project.elements[index].content = .text(text)
            }
        }
    }

    func transformEnded() {
        transformStart = nil
        endGestureIfIdle()
    }

    /// One-finger resize from a corner handle. The opposite corner stays put. Photos and shapes
    /// resize freely; text scales evenly so its font grows with the box.
    func resizeChanged(id: UUID, corner: ResizeCorner, translation: CGSize, unit: CGFloat) {
        guard let index = project.index(of: id) else { return }
        if resizeStart?.id != id {
            let element = project.elements[index]
            var fontSize: Double?
            if case let .text(text) = element.content { fontSize = text.fontSize }
            resizeStart = (id, element.center, element.size, fontSize)
        }
        guard let start = resizeStart else { return }
        let rotation = project.elements[index].rotation
        let result = ResizeMath.resize(
            center: start.center, size: start.size, rotation: rotation, corner: corner,
            translation: CGSize(width: translation.width / unit, height: translation.height / unit),
            keepAspect: start.fontSize != nil
        )
        continuousChange(key: gestureKey(id)) { project in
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
        endGestureIfIdle()
    }
}
