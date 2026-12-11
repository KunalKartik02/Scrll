import UIKit
import UniformTypeIdentifiers

/// Exports a project one slide at a time: the photos a slide needs are decoded off the main actor,
/// the slide is rendered, encoded to a JPEG file off the main actor and handed on, and only then
/// is the next slide started. At most one full-size slide is in memory at once.
@MainActor
struct SlideExporter {
    let project: Project
    var widthMultiplier: CGFloat = 1
    let loader: ExportImageLoader
    /// Where the slide files go; created if needed.
    let folder: URL
    var jpegQuality: Double = 0.95

    enum ExportError: LocalizedError {
        case renderFailed(Int)

        var errorDescription: String? {
            switch self {
            case let .renderFailed(index): return "Slide \(index + 1) couldn't be rendered."
            }
        }
    }

    /// File name for a slide; zero-padded so the files sort in slide order.
    static func fileName(for index: Int) -> String {
        String(format: "Slide-%02d.jpg", index + 1)
    }

    /// Photos drawn on `slide`, to decode before rendering it.
    static func imageIDs(onSlide slide: Int, of project: Project) -> [String] {
        var ids: [String] = []
        for element in SlideRenderer.elements(touching: slide, of: project) {
            guard case let .photo(photo) = element.content, let id = photo.imageID, !ids.contains(id) else { continue }
            ids.append(id)
        }
        return ids
    }

    /// Renders every slide in order. `handle` gets each finished file before the next slide is
    /// rendered; `progress` gets the number of slides done. Returns the files in slide order.
    @discardableResult
    func export(
        progress: (Int) -> Void = { _ in },
        handle: (Int, URL) async throws -> Void = { _, _ in }
    ) async throws -> [URL] {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        var urls: [URL] = []
        for index in 0..<project.slideCount {
            try Task.checkCancellation()
            let url = try await exportSlide(index)
            try await handle(index, url)
            urls.append(url)
            progress(index + 1)
            // Let the progress view draw before the next slide.
            await Task.yield()
        }
        return urls
    }

    func exportSlide(_ index: Int) async throws -> URL {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        await loader.preload(Self.imageIDs(onSlide: index, of: project))
        let url = folder.appendingPathComponent(Self.fileName(for: index))
        // Rendering needs the main actor; scope the image so it is freed once encoded.
        guard let cgImage = SlideRenderer.renderSlide(
            index, of: project, widthMultiplier: widthMultiplier, imageProvider: loader.provider
        )?.cgImage else {
            throw ExportError.renderFailed(index)
        }
        let image = SendableImage(cgImage: cgImage)
        let quality = jpegQuality
        try await Task.detached(priority: .userInitiated) {
            try ImageStore.write(image.cgImage, to: url, type: .jpeg, quality: quality)
        }.value
        return url
    }
}

/// CGImage is immutable, so passing one to a background task is safe.
private struct SendableImage: @unchecked Sendable {
    let cgImage: CGImage
}
