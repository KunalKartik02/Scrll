import CoreGraphics
import Foundation

/// Ready-made photo arrangements. Applying one replaces the photo frames on the canvas and
/// re-uses any photos already placed, in order.
enum LayoutTemplate: String, CaseIterable, Identifiable {
    case fullBleed
    case framed
    case sideBySide
    case stacked
    case grid
    case panorama
    case seamless
    case filmstrip

    var id: String { rawValue }

    var title: String {
        switch self {
        case .fullBleed: return "Full Bleed"
        case .framed: return "Framed"
        case .sideBySide: return "Side by Side"
        case .stacked: return "Stacked"
        case .grid: return "Grid"
        case .panorama: return "Panorama"
        case .seamless: return "Seamless"
        case .filmstrip: return "Filmstrip"
        }
    }

    /// Photo frames (in canvas units) for a strip of `slideCount` slides.
    func frames(slideCount: Int, heightRatio h: Double) -> [CGRect] {
        let count = max(slideCount, 1)
        var result: [CGRect] = []
        let gap = 0.02

        func eachSlide(_ make: (Double) -> [CGRect]) {
            for index in 0..<count {
                result.append(contentsOf: make(Double(index)))
            }
        }

        switch self {
        case .fullBleed:
            eachSlide { x in [CGRect(x: x, y: 0, width: 1, height: h)] }
        case .framed:
            let margin = 0.08
            eachSlide { x in [CGRect(x: x + margin, y: margin, width: 1 - 2 * margin, height: h - 2 * margin)] }
        case .sideBySide:
            let w = (1 - 3 * gap) / 2
            eachSlide { x in
                [
                    CGRect(x: x + gap, y: gap, width: w, height: h - 2 * gap),
                    CGRect(x: x + 2 * gap + w, y: gap, width: w, height: h - 2 * gap),
                ]
            }
        case .stacked:
            let height = (h - 3 * gap) / 2
            eachSlide { x in
                [
                    CGRect(x: x + gap, y: gap, width: 1 - 2 * gap, height: height),
                    CGRect(x: x + gap, y: 2 * gap + height, width: 1 - 2 * gap, height: height),
                ]
            }
        case .grid:
            let w = (1 - 3 * gap) / 2
            let height = (h - 3 * gap) / 2
            eachSlide { x in
                var cells: [CGRect] = []
                for row in 0..<2 {
                    for column in 0..<2 {
                        cells.append(CGRect(
                            x: x + gap + Double(column) * (w + gap),
                            y: gap + Double(row) * (height + gap),
                            width: w,
                            height: height
                        ))
                    }
                }
                return cells
            }
        case .panorama:
            result = [CGRect(x: 0, y: 0, width: Double(count), height: h)]
        case .seamless:
            // Big photos sit across each seam so the carousel reads as one continuous scroll.
            if count == 1 {
                result = [CGRect(x: 0.1, y: h * 0.15, width: 0.8, height: h * 0.7)]
            } else {
                let width = 0.9
                let height = h * 0.62
                for seam in 1..<count {
                    let y = seam.isMultiple(of: 2) ? h * 0.06 : h - height - h * 0.06
                    result.append(CGRect(x: Double(seam) - width / 2, y: y, width: width, height: height))
                }
            }
        case .filmstrip:
            // Three squares per slide, shifted by half a square so they cross the seams.
            let side = min(0.28, h * 0.6)
            let step = 1.0 / 3.0
            let y = (h - side) / 2
            let total = count * 3
            for item in 0..<total {
                let centerX = step / 2 + Double(item) * step + step / 2
                guard centerX + side / 2 <= Double(count) + 0.0001 else { continue }
                result.append(CGRect(x: centerX - side / 2, y: y, width: side, height: side))
            }
        }
        return result
    }

    /// Returns the elements after applying this layout: non-photo elements are kept,
    /// photo frames are replaced and refilled with existing photos in order.
    func apply(to project: Project) -> [CanvasElement] {
        let existingPhotos = project.elements.compactMap(\.photoImageID)
        let others = project.elements.filter {
            if case .photo = $0.content { return false }
            return true
        }
        let frames = frames(slideCount: project.slideCount, heightRatio: project.heightRatio)
        let photos = frames.enumerated().map { index, rect in
            CanvasElement(
                content: .photo(PhotoContent(imageID: index < existingPhotos.count ? existingPhotos[index] : nil)),
                center: CGPoint(x: rect.midX, y: rect.midY),
                size: rect.size
            )
        }
        // Photos go behind text and shapes.
        return photos + others
    }
}

/// Background presets shown in the editor.
enum BackgroundPresets {
    static let all: [Fill] = [
        .solid(.white),
        .solid(RGBAColor(red: 0.98, green: 0.95, blue: 0.90)),
        .solid(RGBAColor(red: 0.07, green: 0.07, blue: 0.08)),
        .solid(RGBAColor(red: 0.85, green: 0.91, blue: 0.87)),
        .linear(RGBAColor(red: 1.00, green: 0.80, blue: 0.62), RGBAColor(red: 0.93, green: 0.45, blue: 0.55), angle: 0),
        .linear(RGBAColor(red: 0.55, green: 0.83, blue: 0.95), RGBAColor(red: 0.45, green: 0.40, blue: 0.85), angle: 0),
        .linear(RGBAColor(red: 0.98, green: 0.93, blue: 0.70), RGBAColor(red: 0.55, green: 0.80, blue: 0.60), angle: 20),
        .linear(RGBAColor(red: 0.15, green: 0.15, blue: 0.25), RGBAColor(red: 0.55, green: 0.25, blue: 0.45), angle: 0),
    ]
}
