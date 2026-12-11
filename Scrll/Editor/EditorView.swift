import PhotosUI
import SwiftUI

struct EditorView: View {
    @StateObject private var model: EditorModel
    @Environment(\.dismiss) private var dismiss

    @State private var pickerItems: [PhotosPickerItem] = []
    @State private var isPickingPhotos = false
    @State private var photoTargetID: UUID?
    @State private var showingLayouts = false
    @State private var showingBackground = false
    @State private var showingExport = false
    @State private var showingTextEditor = false
    @State private var isRenaming = false
    @State private var renameText = ""

    init(project: Project, store: ProjectStore) {
        _model = StateObject(wrappedValue: EditorModel(project: project, store: store))
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                EditorCanvas(model: model) { frameID in
                    photoTargetID = frameID
                    isPickingPhotos = true
                }
                slideBar
                Divider()
                Group {
                    if let element = model.selectedElement {
                        ElementInspector(
                            model: model,
                            element: element,
                            onReplacePhoto: {
                                photoTargetID = element.id
                                isPickingPhotos = true
                            },
                            onEditText: { showingTextEditor = true }
                        )
                    } else {
                        mainTools
                    }
                }
                .frame(minHeight: 120)
                .background(Color(.secondarySystemBackground))
            }
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { toolbar }
            .photosPicker(
                isPresented: $isPickingPhotos,
                selection: $pickerItems,
                maxSelectionCount: photoTargetID == nil ? 20 : 1,
                matching: .images
            )
            .onChange(of: pickerItems) { _, items in
                guard !items.isEmpty else { return }
                let target = photoTargetID
                pickerItems = []
                photoTargetID = nil
                Task { await model.importPhotos(items, into: target) }
            }
            .onChange(of: isPickingPhotos) { _, presented in
                if !presented && pickerItems.isEmpty { photoTargetID = nil }
            }
            .sheet(isPresented: $showingLayouts) {
                LayoutPickerSheet(model: model)
                    .presentationDetents([.medium, .large])
            }
            .sheet(isPresented: $showingBackground) {
                BackgroundPickerSheet(model: model)
                    .presentationDetents([.medium])
            }
            .sheet(isPresented: $showingTextEditor) {
                TextEditSheet(model: model)
            }
            .sheet(isPresented: $showingExport) {
                ExportSheet(
                    project: model.project,
                    previewImageProvider: model.imageProvider,
                    makeExportImageLoader: model.makeExportImageLoader
                )
            }
            .alert("Rename", isPresented: $isRenaming) {
                TextField("Name", text: $renameText)
                Button("Cancel", role: .cancel) {}
                Button("Save") { model.rename(renameText) }
            }
            .alert("Something Went Wrong", isPresented: Binding(
                get: { model.errorMessage != nil },
                set: { if !$0 { model.errorMessage = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(model.errorMessage ?? "")
            }
            .overlay {
                if model.isImporting {
                    let progress = model.importProgress
                    VStack(spacing: 10) {
                        if progress.total > 1 {
                            ProgressView(value: Double(progress.done), total: Double(progress.total)) {
                                Text("Adding photos…")
                            } currentValueLabel: {
                                Text("\(progress.done) of \(progress.total)")
                            }
                        } else {
                            ProgressView("Adding photos…")
                        }
                    }
                        .frame(width: 220)
                        .accessibilityIdentifier("importProgress")
                        .padding(20)
                        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 14))
                }
            }
        }
    }

    // MARK: - Toolbar

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) {
            Button {
                model.finishEditing()
                dismiss()
            } label: {
                Image(systemName: "xmark")
            }
            .accessibilityLabel("Close")
        }
        ToolbarItem(placement: .principal) {
            Button {
                renameText = model.project.title
                isRenaming = true
            } label: {
                Text(model.project.title)
                    .font(.headline)
                    .foregroundStyle(.primary)
                    .lineLimit(1)
            }
            .accessibilityHint("Rename")
        }
        ToolbarItemGroup(placement: .topBarTrailing) {
            Button { model.undo() } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(!model.canUndo)
                .accessibilityLabel("Undo")
            Button { model.redo() } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(!model.canRedo)
                .accessibilityLabel("Redo")
            Button {
                model.selectedID = nil
                model.saveNow()
                showingExport = true
            } label: {
                Text("Export").fontWeight(.semibold)
            }
            .accessibilityIdentifier("exportButton")
        }
    }

    // MARK: - Slide bar

    private var slideBar: some View {
        HStack(spacing: 12) {
            Menu {
                ForEach(CanvasFormat.allCases) { format in
                    Button {
                        model.setFormat(format)
                    } label: {
                        if format == model.project.format {
                            Label(format.title, systemImage: "checkmark")
                        } else {
                            Text(format.title)
                        }
                    }
                }
            } label: {
                Label(model.project.format.title, systemImage: "aspectratio")
                    .font(.subheadline)
            }
            .accessibilityIdentifier("formatMenu")

            Spacer()

            Text("\(model.project.slideCount) \(model.project.slideCount == 1 ? "slide" : "slides")")
                .font(.subheadline.monospacedDigit())
                .accessibilityIdentifier("slideCountLabel")
            Stepper(
                "Slides",
                onIncrement: { model.setSlideCount(model.project.slideCount + 1) },
                onDecrement: { model.setSlideCount(model.project.slideCount - 1) }
            )
            .labelsHidden()
            .accessibilityIdentifier("slideStepper")
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Main tools

    private var mainTools: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 6) {
                ToolButton(title: "Photos", symbol: "photo.on.rectangle") {
                    photoTargetID = nil
                    isPickingPhotos = true
                }
                ToolButton(title: "Text", symbol: "textformat") {
                    model.addText()
                    showingTextEditor = true
                }
                ToolButton(title: "Layouts", symbol: "rectangle.split.3x1") {
                    showingLayouts = true
                }
                ToolButton(title: "Background", symbol: "paintpalette") {
                    showingBackground = true
                }
                Menu {
                    Button { model.addEmptyPhotoFrame() } label: { Label("Photo Frame", systemImage: "photo") }
                    Button { model.addShape(.rectangle) } label: { Label("Rectangle", systemImage: "rectangle.fill") }
                    Button { model.addShape(.rounded) } label: { Label("Rounded", systemImage: "app.fill") }
                    Button { model.addShape(.ellipse) } label: { Label("Circle", systemImage: "circle.fill") }
                } label: {
                    ToolLabel(title: "Shapes", symbol: "square.on.circle")
                }
                .accessibilityIdentifier("tool-Shapes")
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 10)
        }
    }
}

