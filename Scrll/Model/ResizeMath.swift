import CoreGraphics
import Foundation

/// A corner of an element's box, as signs pointing away from its centre.
enum ResizeCorner: CaseIterable {
    case topLeading, topTrailing, bottomLeading, bottomTrailing

    var signX: CGFloat { self == .topLeading || self == .bottomLeading ? -1 : 1 }
    var signY: CGFloat { self == .topLeading || self == .topTrailing ? -1 : 1 }
}

enum ResizeMath {
    static let minimumSide: CGFloat = 0.05

    /// New centre and size when a corner is dragged by `translation` (canvas units, screen axes).
    /// Works for rotated elements: the drag is measured along the element's own axes and the
    /// opposite corner stays fixed.
    static func resize(
        center: CGPoint, size: CGSize, rotation: Double, corner: ResizeCorner,
        translation: CGSize, keepAspect: Bool
    ) -> (center: CGPoint, size: CGSize) {
        let cosR = CGFloat(cos(rotation)), sinR = CGFloat(sin(rotation))
        // Drag in the element's local axes.
        let localX = translation.width * cosR + translation.height * sinR
        let localY = -translation.width * sinR + translation.height * cosR

        var width = max(size.width + corner.signX * localX, minimumSide)
        var height = max(size.height + corner.signY * localY, minimumSide)
        if keepAspect {
            let factor = max((width / size.width + height / size.height) / 2, minimumSide / min(size.width, size.height))
            width = size.width * factor
            height = size.height * factor
        }

        // Move the centre so the opposite corner does not move.
        let shiftX = corner.signX * (width - size.width) / 2
        let shiftY = corner.signY * (height - size.height) / 2
        let newCenter = CGPoint(
            x: center.x + shiftX * cosR - shiftY * sinR,
            y: center.y + shiftX * sinR + shiftY * cosR
        )
        return (newCenter, CGSize(width: width, height: height))
    }
}
