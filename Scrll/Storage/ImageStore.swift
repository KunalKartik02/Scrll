import ImageIO
import UIKit
import UniformTypeIdentifiers

/// Imports photos into a project folder and serves them from an in-memory cache.
/// NSCache is thread-safe, so this type needs no actor isolation.
final class ImageStore {
    static let shared = ImageStore()

    /// Longest side kept on import: enough for 2160 px exports of a single slide.
    static let maxImportSide: CGFloat = 2400

    private let cache = NSCache<NSString, UIImage>()

    init() {
        cache.countLimit = 80
    }

    func image(at url: URL) -> UIImage? {
        let key = url.path as NSString
        if let cached = cache.object(forKey: key) { return cached }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: key)
        return image
    }

    struct Imported {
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

    /// Downsamples, applies orientation and stores the image as JPEG in `folder`.
    func importImage(data: Data, into folder: URL) throws -> Imported {
        guard let image = Self.downsample(data: data, maxSide: Self.maxImportSide) else {
            throw ImportError.unreadable
        }
        let imageID = "img-\(UUID().uuidString).jpg"
        let url = folder.appendingPathComponent(imageID)
        guard let jpeg = image.jpegData(compressionQuality: 0.9) else { throw ImportError.writeFailed }
        do {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try jpeg.write(to: url, options: .atomic)
        } catch {
            throw ImportError.writeFailed
        }
        cache.setObject(image, forKey: url.path as NSString)
        return Imported(imageID: imageID, pixelSize: CGSize(width: image.size.width * image.scale,
                                                            height: image.size.height * image.scale))
    }

    static func downsample(data: Data, maxSide: CGFloat) -> UIImage? {
        let sourceOptions = [kCGImageSourceShouldCache: false] as CFDictionary
        guard let source = CGImageSourceCreateWithData(data as CFData, sourceOptions) else { return nil }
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
