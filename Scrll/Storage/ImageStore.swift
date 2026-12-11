import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Imports photos into a project folder and serves them from an in-memory cache.
///
/// Two sizes of each photo are used:
/// - the stored file, kept big enough for a 2x export of the widest canvas (see `importLongSide`);
/// - a display copy, capped at `displayMaxSide` / `displayMaxPixels`, used by the editor,
///   thumbnails and export previews and kept in a cost-limited cache.
/// Full-resolution images are only decoded during an export, one slide at a time, through
/// `fullResolutionProvider(folder:)`.
///
/// NSCache is thread-safe and every other member is immutable or pure, so the store can be
/// used from background tasks.
final class ImageStore: @unchecked Sendable {
    static let shared = ImageStore()

    // MARK: - Size limits

    /// Widest an image can ever be drawn: every slide of the largest canvas at a 2x export
    /// (20 × 2160 = 43,200 px).
    static let maxImportSide: CGFloat = CGFloat(Project.maxSlides) * 1080 * 2
    /// Tallest an image needs to be to cover the tallest slide format at a 2x export. A photo's
    /// short side never needs more than this, so ordinary photos stay at a sensible size.
    static let maxImportShortSide: CGFloat =
        (CanvasFormat.allCases.map(\.pixelSize.height).max() ?? 1920) * 2
    /// Pixel budget for a stored photo (48 MP ≈ 192 MB decoded), so one export-time decode stays
    /// bounded even for very long panoramas.
    static let maxImportPixels: CGFloat = 48_000_000

    /// Display copies stay within what the screen can show and a GPU texture can hold.
    static let displayMaxSide: CGFloat = 8192
    static let displayMaxPixels: CGFloat = 12_000_000

    /// Longest side to keep for a photo of `size` pixels: no upscaling, a short side no larger
    /// than the tallest slide, a long side no wider than the widest canvas, within the pixel budget.
    static func importLongSide(for size: CGSize) -> CGFloat {
        limitedLongSide(for: size, maxSide: maxImportSide, maxShortSide: maxImportShortSide,
                        maxPixels: maxImportPixels)
    }

    static func displayLongSide(for size: CGSize) -> CGFloat {
        limitedLongSide(for: size, maxSide: displayMaxSide, maxShortSide: .infinity,
                        maxPixels: displayMaxPixels)
    }

    private static func limitedLongSide(for size: CGSize, maxSide: CGFloat, maxShortSide: CGFloat,
                                        maxPixels: CGFloat) -> CGFloat {
        let long = max(size.width, size.height)
        let short = min(size.width, size.height)
        guard long > 0, short > 0 else { return 0 }
        let aspect = long / short
        let byShortSide = maxShortSide * aspect
        let byPixels = (maxPixels * aspect).squareRoot()
        return floor(min(long, maxSide, byShortSide, byPixels))
    }

    // MARK: - Cache

    private let cache = NSCache<NSString, UIImage>()
    private var memoryWarningObserver: NSObjectProtocol?

    /// Default cache budget: an eighth of the device's memory, between 64 and 384 MB.
    static var defaultCacheCostLimit: Int {
        let eighth = Int(clamping: ProcessInfo.processInfo.physicalMemory / 8)
        return min(max(eighth, 64 << 20), 384 << 20)
    }

    init(cacheCostLimit: Int = ImageStore.defaultCacheCostLimit) {
        cache.totalCostLimit = cacheCostLimit
        cache.countLimit = 80
        memoryWarningObserver = NotificationCenter.default.addObserver(
            forName: UIApplication.didReceiveMemoryWarningNotification, object: nil, queue: nil
        ) { [weak self] _ in
            self?.removeAllCachedImages()
        }
    }

    deinit {
        if let memoryWarningObserver { NotificationCenter.default.removeObserver(memoryWarningObserver) }
    }

    var cacheCostLimit: Int { cache.totalCostLimit }

    func removeAllCachedImages() {
        cache.removeAllObjects()
    }

    func isCached(_ url: URL) -> Bool {
        cache.object(forKey: url.path as NSString) != nil
    }

    /// Bytes a decoded image takes in memory.
    static func cost(of image: UIImage) -> Int {
        if let cgImage = image.cgImage { return cgImage.bytesPerRow * cgImage.height }
        return Int(image.size.width * image.scale * image.size.height * image.scale * 4)
    }

    private func store(_ image: UIImage, for url: URL) {
        cache.setObject(image, forKey: url.path as NSString, cost: Self.cost(of: image))
    }

    /// The display copy of a stored photo, decoded once and cached.
    func image(at url: URL) -> UIImage? {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = Self.loadDisplayImage(at: url) else { return nil }
        store(image, for: url)
        return image
    }

    static func loadDisplayImage(at url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let size = pixelSize(of: source) else { return nil }
        return thumbnail(from: source, maxSide: displayLongSide(for: size))
    }

