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
        case .goldenTriangleLeft: return "黄金三角·左"
        case .goldenTriangleRight: return "黄金三角·右"
        case .triangleUp: return "三角构图"
        case .triangleDown: return "倒三角"
        case .centerCross: return "中心十字"
        case .centerLineV: return "垂直对称"
        case .centerLineH: return "水平对称"
        case .centerCircle: return "中心圆"
        case .sCurve: return "S 曲线"
        case .vanishingLines: return "汇聚线"
        case .horizonUpper: return "地平线·上"
        case .horizonLower: return "地平线·下"
        case .insetFrame: return "框架"
        }
    }
    
    var svgName: String {
        switch self {
        case .off: return "composition_off"
        case .thirds: return "composition_thirds"
        case .phiGrid: return "composition_phi_grid"
        case .goldenSections: return "composition_golden_sections"
        case .spiralBL: return "composition_spiral_bl"
        case .spiralBR: return "composition_spiral_br"
        case .spiralTL: return "composition_spiral_tl"
        case .spiralTR: return "composition_spiral_tr"
        case .diagonals: return "composition_diagonals"
        case .goldenTriangleLeft: return "composition_golden_triangle_l"
        case .goldenTriangleRight: return "composition_golden_triangle_r"
        case .triangleUp: return "composition_triangle_up"
        case .triangleDown: return "composition_triangle_down"
        case .centerCross: return "composition_center_cross"
        case .centerLineV: return "composition_center_v"
        case .centerLineH: return "composition_center_h"
        case .centerCircle: return "composition_center_circle"
        case .sCurve: return "composition_s_curve"
        case .vanishingLines: return "composition_vanishing"
        case .horizonUpper: return "composition_horizon_upper"
        case .horizonLower: return "composition_horizon_lower"
        case .insetFrame: return "composition_inset_frame"
        }
    }
}

extension SCCompositionType: SCToolState {
    public var icon: UIImage? {
        return SCSVGImageLoader.loadSVG(named: svgName, size: CGSize(width: 24, height: 18), tintColor: .white)
    }
    
    public func nextState() -> SCCompositionType { return self }
}

extension SCCompositionType: SCToolOption {
    public var state: SCToolState { return self }
    
    public var previewImage: UIImage? {
        return SCSVGImageLoader.loadSVG(named: svgName, size: CGSize(width: 56, height: 42), tintColor: .white)
    }
    
    public var isSelected: Bool {
        get { return SCCameraSettingsManager.shared.compositionGuideMode == rawValue }
        set { }
    }
}
