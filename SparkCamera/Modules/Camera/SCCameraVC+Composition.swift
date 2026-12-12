//
//  SCCameraVC+Composition.swift
//  SparkCamera
//
//  Created by dzw on 2026/8/20.
//

import UIKit
import SwiftMessages

// MARK: - 构图辅助线
extension SCCameraVC {
    
    /// 启动时恢复持久化的构图状态
    func restoreCompositionGuide() {
        let mode = SCCompositionType(rawValue: SCCameraSettingsManager.shared.compositionGuideMode) ?? .off
        previewView.guide.mode = mode
        previewView.guide.isGuideVisible = SCCameraSettingsManager.shared.isCompositionGuideVisible
        updateCompositionButton()
    }
    
    /// 应用构图选择（工具栏选项与快捷面板共用入口）
    /// - Parameter announce: 是否弹出顶部提示。快捷面板连续切换时关闭，避免提示条刷屏
    func applyCompositionGuide(_ mode: SCCompositionType, announce: Bool = true) {
        previewView.guide.mode = mode
        SCCameraSettingsManager.shared.compositionGuideMode = mode.rawValue
        if mode != .off {
            // 选中新构图时强制可见
            previewView.guide.isGuideVisible = true
            SCCameraSettingsManager.shared.isCompositionGuideVisible = true
        }
        updateCompositionButton()
        
        compositionPicker?.updateSelection(mode)
        
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        if announce {
            SwiftMessages.showSuccessMessage(mode == .off ? "构图辅助线已关闭" : "构图辅助线：\(mode.title)")
        }
    }
    
    /// 快捷开关（顶部按钮）：未选构图时应用三分法，否则切换显隐
    @objc func toggleCompositionGuide() {
        if previewView.guide.mode == .off {
            applyCompositionGuide(.thirds)
            return
        }
        
        let visible = !previewView.guide.isGuideVisible
        previewView.guide.isGuideVisible = visible
        SCCameraSettingsManager.shared.isCompositionGuideVisible = visible
        updateCompositionButton()
        
        let generator = UIImpactFeedbackGenerator(style: .light)
        generator.impactOccurred()
        SwiftMessages.showSuccessMessage(visible ? "辅助线已显示" : "辅助线已隐藏")
    }
    
    private func updateCompositionButton() {
        let active = previewView.guide.mode != .off && previewView.guide.isGuideVisible
        gridButton.accessibilityValue = active ? previewView.guide.mode.title : "关闭"
        gridButton.tintColor = active ? SCConstants.themeColor : .white
    }
    
    // MARK: - 快捷选择面板
    
    /// 长按顶部网格按钮：在按钮下方弹出构图快捷面板
    @objc func handleGridButtonLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        if compositionPicker != nil {
            dismissCompositionPicker()
            return
        }
        showCompositionPicker()
    }
    
    func showCompositionPicker() {
        let picker = SCCompositionPickerView(selected: previewView.guide.mode)
        picker.onSelect = { [weak self] mode in
            // 面板上的高亮与画面辅助线已是即时反馈，无需再弹提示
            self?.applyCompositionGuide(mode, announce: false)
        }
        
        // 点击面板以外任意位置关闭
        let dismissLayer = UIControl()
        dismissLayer.addTarget(self, action: #selector(dismissCompositionPicker), for: .touchUpInside)
        stage.canvas.addSubview(dismissLayer)
        stage.canvas.addSubview(picker)
        
        dismissLayer.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        picker.snp.makeConstraints { make in
            make.top.equalTo(gridButton.snp.bottom).offset(8)
            make.width.equalTo(SCCompositionPickerView.Metrics.width).priority(.high)
            make.height.equalTo(SCCompositionPickerView.Metrics.height(for: SCCompositionType.allCases.count)).priority(.high)
            make.bottom.lessThanOrEqualToSuperview().offset(-4)
            // 以按钮为中心，但不越过屏幕右边界
            make.centerX.equalTo(gridButton).priority(.high)
            make.right.lessThanOrEqualTo(stage.canvas.safeAreaLayoutGuide).offset(-12)
            make.left.greaterThanOrEqualTo(stage.canvas.safeAreaLayoutGuide).offset(12)
        }
        
        compositionPicker = picker
        compositionPickerDismissLayer = dismissLayer
        
        // 从按钮方向展开
        view.layoutIfNeeded()
        picker.scrollToSelected()
        picker.alpha = 0
        picker.transform = UIAccessibility.isReduceMotionEnabled ? .identity : CGAffineTransform(scaleX: 0.9, y: 0.9)
        UIView.animate(withDuration: 0.22, delay: 0, usingSpringWithDamping: 0.85,
                       initialSpringVelocity: 0, options: .curveEaseOut) {
            picker.alpha = 1
            picker.transform = .identity
        }
        
        UIImpactFeedbackGenerator(style: .medium).impactOccurred()
    }
    
    @objc func dismissCompositionPicker() {
        guard let picker = compositionPicker else { return }
        let dismissLayer = compositionPickerDismissLayer
        compositionPicker = nil
        compositionPickerDismissLayer = nil
        
        UIView.animate(withDuration: 0.18, animations: {
            picker.alpha = 0
            picker.transform = UIAccessibility.isReduceMotionEnabled ? .identity : CGAffineTransform(scaleX: 0.9, y: 0.9)
        }, completion: { _ in
            picker.removeFromSuperview()
            dismissLayer?.removeFromSuperview()
        })
    }
}
