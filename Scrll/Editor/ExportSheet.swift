import Photos
import SwiftUI

struct ExportSheet: View {
    let project: Project
    /// Display-size photos, for the small previews.
    let previewImageProvider: (String) -> UIImage?
    /// Makes a full-resolution photo loader for one export.
    let makeExportImageLoader: () -> ExportImageLoader

    @Environment(\.dismiss) private var dismiss
    @State private var highResolution = false
    @State private var previews: [Int: UIImage] = [:]
    @State private var progress: (done: Int, total: Int, action: ExportAction)?
    @State private var exportTask: Task<Void, Never>?
    @State private var status: String?
    @State private var share: ShareItems?
    @State private var shareFolder: URL?
    @State private var errorAlert: String?

    enum ExportAction {
        case saving, sharing

        func title(_ done: Int, _ total: Int) -> String {
            let current = min(done + 1, total)
            switch self {
            case .saving: return "Saving slide \(current) of \(total)…"
            case .sharing: return "Preparing slide \(current) of \(total)…"
            }
        }
    }

    private var isExporting: Bool { progress != nil }
    private var slideCount: Int { project.slideCount }

    var body: some View {
        NavigationStack {
            VStack(spacing: 16) {
                preview
                Toggle("High resolution (2160 px wide)", isOn: $highResolution)
                    .padding(.horizontal)
                    .disabled(isExporting)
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
                    if let progress {
                        VStack(spacing: 6) {
                            ProgressView(value: Double(progress.done), total: Double(max(progress.total, 1)))
                            HStack {
                                Text(progress.action.title(progress.done, progress.total))
                                    .font(.footnote.monospacedDigit())
                                    .foregroundStyle(.secondary)
                                Spacer()
                                Button("Cancel", role: .cancel) { exportTask?.cancel() }
                                    .font(.footnote)
                            }
                        }
                        .accessibilityElement(children: .combine)
                        .accessibilityIdentifier("exportProgress")
                    }

                    Button {
                        start(.saving)
                    } label: {
                        Label("Save \(slideCount) Slides to Photos", systemImage: "square.and.arrow.down")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.borderedProminent)
                    .controlSize(.large)
                    .accessibilityIdentifier("saveToPhotosButton")

                    Button {
                        start(.sharing)
                    } label: {
                        Label("Share…", systemImage: "square.and.arrow.up")
                            .frame(maxWidth: .infinity)
                            .padding(.vertical, 4)
                    }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
                    .accessibilityIdentifier("shareButton")
                }
                .disabled(isExporting)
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
            .task { await renderPreviews() }
            .onDisappear {
                exportTask?.cancel()
                removeShareFiles()
            }
            .sheet(item: $share, onDismiss: removeShareFiles) { item in
                ShareSheet(items: item.items)
            }
            .alert("Couldn't Export", isPresented: Binding(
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
            LazyHStack(spacing: 10) {
                ForEach(0..<slideCount, id: \.self) { index in
                    VStack(spacing: 4) {
                        Group {
                            if let image = previews[index] {
                                Image(uiImage: image)
                                    .resizable()
                                    .scaledToFit()
                            } else {
                                Color(.secondarySystemBackground)
                                    .aspectRatio(project.format.pixelSize.width / project.format.pixelSize.height,
                                                 contentMode: .fit)
                                    .overlay { ProgressView() }
                            }
                        }
                        .frame(height: 200)
                        .clipShape(RoundedRectangle(cornerRadius: 6))
                        .shadow(color: .black.opacity(0.15), radius: 4, y: 1)
                        Text("\(index + 1)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Slide \(index + 1)")
                    .accessibilityIdentifier(previews[index] == nil ? "exportSlidePending-\(index)" : "exportSlide-\(index)")
                }
            }
            .padding(.horizontal)
        }
        .frame(height: 230)
    }

    /// Small previews, one slide at a time so the sheet stays responsive.
    private func renderPreviews() async {
        // About 400 px tall: sharp at 200 points on a 2x screen.
        let multiplier = 400 / project.format.pixelSize.height
        for index in 0..<slideCount where previews[index] == nil {
            await Task.yield()
            guard !Task.isCancelled else { return }
            previews[index] = SlideRenderer.renderSlide(
                index, of: project, widthMultiplier: multiplier, imageProvider: previewImageProvider
            )
        }
    }

    private func start(_ action: ExportAction) {
        guard exportTask == nil else { return }
        status = nil
        removeShareFiles()
        exportTask = Task {
            defer {
                progress = nil
                exportTask = nil
            }
            do {
                switch action {
                case .saving: try await saveToPhotos()
                case .sharing: try await prepareShare()
                }
            } catch is CancellationError {
                status = nil
            } catch {
                status = nil
                errorAlert = error.localizedDescription
            }
        }
    }

    private func makeExporter(folder: URL) -> SlideExporter {
        SlideExporter(
            project: project,
            widthMultiplier: highResolution ? 2 : 1,
            loader: makeExportImageLoader(),
            folder: folder
        )
    }

    private static func makeExportFolder() -> URL {
        FileManager.default.temporaryDirectory
            .appendingPathComponent("Export-\(UUID().uuidString)", isDirectory: true)
    }

    private func saveToPhotos() async throws {
        try await PhotoSaver.requestAccess()
        let folder = Self.makeExportFolder()
        defer { try? FileManager.default.removeItem(at: folder) }
        let total = slideCount
        progress = (0, total, .saving)
        let start = Date()
        var saved = 0
        do {
            try await makeExporter(folder: folder).export(
                progress: { progress = ($0, total, .saving) },
                handle: { index, url in
                    // Each slide goes to Photos as soon as it is rendered, then its file is removed.
                    try await PhotoSaver.save(fileURL: url, creationDate: start.addingTimeInterval(TimeInterval(index)))
                    try? FileManager.default.removeItem(at: url)
                    saved += 1
                }
            )
        } catch {
            guard saved > 0, !(error is CancellationError) else { throw error }
            throw PhotoSaver.SaveError.partial(saved: saved, total: total, underlying: error)
        }
        status = "Saved \(saved) \(saved == 1 ? "slide" : "slides") to Photos."
    }

    private func prepareShare() async throws {
        let folder = Self.makeExportFolder()
        shareFolder = folder
        let total = slideCount
        progress = (0, total, .sharing)
        let urls = try await makeExporter(folder: folder).export(progress: { progress = ($0, total, .sharing) })
        // Files on disk, not images in memory: the share sheet reads them as needed.
        share = ShareItems(items: urls)
    }

    private func removeShareFiles() {
        guard share == nil, let folder = shareFolder else { return }
        try? FileManager.default.removeItem(at: folder)
        shareFolder = nil
    }
}

enum PhotoSaver {
    enum SaveError: LocalizedError {
        case notAllowed
        case partial(saved: Int, total: Int, underlying: Error)

        var errorDescription: String? {
            switch self {
            case .notAllowed:
                return "Allow Panelo to add photos in Settings → Panelo → Photos, then try again."
            case let .partial(saved, total, underlying):
                return "Saved \(saved) of \(total) slides to Photos. \(underlying.localizedDescription)"
            }
        }
    }

    static func requestAccess() async throws {
        let status = await PHPhotoLibrary.requestAuthorization(for: .addOnly)
        guard status == .authorized || status == .limited else { throw SaveError.notAllowed }
    }

    /// Adds one image file to Photos. Slides get creation dates one second apart so photo
    /// pickers (including Instagram's) list them in slide order.
    static func save(fileURL: URL, creationDate: Date) async throws {
        try await PHPhotoLibrary.shared().performChanges {
            let request = PHAssetCreationRequest.forAsset()
            request.addResource(with: .photo, fileURL: fileURL, options: nil)
            request.creationDate = creationDate
        }
    }
}
