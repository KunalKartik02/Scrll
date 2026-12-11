import SwiftUI

/// Controls for the selected element, shown under the canvas.
struct ElementInspector: View {
    @ObservedObject var model: EditorModel
    let element: CanvasElement
    let onReplacePhoto: () -> Void
    let onEditText: () -> Void

    var body: some View {
        VStack(spacing: 10) {
            actionRow
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 16) {
                    switch element.content {
                    case let .photo(photo):
                        photoControls(photo)
                    case let .text(text):
                        textControls(text)
                    case let .shape(shape):
                        shapeControls(shape)
                    }
                    opacityControl
                }
                .padding(.horizontal, 16)
            }
        }
        .padding(.vertical, 10)
    }

    private var actionRow: some View {
        HStack(spacing: 18) {
            iconButton("Delete", "trash", role: .destructive) { model.deleteSelected() }
            iconButton("Duplicate", "plus.square.on.square") { model.duplicateSelected() }
            iconButton("Bring Forward", "square.2.layers.3d.top.filled") { model.moveSelected(.forward) }
            iconButton("Send Backward", "square.2.layers.3d.bottom.filled") { model.moveSelected(.backward) }
            iconButton("Fill Slide", "arrow.up.left.and.arrow.down.right") { model.fillSlideWithSelected() }
            Spacer()
            Button("Done") { model.selectedID = nil }
                .fontWeight(.semibold)
                .accessibilityIdentifier("deselectButton")
        }
        .padding(.horizontal, 16)
    }

    private func iconButton(
        _ label: String,
        _ symbol: String,
        role: ButtonRole? = nil,
        action: @escaping () -> Void
    ) -> some View {
        Button(role: role, action: action) {
            Image(systemName: symbol)
                .font(.title3)
        }
        .accessibilityLabel(label)
    }

    // MARK: Photo

    @ViewBuilder
    private func photoControls(_ photo: PhotoContent) -> some View {
        Button(photo.imageID == nil ? "Add Photo" : "Replace", action: onReplacePhoto)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("replacePhotoButton")
        LabeledSlider(
            title: "Corners",
            value: photo.cornerFraction,
            range: 0...0.5,
            model: model
        ) { element, value in
            if case var .photo(current) = element.content {
                current.cornerFraction = value
                element.content = .photo(current)
            }
        }
        LabeledSlider(title: "Border", value: photo.border, range: 0...0.08, model: model) { element, value in
            if case var .photo(current) = element.content {
                current.border = value
                element.content = .photo(current)
            }
        }
        LabeledSlider(title: "Shadow", value: photo.shadow, range: 0...1, model: model) { element, value in
            if case var .photo(current) = element.content {
                current.shadow = value
                element.content = .photo(current)
            }
        }
    }

    // MARK: Text

    @ViewBuilder
    private func textControls(_ text: TextContent) -> some View {
        Button("Edit", action: onEditText)
            .buttonStyle(.bordered)
            .accessibilityIdentifier("editTextButton")

        Menu {
            ForEach(FontChoice.allCases) { font in
                Button(font.displayName) {
                    updateText { $0.font = font }
                }
            }
        } label: {
            Text(text.font.displayName)
                .font(text.font.font(size: 15, bold: text.bold))
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(Color(.systemBackground), in: Capsule())
        }

        Toggle(isOn: Binding(
            get: { text.bold },
            set: { value in updateText { $0.bold = value } }
        )) {
            Image(systemName: "bold")
        }
        .toggleStyle(.button)
        .accessibilityLabel("Bold")

        Picker("Alignment", selection: Binding(
            get: { text.alignment },
            set: { value in updateText { $0.alignment = value } }
        )) {
            Image(systemName: "text.alignleft").tag(TextAlign.leading)
            Image(systemName: "text.aligncenter").tag(TextAlign.center)
            Image(systemName: "text.alignright").tag(TextAlign.trailing)
        }
        .pickerStyle(.segmented)
        .frame(width: 130)

        ColorPicker("Color", selection: Binding(
            get: { text.color.color },
            set: { color in continuousText("color") { $0.color = RGBAColor(color) } }
        ))
        .fixedSize()

        Toggle("Label", isOn: Binding(
            get: { text.background != nil },
            set: { on in
                updateText {
                    $0.background = on ? ($0.color == .white ? .black : .white) : nil
                }
            }
        ))
        .toggleStyle(.button)

        if let background = text.background {
            ColorPicker("Label Color", selection: Binding(
                get: { background.color },
                set: { color in continuousText("background") { $0.background = RGBAColor(color) } }
            ))
            .fixedSize()
        }
    }

    private func updateText(_ change: @escaping (inout TextContent) -> Void) {
        model.updateSelected { element in
            if case var .text(text) = element.content {
                change(&text)
                element.content = .text(text)
            }
        }
    }

    private func continuousText(_ property: String, _ change: @escaping (inout TextContent) -> Void) {
        model.continuousUpdateSelected(property) { element in
            if case var .text(text) = element.content {
                change(&text)
                element.content = .text(text)
            }
        }
    }

    // MARK: Shape

    @ViewBuilder
    private func shapeControls(_ shape: ShapeContent) -> some View {
        Picker("Shape", selection: Binding(
            get: { shape.kind },
            set: { kind in
                model.updateSelected { element in
                    if case var .shape(current) = element.content {
                        current.kind = kind
                        element.content = .shape(current)
                    }
                }
            }
        )) {
            Image(systemName: "rectangle.fill").tag(ShapeKind.rectangle)
            Image(systemName: "app.fill").tag(ShapeKind.rounded)
            Image(systemName: "circle.fill").tag(ShapeKind.ellipse)
        }
        .pickerStyle(.segmented)
        .frame(width: 130)

        ColorPicker("Color", selection: Binding(
            get: { shape.color.color },
            set: { color in
                model.continuousUpdateSelected("shapeColor") { element in
                    if case var .shape(current) = element.content {
                        current.color = RGBAColor(color)
                        element.content = .shape(current)
                    }
                }
            }
        ))
        .fixedSize()
    }

    // MARK: Opacity

    private var opacityControl: some View {
        LabeledSlider(title: "Opacity", value: element.opacity, range: 0.1...1, model: model) { element, value in
            element.opacity = value
        }
    }
}

/// A slider whose whole drag becomes a single undo step.
struct LabeledSlider: View {
    let title: String
    let value: Double
    let range: ClosedRange<Double>
    @ObservedObject var model: EditorModel
    let apply: (inout CanvasElement, Double) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.caption)
                .foregroundStyle(.secondary)
            Slider(
                value: Binding(
                    get: { value },
                    set: { newValue in
                        model.continuousUpdateSelected(title) { element in apply(&element, newValue) }
                    }
                ),
                in: range,
                onEditingChanged: { editing in
                    if !editing { model.endContinuousChange() }
                }
            )
            .frame(width: 140)
            .accessibilityLabel(title)
        }
    }
}
