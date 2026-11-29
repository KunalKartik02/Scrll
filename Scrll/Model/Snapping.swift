import CoreGraphics
import Foundation

/// Magnetic alignment while dragging: an element's centre or edges snap to slide edges,
/// slide centres and the vertical middle of the canvas.
enum Snapping {
    struct Result: Equatable {
        /// Amount to add to the proposed position.
        var offset: Double
        /// The guide line that was snapped to, if any.
        var guide: Double?
    }

    static func horizontalTargets(slideCount: Int) -> [Double] {
        (0...(slideCount * 2)).map { Double($0) / 2 }
    }

    static func verticalTargets(heightRatio: Double) -> [Double] {
        [0, heightRatio / 2, heightRatio]
    }

    /// Finds the closest snap for an element whose centre is `center` and extent is `length`
    /// along one axis. Centre and both edges are tested against every target.
    static func snap(center: Double, length: Double, targets: [Double], threshold: Double) -> Result {
        let candidates = [center, center - length / 2, center + length / 2]
        var best: Result?
        var bestDistance = threshold
        for target in targets {
            for candidate in candidates {
                let distance = abs(target - candidate)
                if distance <= bestDistance {
                    bestDistance = distance
                    best = Result(offset: target - candidate, guide: target)
                }
            }
        }
        return best ?? Result(offset: 0, guide: nil)
    }

    /// Snaps an angle (radians) to the nearest quarter turn when within `threshold`.
    static func snapAngle(_ angle: Double, threshold: Double = .pi / 60) -> Double {
        let quarter = Double.pi / 2
        let nearest = (angle / quarter).rounded() * quarter
        return abs(nearest - angle) <= threshold ? nearest : angle
    }
}
