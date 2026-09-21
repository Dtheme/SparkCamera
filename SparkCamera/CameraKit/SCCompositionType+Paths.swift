//
//  SCCompositionType+Paths.swift
//  SparkCamera
//
//  Created by dzw on 2026/8/20.
//

import UIKit

extension SCCompositionType {
    
    /// 生成该构图在指定区域内的辅助线路径
    func paths(in rect: CGRect) -> [UIBezierPath] {
        let w = rect.width
        let h = rect.height
        guard w > 0, h > 0 else { return [] }
        
        switch self {
        case .off:
            return []
        case .thirds:
            return Self.grid(rect, xs: [1.0/3, 2.0/3], ys: [1.0/3, 2.0/3])
        case .phiGrid:
            return Self.grid(rect, xs: [0.382, 0.618], ys: [0.382, 0.618])
        case .goldenSections:
            return [Self.goldenSubdivision(rect, mirrorX: false, mirrorY: false).cuts]
        case .spiralBR:
            return [Self.goldenSubdivision(rect, mirrorX: false, mirrorY: false).arc]
        case .spiralBL:
            return [Self.goldenSubdivision(rect, mirrorX: true, mirrorY: false).arc]
        case .spiralTR:
            return [Self.goldenSubdivision(rect, mirrorX: false, mirrorY: true).arc]
        case .spiralTL:
            return [Self.goldenSubdivision(rect, mirrorX: true, mirrorY: true).arc]
        case .diagonals:
            return [Self.line(rect.topLeft, rect.bottomRight),
                    Self.line(rect.topRight, rect.bottomLeft)]
        case .goldenTriangleLeft:
            return Self.goldenTriangle(rect, from: rect.bottomLeft, to: rect.topRight,
                                       feet: [rect.topLeft, rect.bottomRight])
        case .goldenTriangleRight:
            return Self.goldenTriangle(rect, from: rect.topLeft, to: rect.bottomRight,
                                       feet: [rect.topRight, rect.bottomLeft])
        case .triangleUp:
            return [Self.polygon([CGPoint(x: rect.midX, y: rect.minY), rect.bottomRight, rect.bottomLeft])]
        case .triangleDown:
            return [Self.polygon([rect.topLeft, rect.topRight, CGPoint(x: rect.midX, y: rect.maxY)])]
        case .centerCross:
            return Self.grid(rect, xs: [0.5], ys: [0.5])
        case .centerLineV:
            return Self.grid(rect, xs: [0.5], ys: [])
        case .centerLineH:
            return Self.grid(rect, xs: [], ys: [0.5])
        case .centerCircle:
            let d = min(w, h) / 1.5
            return [UIBezierPath(ovalIn: CGRect(x: rect.midX - d/2, y: rect.midY - d/2, width: d, height: d))]
        case .sCurve:
            let path = UIBezierPath()
            path.move(to: CGPoint(x: rect.minX + 0.65*w, y: rect.minY + 0.02*h))
            path.addCurve(to: CGPoint(x: rect.minX + 0.35*w, y: rect.minY + 0.98*h),
                          controlPoint1: CGPoint(x: rect.minX + 0.05*w, y: rect.minY + 0.35*h),
                          controlPoint2: CGPoint(x: rect.minX + 0.95*w, y: rect.minY + 0.65*h))
            return [path]
        case .vanishingLines:
            let center = CGPoint(x: rect.midX, y: rect.midY)
            let anchors = [rect.topLeft, rect.topRight, rect.bottomLeft, rect.bottomRight,
                           CGPoint(x: rect.midX, y: rect.minY), CGPoint(x: rect.midX, y: rect.maxY)]
            return anchors.map { Self.line($0, center) } + Self.grid(rect, xs: [], ys: [0.5])
        case .horizonUpper:
            return Self.grid(rect, xs: [], ys: [1.0/3])
        case .horizonLower:
            return Self.grid(rect, xs: [], ys: [2.0/3])
        case .insetFrame:
            let inset = min(w, h) * 0.1
            return [UIBezierPath(roundedRect: rect.insetBy(dx: inset, dy: inset), cornerRadius: 6)]
        }
    }
    
    // MARK: - 基础构造器
    
    private static func line(_ from: CGPoint, _ to: CGPoint) -> UIBezierPath {
        let path = UIBezierPath()
        path.move(to: from)
        path.addLine(to: to)
        return path
    }
    
    private static func polygon(_ points: [CGPoint]) -> UIBezierPath {
        let path = UIBezierPath()
        guard let first = points.first else { return path }
        path.move(to: first)
        points.dropFirst().forEach { path.addLine(to: $0) }
        path.close()
        return path
    }
    
    /// 按比例位置生成纵横分割线
    private static func grid(_ rect: CGRect, xs: [CGFloat], ys: [CGFloat]) -> [UIBezierPath] {
        var paths: [UIBezierPath] = []
        for x in xs {
            let px = rect.minX + rect.width * x
            paths.append(line(CGPoint(x: px, y: rect.minY), CGPoint(x: px, y: rect.maxY)))
        }
        for y in ys {
            let py = rect.minY + rect.height * y
            paths.append(line(CGPoint(x: rect.minX, y: py), CGPoint(x: rect.maxX, y: py)))
        }
        return paths
    }
    