struct ToolButton: View {
    let title: String
    let symbol: String
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            ToolLabel(title: title, symbol: symbol)
        }
        .buttonStyle(.plain)
        .accessibilityIdentifier("tool-\(title)")
    }
}

struct ToolLabel: View {
    let title: String
    let symbol: String

    var body: some View {
        VStack(spacing: 6) {
            Image(systemName: symbol)
                .font(.title2)
                .frame(height: 28)
            Text(title)
                .font(.caption)
        }
        .frame(width: 76, height: 70)
        .background(Color(.systemBackground), in: RoundedRectangle(cornerRadius: 12))
        .contentShape(Rectangle())
    }
}

// MARK: - Canvas

/// The scrollable strip with slide guides and touch handling.
struct EditorCanvas: View {
    @ObservedObject var model: EditorModel
    /// Called when an empty photo frame is tapped.
    let onPickPhoto: (UUID) -> Void

    private let horizontalPadding: CGFloat = 24

    var body: some View {
        GeometryReader { geometry in
            let unit = canvasUnit(for: geometry.size)
            ScrollView(.horizontal, showsIndicators: false) {
                ZStack(alignment: .topLeading) {
                    CanvasRenderView(project: model.project, unit: unit, imageProvider: model.imageProvider)
                        .shadow(color: .black.opacity(0.15), radius: 8, y: 2)
                        .onTapGesture { model.selectedID = nil }
                        .accessibilityIdentifier("canvas")
                    SlideGuides(project: model.project, unit: unit, guideX: model.guideX, guideY: model.guideY)
                        .allowsHitTesting(false)
                    interactionLayer(unit: unit)
                    resizeHandles(unit: unit)
                }
                .frame(width: model.project.canvasSize.width * unit,
                       height: model.project.canvasSize.height * unit)
                .coordinateSpace(name: "canvas")
                .background(
                    GeometryReader { inner in
                        Color.clear.preference(
                            key: CanvasOffsetKey.self,
                            value: inner.frame(in: .named("editorScroll")).minX
                        )
                    }
                )
                .padding(.horizontal, horizontalPadding)
                .padding(.vertical, 20)
                .frame(minHeight: geometry.size.height)
            }
            .coordinateSpace(name: "editorScroll")
            .onPreferenceChange(CanvasOffsetKey.self) { minX in
                let visibleCenter = Double((geometry.size.width / 2 - minX) / unit)
                let slide = model.project.slideIndex(atX: visibleCenter)
                if slide != model.visibleSlide { model.visibleSlide = slide }
            }
            .simultaneousGesture(
                MagnifyGesture()
                    .simultaneously(with: RotateGesture())
                    .onChanged { value in
                        model.transformChanged(
                            scale: value.first?.magnification ?? 1,
                            rotation: value.second?.rotation.radians ?? 0
                        )
                    }
                    .onEnded { _ in model.transformEnded() },
                including: model.selectedID == nil ? .subviews : .all
            )
        }
        .background(Color(.systemGroupedBackground))
    }