    /// Decodes a stored photo at full size, without caching it.
    static func loadFullResolutionImage(at url: URL) -> UIImage? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, [kCGImageSourceShouldCache: false] as CFDictionary),
              let cgImage = CGImageSourceCreateImageAtIndex(
                source, 0, [kCGImageSourceShouldCacheImmediately: true] as CFDictionary)
        else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }

    /// A loader for one export: full-resolution photos from `folder`.
    func fullResolutionLoader(folder: URL) -> ExportImageLoader {
        ExportImageLoader(folder: folder)
    }

    // MARK: - Import

    struct Imported: Sendable {
        let imageID: String
        let pixelSize: CGSize
    }

    enum ImportError: LocalizedError {
        case unreadable
        case writeFailed

        var errorDescription: String? {
            switch self {
            case .unreadable: return "That image couldn't be read."
            case .writeFailed: return "The image couldn't be saved."
            }
        }
    }

    /// Downsamples, applies orientation and stores the image in `folder`: as PNG when it has
    /// transparency, otherwise as JPEG. Does the decoding and encoding on the calling thread, so
    /// call it from a background task.
    func importImage(data: Data, into folder: URL) throws -> Imported {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary),
              let size = Self.pixelSize(of: source),
              let image = Self.thumbnail(from: source, maxSide: Self.importLongSide(for: size)),
              let cgImage = image.cgImage
        else {
            throw ImportError.unreadable
        }
        let keepsAlpha = Self.hasAlpha(cgImage)
        let imageID = "img-\(UUID().uuidString).\(keepsAlpha ? "png" : "jpg")"
        let url = folder.appendingPathComponent(imageID)
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try Self.write(cgImage, to: url, type: keepsAlpha ? .png : .jpeg)
        } catch {
            throw ImportError.writeFailed
        }
        let pixelSize = CGSize(width: cgImage.width, height: cgImage.height)
        // Warm the cache with the display copy so the editor doesn't decode it again.
        if Self.displayLongSide(for: pixelSize) >= max(pixelSize.width, pixelSize.height) {
            store(image, for: url)
        } else if let display = Self.thumbnail(from: source, maxSide: Self.displayLongSide(for: pixelSize)) {
            store(display, for: url)
        }
        return Imported(imageID: imageID, pixelSize: pixelSize)
    }

    static func hasAlpha(_ image: CGImage) -> Bool {
        switch image.alphaInfo {
        case .none, .noneSkipFirst, .noneSkipLast: return false
        default: return true
        }
    }

    static func write(_ image: CGImage, to url: URL, type: UTType, quality: Double = 0.9) throws {
        guard let destination = CGImageDestinationCreateWithURL(url as CFURL, type.identifier as CFString, 1, nil)
        else { throw ImportError.writeFailed }
        let options = type == .jpeg ? [kCGImageDestinationLossyCompressionQuality: quality] as CFDictionary : nil
        CGImageDestinationAddImage(destination, image, options)
        guard CGImageDestinationFinalize(destination) else { throw ImportError.writeFailed }
    }

    // MARK: - Decoding helpers

    /// Pixel size as displayed, i.e. with EXIF orientation applied.
    static func pixelSize(of source: CGImageSource) -> CGSize? {
        guard let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = (properties[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue,
              let height = (properties[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue
        else { return nil }
        let orientation = (properties[kCGImagePropertyOrientation] as? NSNumber)?.intValue ?? 1
        return orientation >= 5 ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
    }

    static func downsample(data: Data, maxSide: CGFloat) -> UIImage? {
        guard let source = CGImageSourceCreateWithData(data as CFData, [kCGImageSourceShouldCache: false] as CFDictionary)
        else { return nil }
        return thumbnail(from: source, maxSide: maxSide)
    }

    static func thumbnail(from source: CGImageSource, maxSide: CGFloat) -> UIImage? {
        guard maxSide >= 1 else { return nil }
        let options = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceShouldCacheImmediately: true,
            kCGImageSourceThumbnailMaxPixelSize: maxSide,
        ] as CFDictionary
        guard let cgImage = CGImageSourceCreateThumbnailAtIndex(source, 0, options) else { return nil }
        return UIImage(cgImage: cgImage, scale: 1, orientation: .up)
    }
}

/// Full-resolution photos for one export, kept in a small cache of its own so neighbouring slides
/// that share a photo (a panorama) decode it once. The cache is freed with the loader.
/// Thread-safe: photos can be preloaded on a background task before a slide is rendered.
final class ExportImageLoader: @unchecked Sendable {
    let folder: URL
    private let cache = NSCache<NSString, UIImage>()

    init(folder: URL, costLimit: Int = 320 << 20) {
        self.folder = folder
        cache.totalCostLimit = costLimit
        cache.countLimit = 6
    }

    func image(_ imageID: String) -> UIImage? {
        let key = imageID as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = ImageStore.loadFullResolutionImage(at: folder.appendingPathComponent(imageID)) else {
            return nil
        }
        cache.setObject(image, forKey: key, cost: ImageStore.cost(of: image))
        return image
    }

    /// Decodes `imageIDs` off the calling actor so rendering doesn't have to.
    func preload(_ imageIDs: [String]) async {
        let loader = self
        await Task.detached(priority: .userInitiated) {
            for id in imageIDs { _ = loader.image(id) }
        }.value
    }

    var provider: (String) -> UIImage? { { [self] in image($0) } }
}
