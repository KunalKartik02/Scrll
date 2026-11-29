import SwiftUI

struct NewProjectSheet: View {
    let onCreate: (CanvasFormat, Int, LayoutTemplate?) -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var format: CanvasFormat = .portrait
    @State private var slides = 3
    @State private var layout: LayoutTemplate? = .seamless

    var body: some View {
        NavigationStack {
            Form {
                Section("Slide shape") {
                    Picker("Format", selection: $format) {
                        ForEach(CanvasFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .pickerStyle(.inline)
                    .labelsHidden()
                }

                Section {
                    Stepper(value: $slides, in: 1...Project.maxSlides) {
                        Text("\(slides) \(slides == 1 ? "slide" : "slides")")
                            .monospacedDigit()
                    }
                    .accessibilityIdentifier("newProjectSlidesStepper")
                } header: {
                    Text("Slides")
                } footer: {
                    Text("Instagram carousels hold up to \(Project.maxSlides) slides. You can change this later.")
                }

                Section("Start with") {
                    Picker("Layout", selection: $layout) {
                        Text("Blank canvas").tag(LayoutTemplate?.none)
                        ForEach(LayoutTemplate.allCases) { template in
                            Text(template.title).tag(LayoutTemplate?.some(template))
                        }
                    }
                    if let layout {
                        LayoutPreview(layout: layout, slideCount: slides, heightRatio: format.heightRatio)
                            .frame(height: 90)
                    }
                }
            }
            .navigationTitle("New Carousel")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Create") { onCreate(format, slides, layout) }
                        .fontWeight(.semibold)
                        .accessibilityIdentifier("createProjectButton")
                }
            }
        }
    }
}
