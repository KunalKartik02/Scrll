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

    /// Whether the layout goes on every slide or on a run of slides.
    @State private var wholeCarousel = true
    /// First and last slide of the run, 1-based as shown to the user.
    @State private var firstSlide = 1
    @State private var lastSlide = 1

    private let columns = [GridItem(.adaptive(minimum: 150), spacing: 16)]

    private var slideCount: Int { model.project.slideCount }

    private var targetSlides: Range<Int> {
        guard !wholeCarousel else { return 0..<slideCount }
        let first = min(firstSlide, lastSlide)
        let last = max(firstSlide, lastSlide)
        return LayoutTemplate.clamped((first - 1)..<last, slideCount: slideCount)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if slideCount > 1 {
                        rangePicker
                    }
                    Text(wholeCarousel || slideCount == 1
                         ? "Photos already on the canvas move into the new layout. Text and shapes stay where they are."
                         : "Only slides \(targetSlides.lowerBound + 1)–\(targetSlides.upperBound) change. Their photos move into the new layout; other slides stay as they are.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal)
                LazyVGrid(columns: columns, spacing: 18) {
                    ForEach(LayoutTemplate.allCases) { layout in
                        Button {
                            model.apply(layout, slides: targetSlides)
                            dismiss()
                        } label: {
                            VStack(spacing: 6) {
                                LayoutPreview(
                                    layout: layout,
                                    slideCount: targetSlides.count,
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
            .onAppear {
                // Default the run to the three slides around the one in view.
                let visible = min(model.visibleSlide, slideCount - 1)
                firstSlide = visible + 1
                lastSlide = min(visible + 3, slideCount)
            }
        }
    }

    private var rangePicker: some View {
        VStack(alignment: .leading, spacing: 8) {
            Picker("Apply to", selection: $wholeCarousel) {
                Text("All slides").tag(true)
                Text("Some slides").tag(false)
            }
            .pickerStyle(.segmented)
            .accessibilityIdentifier("layoutScope")

            if !wholeCarousel {
                Stepper(value: $firstSlide, in: 1...slideCount) {
                    Text("From slide \(firstSlide)")
                }
                .accessibilityIdentifier("layoutFromSlide")
                .onChange(of: firstSlide) { _, value in
                    if lastSlide < value { lastSlide = value }
                }
                Stepper(value: $lastSlide, in: 1...slideCount) {
                    Text("To slide \(lastSlide)")
                }
                .accessibilityIdentifier("layoutToSlide")
                .onChange(of: lastSlide) { _, value in
                    if firstSlide > value { firstSlide = value }
                }
            }
        }
        .padding(.top, 8)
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
            for slot in layout.slots(slideCount: slideCount, heightRatio: heightRatio) {
                let rect = map(slot.rect)
                let turn = CGAffineTransform(translationX: rect.midX, y: rect.midY)
                    .rotated(by: slot.rotation)
                    .translatedBy(x: -rect.midX, y: -rect.midY)
                let shape = Path(roundedRect: rect, cornerRadius: 2).applying(turn)
                if slot.shadow > 0 {
                    context.fill(shape.offsetBy(dx: 0, dy: 1.5), with: .color(.black.opacity(0.25)))
                }
                if slot.border > 0 {
                    // Bordered prints: white card with the photo inset.
                    context.fill(shape, with: .color(.white))
                    let inset = rect.insetBy(dx: 2, dy: 2)
                    context.fill(Path(roundedRect: inset, cornerRadius: 1).applying(turn),
                                 with: .color(.accentColor.opacity(0.85)))
                } else {
                    context.fill(shape, with: .color(.accentColor.opacity(slot.shadow > 0 ? 0.85 : 0.7)))
                    if slot.shadow > 0 {
                        context.stroke(shape, with: .color(.white.opacity(0.8)), lineWidth: 0.75)
                    }
                }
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
