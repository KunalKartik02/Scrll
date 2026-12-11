import CoreGraphics
import Foundation

/// Output shape of each slide. Pixel sizes match what Instagram accepts.
enum CanvasFormat: String, Codable, CaseIterable, Identifiable {
    case portrait
    case square
    case story
    case landscape

    var id: String { rawValue }

    /// Size of one exported slide at standard resolution.
    var pixelSize: CGSize {
        switch self {
        case .portrait: return CGSize(width: 1080, height: 1350)
        case .square: return CGSize(width: 1080, height: 1080)
        case .story: return CGSize(width: 1080, height: 1920)
        case .landscape: return CGSize(width: 1080, height: 566)
        }
    }

    /// Slide height divided by slide width. A slide is 1 canvas unit wide.
    var heightRatio: Double {
        Double(pixelSize.height / pixelSize.width)
    }

    var title: String {
        switch self {
        case .portrait: return "Portrait 4:5"
        case .square: return "Square 1:1"
        case .story: return "Story 9:16"
        case .landscape: return "Landscape 1.91:1"
        }
    }
}

struct RGBAColor: Codable, Hashable {
    var red: Double
    var green: Double
    var blue: Double
    var alpha: Double = 1

    static let white = RGBAColor(red: 1, green: 1, blue: 1)
    static let black = RGBAColor(red: 0, green: 0, blue: 0)
}

enum Fill: Codable, Hashable {
    case solid(RGBAColor)
    /// Gradient running across the whole strip; `angle` is in degrees (0 = left to right).
    case linear(RGBAColor, RGBAColor, angle: Double)
}

enum FontChoice: String, Codable, CaseIterable, Identifiable {
    case system
    case rounded
    case serif
    case mono
    case avenir
    case futura
    case didot
    case georgia
    case marker
    case script

    var id: String { rawValue }

    var displayName: String {
        switch self {
        case .system: return "Classic"
        case .rounded: return "Rounded"
        case .serif: return "Serif"
        case .mono: return "Mono"
        case .avenir: return "Avenir"
        case .futura: return "Futura"
        case .didot: return "Didot"
        case .georgia: return "Georgia"
        case .marker: return "Marker"
        case .script: return "Script"
        }
    }

    /// PostScript name for fonts that ship with iOS, or nil for system designs.
    var postScriptName: String? {
        switch self {
        case .system, .rounded, .serif, .mono: return nil
        case .avenir: return "AvenirNext-DemiBold"
        case .futura: return "Futura-Medium"
        case .didot: return "Didot"
        case .georgia: return "Georgia"
        case .marker: return "MarkerFelt-Wide"
        case .script: return "SnellRoundhand-Bold"
        }
    }
}

enum TextAlign: String, Codable, CaseIterable {
    case leading
    case center
    case trailing
}

enum ShapeKind: String, Codable, CaseIterable {
    case rectangle
    case rounded
    case ellipse
}

struct PhotoContent: Codable, Hashable {
    /// File name of the imported image inside the project folder; nil is an empty placeholder.
    var imageID: String?
    /// Corner radius as a fraction of the shorter side (0…0.5).
    var cornerFraction: Double = 0
    /// Drop shadow strength (0 = none, 1 = strong). Lifts overlapping photos off the page.
    var shadow: Double = 0
    /// White print-style border as a fraction of the shorter side (0 = none).
    var border: Double = 0

    init(imageID: String? = nil, cornerFraction: Double = 0, shadow: Double = 0, border: Double = 0) {
        self.imageID = imageID
        self.cornerFraction = cornerFraction
        self.shadow = shadow
        self.border = border
    }

    private enum CodingKeys: String, CodingKey {
        case imageID, cornerFraction, shadow, border
    }

    // Older saved projects have no shadow or border, so those keys are optional.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        imageID = try container.decodeIfPresent(String.self, forKey: .imageID)
        cornerFraction = try container.decodeIfPresent(Double.self, forKey: .cornerFraction) ?? 0
        shadow = try container.decodeIfPresent(Double.self, forKey: .shadow) ?? 0
        border = try container.decodeIfPresent(Double.self, forKey: .border) ?? 0
    }
}

struct TextContent: Codable, Hashable {
    var text: String
    var font: FontChoice = .system
    /// Font size in canvas units (1 unit = slide width).
    var fontSize: Double = 0.08
    var bold: Bool = true
    var color: RGBAColor = .black
    var alignment: TextAlign = .center
    var background: RGBAColor?
}

