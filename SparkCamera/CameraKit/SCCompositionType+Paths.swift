import UIKit

extension SCCompositionType {
    private static let phi = (1 + CGFloat(5).squareRoot()) / 2

    private var fractions: [CGFloat] {
        self == .phiGrid ? [1 - 1 / Self.phi, 1 / Self.phi] : [1 / 3, 2 / 3]
    }

    /// Coordinates are expressed in the actual photographed frame, not the screen.
    func paths(in rect: CGRect) -> [UIBezierPath] {
        guard rect.isDrawable else { return [] }
        let w = rect.width, h = rect.height
        switch self {
        case .off: return []
        case .thirds, .phiGrid:
            return Self.grid(rect, xs: fractions, ys: fractions)
        case .goldenSections:
            var box = Self.goldenRect(in: rect)
            let outline = UIBezierPath(rect: box)
            let start = box.width > box.height ? 0 : 1
            let edges: [CGRectEdge] = [.minXEdge, .minYEdge, .maxXEdge, .maxYEdge]
            for step in start..<(start + 7) {
                let side = min(box.width, box.height)
                if side < 4 { break }
                let edge = edges[step % 4]
                box = box.divided(atDistance: side, from: edge).remainder
                switch edge {
                case .minXEdge: outline.append(Self.line(box.topLeft, box.bottomLeft))
                case .minYEdge: outline.append(Self.line(box.topLeft, box.topRight))
                case .maxXEdge: outline.append(Self.line(box.topRight, box.bottomRight))
                case .maxYEdge: outline.append(Self.line(box.bottomLeft, box.bottomRight))
                @unknown default: break
                }
            }
            return [outline]
        case .spiralBR, .spiralBL, .spiralTR, .spiralTL:
            return [goldenSpiral(in: Self.goldenRect(in: rect))]
        case .diagonals:
            return [Self.line(rect.topLeft, rect.bottomRight), Self.line(rect.topRight, rect.bottomLeft)]
        case .goldenTriangleLeft, .goldenTriangleRight:
            let (a, b, corners) = triangle(in: rect)
            return [Self.line(a, b)] + corners.map { Self.line($0, Self.foot($0, a, b)) }
        case .triangleUp, .triangleDown:
            // Leave room above the apex and below the base even when the corners are clipped.
            let y: CGFloat = self == .triangleUp ? 0.09 : 0.91
            let path = UIBezierPath()
            path.move(to: rect.point(0.5, y))
            path.addLine(to: rect.point(0.92, 1 - y))
            path.addLine(to: rect.point(0.08, 1 - y))
            path.close()
            return [path]
        case .centerCross:
            return Self.grid(rect, xs: [0.5], ys: [0.5])
        case .centerLineV:
            return Self.grid(rect, xs: [0.5], ys: [])
        case .centerLineH:
            return Self.grid(rect, xs: [], ys: [0.5])
        case .centerCircle:
            let radius = min(w, h) / 3
            return [UIBezierPath(ovalIn: CGRect(x: rect.midX - radius, y: rect.midY - radius,
                                               width: radius * 2, height: radius * 2))]
        case .sCurve, .sCurveMirrored:
            let path = UIBezierPath()
            path.move(to: rect.point(0.68, 0))
            path.addCurve(to: rect.point(0.5, 0.5), controlPoint1: rect.point(0.19, 0.18),
                          controlPoint2: rect.point(0.19, 0.32))
            path.addCurve(to: rect.point(0.32, 1), controlPoint1: rect.point(0.81, 0.68),
                          controlPoint2: rect.point(0.81, 0.82))
            if self == .sCurveMirrored {
                path.apply(CGAffineTransform(a: -1, b: 0, c: 0, d: 1, tx: 2 * rect.midX, ty: 0))
            }
            return [path]
        case .vanishingLines:
            let point = rect.point(0.5, 1 / 3)
            return [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight].map { Self.line($0, point) }
        case .horizonUpper: return Self.grid(rect, xs: [], ys: [1 / 3])
        case .horizonLower: return Self.grid(rect, xs: [], ys: [2 / 3])
        case .insetFrame:
            return [UIBezierPath(rect: rect.insetBy(dx: w * 0.1, dy: h * 0.1))]
        }
    }

    func anchors(in rect: CGRect) -> [CGPoint] {
        guard rect.isDrawable else { return [] }
        switch self {
        case .thirds, .phiGrid:
            return fractions.flatMap { x in fractions.map { rect.point(x, $0) } }
        case .goldenTriangleLeft, .goldenTriangleRight:
            let (a, b, corners) = triangle(in: rect)
            return corners.map { Self.foot($0, a, b) }
        case .spiralBL, .spiralBR, .spiralTL, .spiralTR:
            return [spiralCenter(in: Self.goldenRect(in: rect))]
        case .vanishingLines: return [rect.point(0.5, 1 / 3)]
        case .centerCross: return [rect.point(0.5, 0.5)]
        default: return []
        }
    }

