import SwiftUI

struct TextEditSheet: View {
    @ObservedObject var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        NavigationStack {
            TextField("Type something", text: $text, axis: .vertical)
                .font(.title2)
                .lineLimit(1...8)
                .focused($focused)
                .padding()
                .accessibilityIdentifier("textEditorField")
                .frame(maxHeight: .infinity, alignment: .top)
                .navigationTitle("Text")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") {
                            save()
                            dismiss()
                        }
                        .accessibilityIdentifier("textDoneButton")
                    }
                }
        }
        .presentationDetents([.medium])
        .onAppear {
            if case let .text(content)? = model.selectedElement?.content {
                // Start empty for brand-new text so typing replaces the placeholder.
                text = content.text == "Your text" ? "" : content.text
            }
            focused = true
        }
    }

    private func save() {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        model.updateSelected { element in
            if case var .text(content) = element.content {
                content.text = trimmed
                element.content = .text(content)
            }
        }
    }
}

struct LayoutPickerSheet: View {
    @ObservedObject var model: EditorModel
    @Environment(\.dismiss) private var dismiss

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    var body: some View {
        NavigationStack {
            ScrollView {
                Text("Photos already on the canvas move into the new layout. Text and shapes stay where they are.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal)
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(LayoutTemplate.allCases) { layout in
                        Button {
                            model.apply(layout)
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                LayoutPreview(
                                    layout: layout,
                                    slideCount: model.project.slideCount,
                                    heightRatio: model.project.heightRatio
                                )
                                .frame(height: 70)
                                Text(layout.title)
                                    .font(.subheadline)
                                    .foregroundStyle(.primary)
                            }
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("layout-\(layout.rawValue)")
                    }
                }
                .padding()
            }
            .navigationTitle("Layouts")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
    }
}

struct LayoutPreview: View {
    let layout: LayoutTemplate
    let slideCount: Int
    let heightRatio: Double

    var body: some View {
        Canvas { context, size in
            let total = CGSize(width: Double(slideCount), height: heightRatio)
            let scale = min(size.width / total.width, size.height / total.height)
            let origin = CGPoint(
                x: (size.width - total.width * scale) / 2,
                y: (size.height - total.height * scale) / 2
            )
            func map(_ rect: CGRect) -> CGRect {
                CGRect(x: origin.x + rect.minX * scale, y: origin.y + rect.minY * scale,
                       width: rect.width * scale, height: rect.height * scale)
            }
            context.fill(Path(map(CGRect(origin: .zero, size: total))), with: .color(Color(.systemGray5)))
            for frame in layout.frames(slideCount: slideCount, heightRatio: heightRatio) {
                context.fill(Path(roundedRect: map(frame), cornerRadius: 2), with: .color(.accentColor.opacity(0.7)))
            }
            for seam in 1..<max(slideCount, 1) {
                var path = Path()
                let x = origin.x + CGFloat(seam) * scale
                path.move(to: CGPoint(x: x, y: origin.y))
                path.addLine(to: CGPoint(x: x, y: origin.y + total.height * scale))
                context.stroke(path, with: .color(.white), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
            }
        }
        .accessibilityHidden(true)
    }
}

struct BackgroundPickerSheet: View {
    @ObservedObject var model: EditorModel
    @Environment(\.dismiss) private var dismiss
    @State private var customColor: Color = .white
    @State private var gradientStart: Color = .orange
    @State private var gradientEnd: Color = .pink

    private let columns = [GridItem(.adaptive(minimum: 56), spacing: 12)]

    var body: some View {
        NavigationStack {
            Form {
                Section("Presets") {
                    LazyVGrid(columns: columns, spacing: 12) {
                        ForEach(Array(BackgroundPresets.all.enumerated()), id: \.offset) { index, fill in
                            Button {
                                model.setBackground(fill)
                            } label: {
                                FillView(fill: fill)
                                    .frame(width: 52, height: 52)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                                    .overlay {
                                        RoundedRectangle(cornerRadius: 10)
                                            .stroke(model.project.background == fill ? Color.accentColor : Color.secondary.opacity(0.3),
                                                    lineWidth: model.project.background == fill ? 3 : 1)
                                    }
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("Background \(index + 1)")
                            .accessibilityIdentifier("background-\(index)")
                        }
                    }
                    .padding(.vertical, 6)
                }
                Section("Custom") {
                    ColorPicker("Solid colour", selection: $customColor, supportsOpacity: false)
                    Button("Use Solid Colour") {
                        model.setBackground(.solid(RGBAColor(customColor)))
                    }
                    ColorPicker("Gradient start", selection: $gradientStart, supportsOpacity: false)
                    ColorPicker("Gradient end", selection: $gradientEnd, supportsOpacity: false)
                    Button("Use Gradient") {
                        model.setBackground(.linear(RGBAColor(gradientStart), RGBAColor(gradientEnd), angle: 0))
                    }
                }
                Section {
                    Text("Gradients run across the whole carousel, so they flow from one slide into the next.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
            }
            .navigationTitle("Background")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
    }
}