    private func canvasUnit(for size: CGSize) -> CGFloat {
        let height = max(size.height - 40, 100)
        let byHeight = height / CGFloat(model.project.heightRatio)
        let byWidth = max(size.width - 2 * horizontalPadding - 40, 100)
        return max(min(byHeight, byWidth), 60)
    }

    private func interactionLayer(unit: CGFloat) -> some View {
        ForEach(model.project.elements) { element in
            let isSelected = element.id == model.selectedID
            Color.clear
                .contentShape(Rectangle())
                .frame(width: element.size.width * unit, height: element.size.height * unit)
                .overlay {
                    if isSelected {
                        SelectionFrame()
                    }
                }
                .rotationEffect(.radians(element.rotation))
                .onTapGesture {
                    if isSelected && element.isPhotoPlaceholder {
                        onPickPhoto(element.id)
                    } else if element.isPhotoPlaceholder {
                        model.selectedID = element.id
                        onPickPhoto(element.id)
                    } else if isSelected {
                        // Tapping the selection again lets go of it, so a photo that fills the
                        // slide doesn't keep the canvas from scrolling.
                        model.selectedID = nil
                    } else {
                        model.selectedID = element.id
                    }
                }
                .highPriorityGesture(
                    DragGesture(minimumDistance: 2, coordinateSpace: .named("canvas"))
                        .onChanged { value in
                            model.dragChanged(id: element.id, translation: value.translation, unit: unit)
                        }
                        .onEnded { _ in model.dragEnded() },
                    including: isSelected ? .all : .subviews
                )
                .accessibilityElement()
                .accessibilityLabel(accessibilityLabel(for: element))
                .accessibilityAddTraits(.isButton)
                .accessibilityAddTraits(isSelected ? .isSelected : [])
                .position(x: element.center.x * unit, y: element.center.y * unit)
                // The selected element gets touches first, even where another one overlaps it.
                .zIndex(isSelected ? 1 : 0)
        }
    }