struct ShapeContent: Codable, Hashable {
    var kind: ShapeKind
    var color: RGBAColor
}

struct CanvasElement: Codable, Hashable, Identifiable {
    enum Content: Codable, Hashable {
        case photo(PhotoContent)
        case text(TextContent)
        case shape(ShapeContent)
    }

    var id = UUID()
    var content: Content
    /// Centre in canvas units. x runs 0…slideCount, y runs 0…heightRatio.
    var center: CGPoint
    /// Unrotated size in canvas units.
    var size: CGSize
    /// Rotation in radians.
    var rotation: Double = 0
    var opacity: Double = 1

    var isPhotoPlaceholder: Bool {
        if case let .photo(photo) = content { return photo.imageID == nil }
        return false
    }

    var photoImageID: String? {
        if case let .photo(photo) = content { return photo.imageID }
        return nil
    }

    /// Width and height of the area the element covers once rotated.
    var rotatedBoundingSize: CGSize {
        let cosR = abs(cos(rotation)), sinR = abs(sin(rotation))
        return CGSize(width: size.width * cosR + size.height * sinR,
                      height: size.width * sinR + size.height * cosR)
    }

    var frame: CGRect {
        CGRect(
            x: center.x - size.width / 2,
            y: center.y - size.height / 2,
            width: size.width,
            height: size.height
        )
    }
}

struct Project: Codable, Hashable, Identifiable {
    static let maxSlides = 20

    var id = UUID()
    var title: String
    var createdAt = Date()
    var updatedAt = Date()
    var format: CanvasFormat
    var slideCount: Int
    var background: Fill = .solid(.white)
    /// Back-to-front drawing order.
    var elements: [CanvasElement] = []

    init(title: String, format: CanvasFormat, slideCount: Int) {
        self.title = title
        self.format = format
        self.slideCount = Project.clampSlides(slideCount)
    }

    static func clampSlides(_ count: Int) -> Int {
        min(max(count, 1), maxSlides)
    }

    var heightRatio: Double { format.heightRatio }

    /// Whole strip size in canvas units.
    var canvasSize: CGSize {
        CGSize(width: Double(slideCount), height: heightRatio)
    }

    func slideRect(_ index: Int) -> CGRect {
        CGRect(x: Double(index), y: 0, width: 1, height: heightRatio)
    }

    /// Slide index under a canvas x coordinate, clamped to valid slides.
    func slideIndex(atX x: Double) -> Int {
        min(max(Int(floor(x)), 0), slideCount - 1)
    }

    /// Whether any of the element lies on the slides (removing slides can leave some beyond them).
    func isOnCanvas(_ element: CanvasElement) -> Bool {
        element.frame.minX < canvasSize.width && element.frame.maxX > 0
    }

    /// Reading order for photo frames: slide by slide, then top to bottom, then left to right.
    /// Used both to fill frames and to refill a layout, so re-applying a layout is stable.
    static func readsBefore(_ a: CGRect, _ b: CGRect) -> Bool {
        let slideA = floor(a.midX), slideB = floor(b.midX)
        if slideA != slideB { return slideA < slideB }
        let rowA = (a.minY * 50).rounded(), rowB = (b.minY * 50).rounded()
        if rowA != rowB { return rowA < rowB }
        return a.minX < b.minX
    }

    func index(of id: UUID) -> Int? {
        elements.firstIndex { $0.id == id }
    }

    /// Puts images into empty photo frames on the slides, in reading order, keeping each frame's corners, border
    /// and shadow. Used images are removed from `imageIDs`. Returns the last frame filled.
    @discardableResult
    mutating func fillEmptyPhotoFrames(with imageIDs: inout ArraySlice<String>) -> UUID? {
        let emptyIndices = elements.indices
            .filter { elements[$0].isPhotoPlaceholder && isOnCanvas(elements[$0]) }
            .sorted { Project.readsBefore(elements[$0].frame, elements[$1].frame) }
        var lastID: UUID?
        for index in emptyIndices {
            guard let next = imageIDs.popFirst() else { break }
            if case var .photo(photo) = elements[index].content {
                photo.imageID = next
                elements[index].content = .photo(photo)
                lastID = elements[index].id
            }
        }
        return lastID
    }

    /// Image files referenced by elements (used to clean up unused files).
    var referencedImageIDs: Set<String> {
        Set(elements.compactMap(\.photoImageID))
    }
}
