//
//  SCCompositionGuideView.swift
//  SparkCamera
//
//  Created by dzw on 2026/8/20.
//

import UIKit

/// 构图辅助线覆盖层：以柔和虚线绘制所选构图
public class SCCompositionGuideView: UIView {
    
    var mode: SCCompositionType = .off {
        didSet { refresh() }
    }
    
    var isGuideVisible: Bool = true {
        didSet { refresh() }
    }
    
    public override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }
    
    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }
    
    private func setup() {
        backgroundColor = .clear
        isUserInteractionEnabled = false
        // 尺寸变化时重绘，避免位图拉伸（比例切换动画期间保持清晰）
        contentMode = .redraw
        // 柔和暗影 halo，保证亮场景下线条可辨
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.35
        layer.shadowOffset = .zero
        layer.shadowRadius = 1
        refresh()
    }
    
    private func refresh() {
        isHidden = (mode == .off) || !isGuideVisible
        setNeedsDisplay()
    }
    
    public override func draw(_ rect: CGRect) {
        guard mode != .off else { return }
        UIColor.white.withAlphaComponent(0.6).setStroke()
        for path in mode.paths(in: bounds) {
            path.lineWidth = 1
            path.lineCapStyle = .round
            path.setLineDash([6, 5], count: 2, phase: 0)
            path.stroke()
        }
    }
}
