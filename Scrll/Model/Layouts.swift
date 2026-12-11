import CoreGraphics
import Foundation

/// Ready-made photo arrangements. Applying one replaces the photo frames on the chosen slides and
/// moves the photos already there into the new frames, left to right. No photo is ever dropped.
enum LayoutTemplate: String, CaseIterable, Identifiable {
    case fullBleed
    case framed
    case sideBySide
    case stacked
    case grid
    case panorama
    case seamless
    case seamlessTight
    case bridge
    case brick
    case overlap
    case scattered
    case layered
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
        case .seamlessTight: return "Seamless Tight"
        case .bridge: return "Bridge"
        case .brick: return "Brick"
        case .overlap: return "Overlap"
        case .scattered: return "Scattered"
        case .layered: return "Layered"
        case .filmstrip: return "Filmstrip"
        }
    }

    /// Photo frames (in canvas units) for a strip of `slideCount` slides, without tilt or styling.
    func frames(slideCount: Int, heightRatio h: Double) -> [CGRect] {
        slots(slideCount: slideCount, heightRatio: h).map(\.rect)
    }

    /// Photo slots for a strip of `slideCount` slides, back to front. Overlapping layouts tilt
    /// some photos and give them shadows and borders so they read as stacked prints.
    func slots(slideCount: Int, heightRatio h: Double) -> [LayoutSlot] {
        switch self {
        case .overlap: return Self.overlapSlots(count: max(slideCount, 1), h: h)
        case .scattered: return Self.scatteredSlots(count: max(slideCount, 1), h: h)
        case .layered: return Self.layeredSlots(count: max(slideCount, 1), h: h)
        default: return flatFrames(slideCount: slideCount, heightRatio: h).map { LayoutSlot(rect: $0) }
        }
    }

    private func flatFrames(slideCount: Int, heightRatio h: Double) -> [CGRect] {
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
        case .seamlessTight:
            result = Self.seamlessTightFrames(count: count, h: h)
        case .bridge:
            // Full-height photos shifted by half a slide: every inner photo straddles a seam.
            result = Self.halfOffsetRow(count: count, y: gap, height: h - 2 * gap, gap: gap)
        case .brick:
            // Two rows laid like bricks: the top row crosses the seams, the bottom row sits on each slide.
            let rowHeight = (h - 3 * gap) / 2
            result = Self.halfOffsetRow(count: count, y: gap, height: rowHeight, gap: gap)
            eachSlide { x in [CGRect(x: x + gap, y: 2 * gap + rowHeight, width: 1 - 2 * gap, height: rowHeight)] }
        case .overlap, .scattered, .layered:
            break // Built by `slots`.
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

    /// Photo slots for a run of slides, positioned on the whole strip.
    func slots(in slides: Range<Int>, heightRatio h: Double) -> [LayoutSlot] {
        slots(slideCount: slides.count, heightRatio: h).map { slot in
            var moved = slot
            moved.rect = slot.rect.offsetBy(dx: Double(slides.lowerBound), dy: 0)
            return moved
        }
    }

    func frames(in slides: Range<Int>, heightRatio h: Double) -> [CGRect] {
        slots(in: slides, heightRatio: h).map(\.rect)
    }

    /// Returns the elements after applying this layout to `slides` (all slides when nil).
    ///
    /// Photos on those slides move into the new frames, ordered left to right. If there are more
    /// photos than frames, the extra photos stay where they were so nothing is lost. Empty frames on
    /// those slides are replaced; text, shapes and photos on other slides are untouched.
    func apply(to project: Project, slides: Range<Int>? = nil) -> [CanvasElement] {
        let range = Self.clamped(slides, slideCount: project.slideCount)
        let isWholeStrip = range == 0..<project.slideCount

        func isAffectedPhoto(_ element: CanvasElement) -> Bool {
            guard case .photo = element.content else { return false }
            if isWholeStrip { return true }
            // A photo belongs to the section if any real part of it lies on those slides.
            let frame = element.frame
            return frame.maxX > Double(range.lowerBound) + 0.01 && frame.minX < Double(range.upperBound) - 0.01
        }

        let affected = project.elements.filter(isAffectedPhoto)
            .sorted { Project.readsBefore($0.frame, $1.frame) }
        var filled = affected.filter { !$0.isPhotoPlaceholder }[...]

        // Slots are listed back to front; photos are handed out in reading order so the same
        // layout applied twice keeps every photo where it was.
        let newSlots = slots(in: range, heightRatio: project.heightRatio)
        let readingOrder = newSlots.indices.sorted { Project.readsBefore(newSlots[$0].rect, newSlots[$1].rect) }
        var sources = [CanvasElement?](repeating: nil, count: newSlots.count)
        for slotIndex in readingOrder {
            guard let source = filled.popFirst() else { break }
            sources[slotIndex] = source
        }
        let photos = newSlots.enumerated().map { slotIndex, slot -> CanvasElement in
            var content = PhotoContent()
            var opacity = 1.0
            if let source = sources[slotIndex], case let .photo(photo) = source.content {
                content = photo
                opacity = source.opacity
            }
            // The layout decides the look; the photo keeps its own corner rounding and opacity.
            content.shadow = slot.shadow
            content.border = slot.border
            var element = CanvasElement(content: .photo(content), center: CGPoint(x: slot.rect.midX, y: slot.rect.midY),
                                        size: slot.rect.size, rotation: slot.rotation)
            element.opacity = opacity
            return element
        }
        let newPhotos = photos + Array(filled)

        // The new photos take the place of the old ones in the stack, so shapes behind them stay
        // behind and text in front stays in front. With no old photos, they go just above the
        // backdrop shapes at the bottom.
        var result: [CanvasElement] = []
        var inserted = false
        for element in project.elements {
            if isAffectedPhoto(element) {
                if !inserted { result += newPhotos; inserted = true }
            } else {
                result.append(element)
            }
        }
        if !inserted {
            let firstNonShape = result.firstIndex { if case .shape = $0.content { return false }; return true } ?? result.count
            result.insert(contentsOf: newPhotos, at: firstNonShape)
        }
        return result
    }

    static func clamped(_ slides: Range<Int>?, slideCount: Int) -> Range<Int> {
        guard let slides else { return 0..<slideCount }
        let lower = min(max(slides.lowerBound, 0), slideCount - 1)
        let upper = min(max(slides.upperBound, lower + 1), slideCount)
        return lower..<upper
    }

    /// One row of photos whose inner edges sit halfway across each slide, so each inner photo
    /// straddles a seam. The first and last photos fill the outer half slides.
    private static func halfOffsetRow(count: Int, y: Double, height: Double, gap: Double) -> [CGRect] {
        var edges: [Double] = [0]
        for seam in 0..<count { edges.append(Double(seam) + 0.5) }
        edges.append(Double(count))
        return zip(edges, edges.dropFirst()).map { left, right in
            let minX = left == 0 ? gap : left + gap / 2
            let maxX = right == Double(count) ? right - gap : right - gap / 2
            return CGRect(x: minX, y: y, width: maxX - minX, height: height)
        }
    }

    /// A chain of photos, each overlapping the next, alternating up and down. Shadows give depth.
    private static func overlapSlots(count: Int, h: Double) -> [LayoutSlot] {
        let total = 2 * count
        let width = 0.62
        let height = h * 0.6
        let margin = 0.04
        let first = margin + width / 2
        let last = Double(count) - margin - width / 2
        let step = total > 1 ? (last - first) / Double(total - 1) : 0
        return (0..<total).map { index in
            let x = first + Double(index) * step
            let y = index.isMultiple(of: 2) ? h * 0.38 : h * 0.62
            return LayoutSlot(
                rect: CGRect(x: x - width / 2, y: y - height / 2, width: width, height: height),
                shadow: 0.8
            )
        }
    }

    /// Bordered prints tossed across the strip: one per slide plus one tilted over every seam,
    /// all slightly rotated and overlapping.
    private static func scatteredSlots(count: Int, h: Double) -> [LayoutSlot] {
        let border = 0.03
        let shadow = 0.9
        let degrees = Double.pi / 180
        var result: [LayoutSlot] = []
        for slide in 0..<count {
            let x = Double(slide) + 0.42
            let width = 0.62, height = h * 0.46
            result.append(LayoutSlot(
                rect: CGRect(x: x - width / 2, y: h * 0.35 - height / 2, width: width, height: height),
                rotation: (slide.isMultiple(of: 2) ? -5 : 4) * degrees, shadow: shadow, border: border
            ))
        }
        let seams = count > 1 ? Array(1..<count).map(Double.init) : [0.62]
        for (index, seam) in seams.enumerated() {
            let width = 0.58, height = h * 0.42
            result.append(LayoutSlot(
                rect: CGRect(x: seam - width / 2, y: h * 0.66 - height / 2, width: width, height: height),
                rotation: (index.isMultiple(of: 2) ? 6 : -3) * degrees, shadow: shadow, border: border
            ))
        }
        return result
    }

    /// A full-bleed photo on every slide with a bordered photo floating over each seam.
    private static func layeredSlots(count: Int, h: Double) -> [LayoutSlot] {
        var result = (0..<count).map { slide in
            LayoutSlot(rect: CGRect(x: Double(slide), y: 0, width: 1, height: h))
        }
        let seams = count > 1 ? Array(1..<count).map(Double.init) : [0.5]
        for seam in seams {
            let width = 0.56, height = h * 0.5
            result.append(LayoutSlot(
                rect: CGRect(x: seam - width / 2, y: (h - height) / 2, width: width, height: height),
                shadow: 1, border: 0.025
            ))
        }
        return result
    }

    /// Seamless with the gaps filled: large photos straddle each seam, alternating top and bottom,
    /// and smaller photos fill the band opposite each one. The outer half slides get a tall photo.
    private static func seamlessTightFrames(count: Int, h: Double) -> [CGRect] {
        let margin = 0.02
        let bigHeight = h * 0.64
        let smallHeight = h - bigHeight - 3 * margin
        let bigWidth = 0.96
        let halfWidth = 0.48 - margin

        func bigTop(_ seam: Int) -> Bool { seam.isMultiple(of: 2) }
        func bigY(_ seam: Int) -> Double { bigTop(seam) ? margin : h - margin - bigHeight }
        func smallY(_ seam: Int) -> Double { bigTop(seam) ? 2 * margin + bigHeight : margin }

        if count == 1 {
            let width = (1 - 3 * margin) / 2
            return [
                CGRect(x: margin, y: margin, width: 1 - 2 * margin, height: bigHeight),
                CGRect(x: margin, y: 2 * margin + bigHeight, width: width, height: smallHeight),
                CGRect(x: 2 * margin + width, y: 2 * margin + bigHeight, width: width, height: smallHeight),
            ]
        }

        var result: [CGRect] = []
        for seam in 1..<count {
            result.append(CGRect(x: Double(seam) - bigWidth / 2, y: bigY(seam), width: bigWidth, height: bigHeight))
        }
        for slide in 0..<count {
            let x = Double(slide)
            // Left half of the slide.
            if slide == 0 {
                result.append(CGRect(x: margin, y: margin, width: halfWidth, height: h - 2 * margin))
            } else {
                result.append(CGRect(x: x + margin, y: smallY(slide), width: halfWidth, height: smallHeight))
            }
            // Right half of the slide.
            if slide == count - 1 {
                result.append(CGRect(x: x + 0.52, y: margin, width: halfWidth, height: h - 2 * margin))
            } else {
                result.append(CGRect(x: x + 0.52, y: smallY(slide + 1), width: halfWidth, height: smallHeight))
            }
        }
        return result
    }
}

/// Where a layout puts one photo, and how it looks there.
struct LayoutSlot: Equatable {
    var rect: CGRect
    /// Tilt in radians.
    var rotation: Double = 0
    var shadow: Double = 0
    var border: Double = 0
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
