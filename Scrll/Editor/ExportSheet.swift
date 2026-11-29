import Photos
import SwiftUI

struct ExportSheet: View {
    let project: Project
    let imageProvider: (String) -> UIImage?

    @Environment(\.dismiss) private var dismiss
    @State private var highResolution = false
    @State private var slides: [UIImage] = []
    @State private var isRendering = true
    @State private var isSaving = false
    @State private var status: String?
    @State private var share: ShareItems?
    @State private var errorAlert: String?

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                preview
                Toggle("High resolution (2160 px wide)", isOn: $highResolution)
                    .padding(.horizontal)
                    .disabled(isRendering || isSaving)
                Text("Instagram shows 1080 px. High resolution keeps more detail for printing or other apps.")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal)

                if let status {
                    Label(status, systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                        .accessibilityIdentifier("exportStatus")
                }

                Spacer()

                VStack(spacing: 10) {
                    Button {
                        Task { await saveToPhotos() }
                    } label: {
                        Group {
                            if isSaving {
                                ProgressView()
                            } else {
                                Label("Save \(slides.count) Slides to Photos", systemImage: "square.and.arrow.down")
                            }
                        }
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("saveToPhotosButton")

                    Button {
                        share = ShareItems(items: slides)
                    } label: {
                        Label("Share…", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                }
                .disabled(isRendering || isSaving || slides.isEmpty)
                .padding(.horizontal)

                Text("Slides are saved in order, so they appear in the right sequence when you pick them in Instagram.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal)
            }
            .padding(.vertical)
            .navigationTitle("Export")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
            .task(id: highResolution) { await render() }
            .sheet(item: $share) { item in
                ShareSheet(items: item.items)
            }
            .alert("Couldn't Save", isPresented: Binding(
                get: { errorAlert != nil },
                set: { if !$0 { errorAlert = nil } }
            )) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(errorAlert ?? "")
            }
        }
    }

    private var preview: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 10) {
                if isRendering {
                    ProgressView("Rendering…")
                        .frame(height: 220)
                        .frame(maxWidth: .infinity)
                } else {
                    ForEach(Array(slides.enumerated()), id: \.offset) { index, image in
                        VStack(spacing: 4) {
                            Image(uiImage: image)
                                .resizable()
                                .scaledToFit()
                                .frame(height: 200)
                                .clipShape(RoundedRectangle(cornerRadius: 6))
                                .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
                            Text("\(index + 1)")
                                .font(.caption.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                        .accessibilityElement(children: .ignore)
                        .accessibilityLabel("Slide \(index + 1)")
                        .accessibilityIdentifier("exportSlide-\(index)")
                    }
                }
            }
            .padding(.horizontal)
        }
        .frame(height: 230)
    }

    private func render() async {
        isRendering = true
        status = nil
        // Let the progress indicator appear before the synchronous render.
        await Task.yield()
        slides = SlideRenderer.renderSlides(
            project,
            widthMultiplier: highResolution ? 2 : 1,
            imageProvider: imageProvider
        )
        isRendering = false
    }

    private func saveToPhotos() async {
        isSaving = true
        defer { isSaving = false }
        do {
            try await PhotoSaver.save(slides)
            status = "Saved \(slides.count) \(slides.count == 1 ? "slide" : "slides") to Photos."
        } catch {
            status = nil
            errorAlert = error.localizedDescription
        }
    }
}

enum PhotoSaver {
    enum SaveError: LocalizedError {
        case notAllowed

        var errorDescription: String? {
            "Allow Panelo to add photos in Settings → Panelo → Photos, then try again."
        }
    }

    /// Saves images in order. Each gets a creation date one second after the previous one so
    /// photo pickers (including Instagram's) list them in slide order.
    static func save(_ images: [UIImage]) async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.notAllowed }
        let start = Date()
        try await PHPhotoLibrary.shared().performChanges {
            for (index, image) in images.enumerated() {
                let request = PHAssetChangeRequest.creationRequestForAsset(from: image)
                request.creationDate = start.addingTimeInterval(TimeInterval(index))
            }
        }
    }
}