    private static func line(_ from: CGPoint, _ to: CGPoint) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: from)
        path.addLine(to: to)
        return path
    }

    private static func grid(_ r: CGRect, xs: [CGFloat], ys: [CGFloat]) -> [UIBezierPath] {
        xs.map { line(r.point($0, 0), r.point($0, 1)) } + ys.map { line(r.point(0, $0), r.point(1, $0)) }
    }

    private func triangle(in rect: CGRect) -> (CGPoint, CGPoint, [CGPoint]) {
        self == .goldenTriangleLeft
            ? (rect.bottomLeft, rect.topRight, [rect.topLeft, rect.bottomRight])
            : (rect.topLeft, rect.bottomRight, [rect.topRight, rect.bottomLeft])
    }

    private static func foot(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGPoint {
        let dx = b.x - a.x, dy = b.y - a.y
        let t = ((p.x - a.x) * dx + (p.y - a.y) * dy) / (dx * dx + dy * dy)
        return CGPoint(x: a.x + t * dx, y: a.y + t * dy)
    }

    private static func goldenRect(in rect: CGRect) -> CGRect {
        SCStageLayout.fit(rect.width >= rect.height ? phi : 1 / phi, in: rect)
    }

    private func spiralCenter(in box: CGRect) -> CGPoint {
        let q = 1 / Self.phi
        let f = 1 / (1 + q * q)
        return box.point(self == .spiralBL || self == .spiralTL ? 1 - f : f,
                         self == .spiralTL || self == .spiralTR ? 1 - f : f)
    }

    // At the outer horizontal extremum (t = 0), the spiral extends below its
    // golden rectangle. Start at the first intersection with the bottom edge
    // instead. This angle is independent of frame size, orientation and flips.
    private static let spiralStart: CGFloat = {
        let k = 2 * log(phi) / .pi
        let bottom = 1 / (phi * phi * phi)
        var low: CGFloat = 0
        var high: CGFloat = .pi / 8
        for _ in 0..<40 {
            let t = (low + high) / 2
            let y = exp(-k * t) * (k * cos(t) - sin(t))
            if y > bottom { low = t } else { high = t }
        }
        return high
    }()

    /// Radius shrinks by 1/φ per quarter turn. Transposing the axes for portraits
    /// preserves the named corner without distorting the spiral.
    private func goldenSpiral(in box: CGRect) -> UIBezierPath {
        let q = 1 / Self.phi
        let k = 2 * log(Self.phi) / .pi
        let scale = max(box.width, box.height) / (1 + q * q)
        let center = spiralCenter(in: box)
        let sx: CGFloat = self == .spiralBL || self == .spiralTL ? -1 : 1
        let sy: CGFloat = self == .spiralTL || self == .spiralTR ? -1 : 1
        func point(_ t: CGFloat, tangent: CGFloat = 0) -> CGPoint {
            let r = scale * exp(-k * t)
            let x = r * (-cos(t) - k * sin(t))
            let y = r * (-sin(t) + k * cos(t))
            let u = x + tangent * (-k * x - y)
            let v = y + tangent * (x - k * y)
            let portrait = box.height > box.width
            return CGPoint(x: center.x + sx * (portrait ? v : u), y: center.y + sy * (portrait ? u : v))
        }
        let path = UIBezierPath()
        path.move(to: point(Self.spiralStart))
        let step: CGFloat = .pi / 8
        // Include each tangency as a Bézier knot. Stop before the innermost turns
        // become denser than the guide stroke, especially in the thumbnail.
        for i in 0..<40 {
            let t = i == 0 ? Self.spiralStart : CGFloat(i) * step
            if scale * exp(-k * t) < min(6, scale * 0.1) { break }
            let end = CGFloat(i + 1) * step
            let tangent = (end - t) / 3
            path.addCurve(to: point(end), controlPoint1: point(t, tangent: tangent),
                          controlPoint2: point(end, tangent: -tangent))
        }
        return path
    }
}

private extension CGRect {
    var isDrawable: Bool {
        !isEmpty && !isInfinite && minX.isFinite && minY.isFinite && width.isFinite && height.isFinite
    }
    func point(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: minX + width * x, y: minY + height * y)
    }
    var topLeft: CGPoint { point(0, 0) }
    var topRight: CGPoint { point(1, 0) }
    var bottomLeft: CGPoint { point(0, 1) }
    var bottomRight: CGPoint { point(1, 1) }
}
