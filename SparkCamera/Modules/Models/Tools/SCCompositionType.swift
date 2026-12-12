//
//  SCCompositionType.swift
//  SparkCamera
//
//  Created by dzw on 2026/8/20.
//

import UIKit

/// 构图辅助线类型
public enum SCCompositionType: Int, CaseIterable {
    case off = 0
    // 网格类
    case thirds
    case phiGrid
    case goldenSections
    // 螺旋类（黄金螺旋曲线，四方向）
    case spiralBL
    case spiralBR
    case spiralTL
    case spiralTR
    // 对角/三角类
    case diagonals
    case goldenTriangleLeft
    case goldenTriangleRight
    case triangleUp
    case triangleDown
    // 中心/对称类
    case centerCross
    case centerLineV
    case centerLineH
    case centerCircle
    // 引导线类
    case sCurve
    case vanishingLines
    case horizonUpper
    case horizonLower
    // 框架类
    case insetFrame
    // 已保存的 rawValue 需要保持稳定，新增变体仅在末尾追加。
    case sCurveMirrored

    public var title: String {
        switch self {
        case .off: return "关闭"
        case .thirds: return "三分法"
        case .phiGrid: return "黄金分割"
        case .goldenSections: return "黄金矩形"
        case .spiralBL: return "螺旋·左下"
        case .spiralBR: return "螺旋·右下"
        case .spiralTL: return "螺旋·左上"
        case .spiralTR: return "螺旋·右上"
        case .diagonals: return "对角线"
        case .goldenTriangleLeft: return "黄金三角 ↗"
        case .goldenTriangleRight: return "黄金三角 ↘"
        case .triangleUp: return "三角构图"
        case .triangleDown: return "倒三角"
        case .centerCross: return "中心十字"
        case .centerLineV: return "垂直对称"
        case .centerLineH: return "水平对称"
        case .centerCircle: return "中心圆"
        case .sCurve: return "S 曲线·左"
        case .sCurveMirrored: return "S 曲线·右"
        case .vanishingLines: return "汇聚线"
        case .horizonUpper: return "地平线·上"
        case .horizonLower: return "地平线·下"
        case .insetFrame: return "框架"
        }
    }

    /// Each family occupies one slot. Its thumbnail reflects the last orientation chosen.
    static let families: [SCCompositionType] = [
        .off, .thirds, .phiGrid, .spiralBR, .horizonLower, .vanishingLines, .diagonals,
        .goldenTriangleLeft, .sCurve, .triangleUp, .centerCross, .centerLineV,
        .centerLineH, .centerCircle, .goldenSections, .insetFrame
    ]

    var orientations: [SCCompositionType] {
        switch self {
        case .spiralBL, .spiralBR, .spiralTL, .spiralTR: return [.spiralBR, .spiralBL, .spiralTL, .spiralTR]
        case .goldenTriangleLeft, .goldenTriangleRight: return [.goldenTriangleLeft, .goldenTriangleRight]
        case .triangleUp, .triangleDown: return [.triangleUp, .triangleDown]
        case .horizonLower, .horizonUpper: return [.horizonLower, .horizonUpper]
        case .sCurve, .sCurveMirrored: return [.sCurve, .sCurveMirrored]
        default: return [self]
        }
    }

    var family: SCCompositionType { orientations[0] }

    var familyTitle: String {
        switch family {
        case .spiralBR: return "黄金螺旋"
        case .goldenTriangleLeft: return "黄金三角"
        case .triangleUp: return "三角形"
        case .horizonLower: return "地平线"
        case .sCurve: return "S 曲线"
        default: return title
        }
    }

    var advice: String {
        switch self {
        case .off: return "选择一种构图，取景框会同步预览。"
        case .thirds: return "把眼睛放在上方交点，朝视线方向留白。"
        case .phiGrid: return "主体靠近内侧交点，四周多留一些环境。"
        case .goldenSections: return "大格留给环境，小格安排主体和细节。"
        case .spiralBL, .spiralBR, .spiralTL, .spiralTR: return "主体放在螺旋中心，让曲线引导视线。"
        case .horizonUpper: return "让远处地平线贴线，突出前景的纹理。"
        case .horizonLower: return "把地平线放低，多留天空和云层。"
        case .sCurve, .sCurveMirrored: return "从近处开始，让河流或小路沿曲线延伸。"
        case .diagonals: return "让人物的动作或物体边缘顺着斜线展开。"
        case .goldenTriangleLeft, .goldenTriangleRight: return "让主要线条贴着长斜线，主体靠近交点。"
        case .triangleUp: return "把最高点对准顶角，底部两端放置陪体。"
        case .triangleDown: return "用上方的树枝或建筑把视线引向下方。"
        case .centerCross: return "让主体的视觉中心对准十字交点。"
        case .centerLineV: return "对齐建筑中轴，让左右两侧保持平衡。"
        case .centerLineH: return "水面与倒影的交界对齐横线。"
        case .centerCircle: return "让花朵或圆形物体的轮廓贴近圆环。"
        case .vanishingLines: return "让道路两侧的边缘汇聚到标记处。"
        case .insetFrame: return "用门窗围住主体，让边缘留出呼吸空间。"
        }
    }

    /// Draw the exact same geometry in the chooser, including flips and mirrored spirals.
    func diagram(size: CGSize) -> UIImage {
        let thickness: CGFloat = size.width < 30 ? 1 : 1.25
        return UIGraphicsImageRenderer(size: size).image { _ in
            let rect = CGRect(origin: .zero, size: size).insetBy(dx: thickness, dy: thickness)
            let path = UIBezierPath(rect: rect)
            for component in paths(in: rect) { path.append(component) }
            if self == .off {
                path.move(to: CGPoint(x: rect.minX, y: rect.minY))
                path.addLine(to: CGPoint(x: rect.maxX, y: rect.maxY))
            }
            UIColor.white.setStroke()
            path.lineWidth = thickness
            path.lineJoinStyle = .round
            path.stroke()
        }.withRenderingMode(.alwaysTemplate)
    }
}

extension SCCompositionType: SCToolState {
    public var icon: UIImage? { diagram(size: CGSize(width: 24, height: 18)) }

    public func nextState() -> SCCompositionType {
        let group = orientations
        guard let i = group.firstIndex(of: self) else { return self }
        return group[(i + 1) % group.count]
    }
}

extension SCCompositionType: SCToolOption {
    public var state: SCToolState { self }
    public var previewImage: UIImage? { diagram(size: CGSize(width: 48, height: 36)) }
    public var isSelected: Bool {
        get {
            let settings = SCCameraSettingsManager.shared
            return (settings.isCompositionGuideVisible ? settings.compositionGuideMode : 0) == rawValue
        }
        set { }
    }
}