    /// 黄金三角：主对角线 + 另两角到对角线的垂足连线
    private static func goldenTriangle(_ rect: CGRect, from a: CGPoint, to b: CGPoint, feet corners: [CGPoint]) -> [UIBezierPath] {
        var paths = [line(a, b)]
        for corner in corners {
            paths.append(line(corner, perpendicularFoot(of: corner, lineFrom: a, to: b)))
        }
        return paths
    }
    
    /// 点到直线的垂足
    private static func perpendicularFoot(of p: CGPoint, lineFrom a: CGPoint, to b: CGPoint) -> CGPoint {
        let abx = b.x - a.x, aby = b.y - a.y
        let lengthSquared = abx*abx + aby*aby
        guard lengthSquared > 0 else { return a }
        let t = ((p.x - a.x)*abx + (p.y - a.y)*aby) / lengthSquared
        return CGPoint(x: a.x + t*abx, y: a.y + t*aby)
    }
    
    /// 在目标区域内居中内接一个标准黄金矩形（比例 φ:1，方向随画幅），
    /// 螺旋据此构建，保证形状标准且几乎填满画幅。
    private static func goldenRect(in rect: CGRect) -> CGRect {
        let phi: CGFloat = (1 + sqrt(5)) / 2
        let width: CGFloat
        let height: CGFloat
        if rect.height >= rect.width {
            height = min(rect.height, rect.width * phi)
            width = height / phi
        } else {
            width = min(rect.width, rect.height * phi)
            height = width / phi
        }
        return CGRect(x: rect.midX - width / 2, y: rect.midY - height / 2, width: width, height: height)
    }
    
    /// 黄金矩形递归分割：在目标区域内直接循环切出正方形（左→上→右→下），
    /// 每步产生一条四分之一圆弧（螺旋本体）与一条切割边（黄金矩形网格）。
    /// 在内接的标准黄金矩形上切分，正方形是真正的正方形、圆弧是真正的圆弧，
    /// 螺旋不随画幅比例畸变，也不会因非黄金比例过早退化。
    /// 规范方向（不镜像）的旋涡眼位于右下区域。
    private static func goldenSubdivision(_ rect: CGRect, mirrorX: Bool, mirrorY: Bool) -> (arc: UIBezierPath, cuts: UIBezierPath) {
        let base = goldenRect(in: rect)
        var rc = CGRect(origin: .zero, size: base.size)
        let arc = UIBezierPath()
        let cuts = UIBezierPath()
        
        // 起始切割方向需与画幅朝向匹配，否则首刀会把矩形切空
        var step = rc.width >= rc.height ? 0 : 1
        var angle = rc.width >= rc.height ? CGFloat.pi : CGFloat.pi * 1.5
        
        for _ in 0..<8 {
            let s = min(rc.width, rc.height)
            guard s > 1 else { break }
            
            let center: CGPoint
            switch step % 4 {
            case 0:  // 切左侧正方形
                center = CGPoint(x: rc.minX + s, y: rc.minY + s)
                cuts.move(to: CGPoint(x: rc.minX + s, y: rc.minY))
                cuts.addLine(to: CGPoint(x: rc.minX + s, y: rc.maxY))
                rc.origin.x += s; rc.size.width -= s
            case 1:  // 切顶部正方形
                center = CGPoint(x: rc.minX, y: rc.minY + s)
                cuts.move(to: CGPoint(x: rc.minX, y: rc.minY + s))
                cuts.addLine(to: CGPoint(x: rc.maxX, y: rc.minY + s))
                rc.origin.y += s; rc.size.height -= s
            case 2:  // 切右侧正方形
                center = CGPoint(x: rc.maxX - s, y: rc.maxY - s)
                cuts.move(to: CGPoint(x: rc.maxX - s, y: rc.minY))
                cuts.addLine(to: CGPoint(x: rc.maxX - s, y: rc.maxY))
                rc.size.width -= s
            default: // 切底部正方形
                center = CGPoint(x: rc.maxX, y: rc.maxY - s)
                cuts.move(to: CGPoint(x: rc.minX, y: rc.maxY - s))
                cuts.addLine(to: CGPoint(x: rc.maxX, y: rc.maxY - s))
                rc.size.height -= s
            }
            arc.addArc(withCenter: center, radius: s, startAngle: angle, endAngle: angle + .pi/2, clockwise: true)
            angle += .pi/2
            step += 1
        }
        
        var transform = CGAffineTransform(translationX: base.minX, y: base.minY)
        if mirrorX {
            transform = transform.translatedBy(x: base.width, y: 0).scaledBy(x: -1, y: 1)
        }
        if mirrorY {
            transform = transform.translatedBy(x: 0, y: base.height).scaledBy(x: 1, y: -1)
        }
        arc.apply(transform)
        cuts.apply(transform)
        return (arc, cuts)
    }
}

private extension CGRect {
    var topLeft: CGPoint { CGPoint(x: minX, y: minY) }
    var topRight: CGPoint { CGPoint(x: maxX, y: minY) }
    var bottomLeft: CGPoint { CGPoint(x: minX, y: maxY) }
    var bottomRight: CGPoint { CGPoint(x: maxX, y: maxY) }
}
