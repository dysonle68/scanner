import Foundation
import CoreGraphics
import Vision

/// Normalized 4-corner quadrilateral in **top-left origin** UIKit/SwiftUI coordinates (0...1).
/// Ordered clockwise: topLeft, topRight, bottomRight, bottomLeft.
struct QuadPoints: Codable, Equatable, Sendable {
    var topLeft: CodablePoint
    var topRight: CodablePoint
    var bottomRight: CodablePoint
    var bottomLeft: CodablePoint

    static let full = QuadPoints(
        topLeft: .init(x: 0.0, y: 0.0),
        topRight: .init(x: 1.0, y: 0.0),
        bottomRight: .init(x: 1.0, y: 1.0),
        bottomLeft: .init(x: 0.0, y: 1.0)
    )

    static let insetDefault = QuadPoints(
        topLeft: .init(x: 0.08, y: 0.08),
        topRight: .init(x: 0.92, y: 0.08),
        bottomRight: .init(x: 0.92, y: 0.92),
        bottomLeft: .init(x: 0.08, y: 0.92)
    )

    var isFullFrame: Bool {
        let eps = 0.005
        return abs(topLeft.x) < eps && abs(topLeft.y) < eps &&
               abs(topRight.x - 1) < eps && abs(topRight.y) < eps &&
               abs(bottomRight.x - 1) < eps && abs(bottomRight.y - 1) < eps &&
               abs(bottomLeft.x) < eps && abs(bottomLeft.y - 1) < eps
    }

    var cgPoints: [CGPoint] {
        [topLeft.cgPoint, topRight.cgPoint, bottomRight.cgPoint, bottomLeft.cgPoint]
    }

    init(topLeft: CodablePoint, topRight: CodablePoint, bottomRight: CodablePoint, bottomLeft: CodablePoint) {
        self.topLeft = topLeft
        self.topRight = topRight
        self.bottomRight = bottomRight
        self.bottomLeft = bottomLeft
    }

    init(topLeft: CGPoint, topRight: CGPoint, bottomRight: CGPoint, bottomLeft: CGPoint) {
        self.topLeft = CodablePoint(topLeft)
        self.topRight = CodablePoint(topRight)
        self.bottomRight = CodablePoint(bottomRight)
        self.bottomLeft = CodablePoint(bottomLeft)
    }

    /// Converts a Vision rectangle observation (bottom-left normalized coords) to top-left normalized coords.
    static func fromVision(_ observation: VNRectangleObservation) -> QuadPoints {
        func flip(_ p: CGPoint) -> CGPoint {
            CGPoint(x: max(0, min(1, p.x)), y: max(0, min(1, 1.0 - p.y)))
        }
        return QuadPoints(
            topLeft: flip(observation.topLeft),
            topRight: flip(observation.topRight),
            bottomRight: flip(observation.bottomRight),
            bottomLeft: flip(observation.bottomLeft)
        ).sortedClockwise()
    }

    /// Ensures points are ordered consistently (TL, TR, BR, BL) regardless of detection rotation.
    func sortedClockwise() -> QuadPoints {
        let pts = cgPoints
        guard pts.count == 4 else { return self }
        let sortedBySum = pts.sorted { ($0.x + $0.y) < ($1.x + $1.y) }
        let sortedByDiff = pts.sorted { ($0.y - $0.x) < ($1.y - $1.x) }
        guard let tl = sortedBySum.first,
              let br = sortedBySum.last,
              let tr = sortedByDiff.first,
              let bl = sortedByDiff.last else {
            return self
        }
        return QuadPoints(topLeft: tl, topRight: tr, bottomRight: br, bottomLeft: bl)
    }

    /// Scales normalized top-left coordinates into a concrete rect.
    func scaled(to rect: CGRect) -> [CGPoint] {
        cgPoints.map { p in
            CGPoint(x: rect.minX + p.x * rect.width, y: rect.minY + p.y * rect.height)
        }
    }

    /// Converts normalized top-left coords to Core Image pixel coordinates (bottom-left origin).
    func toCoreImagePixels(imageSize: CGSize) -> (tl: CGPoint, tr: CGPoint, br: CGPoint, bl: CGPoint) {
        func convert(_ p: CodablePoint) -> CGPoint {
            CGPoint(x: p.x * imageSize.width, y: (1.0 - p.y) * imageSize.height)
        }
        return (convert(topLeft), convert(topRight), convert(bottomRight), convert(bottomLeft))
    }

    /// Maximum Euclidean corner distance compared to another quad (0...sqrt(2)).
    func maxCornerDistance(to other: QuadPoints) -> CGFloat {
        let pairs = zip(cgPoints, other.cgPoints)
        return pairs.map { hypot($0.x - $1.x, $0.y - $1.y) }.max() ?? 1.0
    }

    /// Exponentially smooths quad movement to avoid jitter in live camera overlay.
    func smoothed(toward target: QuadPoints, factor: CGFloat = 0.35) -> QuadPoints {
        func lerp(_ a: CodablePoint, _ b: CodablePoint) -> CodablePoint {
            CodablePoint(
                x: a.x + (b.x - a.x) * factor,
                y: a.y + (b.y - a.y) * factor
            )
        }
        return QuadPoints(
            topLeft: lerp(topLeft, target.topLeft),
            topRight: lerp(topRight, target.topRight),
            bottomRight: lerp(bottomRight, target.bottomRight),
            bottomLeft: lerp(bottomLeft, target.bottomLeft)
        )
    }

    /// Approximate area using the shoelace formula (0...1).
    var normalizedArea: CGFloat {
        let p = cgPoints
        let sum = (0..<4).reduce(CGFloat(0)) { acc, i in
            let next = p[(i + 1) % 4]
            return acc + (p[i].x * next.y - next.x * p[i].y)
        }
        return abs(sum) * 0.5
    }

    /// Updates a corner by index (0: TL, 1: TR, 2: BR, 3: BL) clamped to 0...1.
    mutating func setCorner(at index: Int, to point: CGPoint) {
        let clamped = CodablePoint(
            x: max(0.0, min(1.0, point.x)),
            y: max(0.0, min(1.0, point.y))
        )
        switch index {
        case 0: topLeft = clamped
        case 1: topRight = clamped
        case 2: bottomRight = clamped
        case 3: bottomLeft = clamped
        default: break
        }
    }

    func corner(at index: Int) -> CGPoint {
        switch index {
        case 0: return topLeft.cgPoint
        case 1: return topRight.cgPoint
        case 2: return bottomRight.cgPoint
        case 3: return bottomLeft.cgPoint
        default: return .zero
        }
    }
}

/// Codable wrapper for CGPoint (clean cross-version serialization).
struct CodablePoint: Codable, Equatable, Sendable {
    var x: CGFloat
    var y: CGFloat

    init(x: CGFloat, y: CGFloat) {
        self.x = x
        self.y = y
    }

    init(_ point: CGPoint) {
        self.x = point.x
        self.y = point.y
    }

    var cgPoint: CGPoint { CGPoint(x: x, y: y) }
}