    /// Corner handles for the selected item. Dragging one with a single finger resizes it while
    /// the opposite corner stays put. They sit above every element so they always get the touch.
    @ViewBuilder
    private func resizeHandles(unit: CGFloat) -> some View {
        if let element = model.selectedElement {
            // On a small element four finger-sized handles would cover it and it could no longer
            // be dragged, so it gets one handle, pushed out past its corner.
            let isSmall = min(element.size.width, element.size.height) * unit < 72
            let corners: [ResizeCorner] = isSmall ? [.bottomTrailing] : ResizeCorner.allCases
            let push: CGFloat = isSmall ? 16 : 0
            ForEach(corners, id: \.self) { corner in
                let half = CGSize(width: element.size.width * unit / 2 + push, height: element.size.height * unit / 2 + push)
                let local = CGPoint(x: corner.signX * half.width, y: corner.signY * half.height)
                let cosR = CGFloat(cos(element.rotation)), sinR = CGFloat(sin(element.rotation))
                ResizeHandle()
                    .highPriorityGesture(
                        DragGesture(minimumDistance: 1, coordinateSpace: .named("canvas"))
                            .onChanged { value in
                                model.resizeChanged(id: element.id, corner: corner,
                                                    translation: value.translation, unit: unit)
                            }
                            .onEnded { _ in model.resizeEnded() }
                    )
                    .accessibilityIdentifier("resizeHandle-\(String(describing: corner))")
                    .accessibilityLabel("Resize")
                    .position(
                        x: element.center.x * unit + local.x * cosR - local.y * sinR,
                        y: element.center.y * unit + local.x * sinR + local.y * cosR
                    )
                    .zIndex(2) // above the lifted selected element
            }
        }
    }

    private func accessibilityLabel(for element: CanvasElement) -> String {
        switch element.content {
        case let .photo(photo): return photo.imageID == nil ? "Empty photo frame" : "Photo"
        case let .text(text): return "Text: \(text.text)"
        case .shape: return "Shape"
        }
    }
}

private struct CanvasOffsetKey: PreferenceKey {
    static var defaultValue: CGFloat = 0
    static func reduce(value: inout CGFloat, nextValue: () -> CGFloat) {
        value = nextValue()
    }
}

struct SelectionFrame: View {
    var body: some View {
        Rectangle()
            .strokeBorder(Color.accentColor, lineWidth: 2)
    }
}

/// A corner dot with a finger-sized touch area around it.
struct ResizeHandle: View {
    var body: some View {
        Circle()
            .fill(Color.white)
            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2.5))
            .frame(width: 18, height: 18)
            .shadow(color: .black.opacity(0.25), radius: 2, y: 1)
            .frame(width: 44, height: 44)
            .contentShape(Rectangle())
    }
}

/// Dashed seams between slides, slide numbers and magnetic guide lines.
struct SlideGuides: View {
    let project: Project
    let unit: CGFloat
    let guideX: Double?
    let guideY: Double?

    var body: some View {
        let width = project.canvasSize.width * unit
        let height = project.canvasSize.height * unit
        ZStack(alignment: .topLeading) {
            Path { path in
                for seam in 1..<max(project.slideCount, 1) {
                    let x = CGFloat(seam) * unit
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: height))
                }
            }
            .stroke(Color.white.opacity(0.9), style: StrokeStyle(lineWidth: 1, dash: [5, 5]))
            .shadow(color: .black.opacity(0.5), radius: 0.5)

            ForEach(0..<project.slideCount, id: \.self) { index in
                Text("\(index + 1)")
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.black.opacity(0.35), in: Capsule())
                    .position(x: (CGFloat(index) + 0.5) * unit, y: 12)
            }

            if let guideX {
                Path { path in
                    path.move(to: CGPoint(x: CGFloat(guideX) * unit, y: 0))
                    path.addLine(to: CGPoint(x: CGFloat(guideX) * unit, y: height))
                }
                .stroke(Color.pink, lineWidth: 1)
            }
            if let guideY {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: CGFloat(guideY) * unit))
                    path.addLine(to: CGPoint(x: width, y: CGFloat(guideY) * unit))
                }
                .stroke(Color.pink, lineWidth: 1)
            }
        }
        .frame(width: width, height: height)
    }
}
