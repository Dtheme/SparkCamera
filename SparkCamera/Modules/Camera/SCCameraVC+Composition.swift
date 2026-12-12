import UIKit

extension SCCameraVC {
    func restoreCompositionGuide() {
        previewView.guide.mode = SCCompositionType(rawValue: settings.compositionGuideMode) ?? .off
        previewView.guide.isGuideVisible = settings.isCompositionGuideVisible
        updateCompositionButton()
    }

    private func applyCompositionGuide(_ mode: SCCompositionType) {
        let guide = previewView.guide
        // Hiding the guide preserves the last shape and orientation for quick recall.
        if mode != .off, mode != guide.mode {
            guide.mode = mode
            settings.compositionGuideMode = mode.rawValue
        }
        let visible = mode != .off
        if guide.isGuideVisible != visible {
            guide.isGuideVisible = visible
            settings.isCompositionGuideVisible = visible
        }
        updateCompositionButton()
        UISelectionFeedbackGenerator().selectionChanged()
    }

    @objc func toggleCompositionGuide() {
        let guide = previewView.guide
        if guide.mode == .off {
            showCompositionPicker()
        } else {
            applyCompositionGuide(guide.isGuideVisible ? .off : guide.mode)
        }
    }

    private func updateCompositionButton() {
        let guide = previewView.guide
        let active = guide.mode != .off && guide.isGuideVisible
        gridButton.accessibilityValue = active ? guide.mode.title : "关闭"
        gridButton.accessibilityHint = guide.mode == .off ? "点按选择构图方式" : "点按切换显隐，长按选择构图方式"
        gridButton.tintColor = active ? SCConstants.themeColor : .white
        gridButton.accessibilityTraits = active ? [.button, .selected] : .button
    }

    @objc func handleGridButtonLongPress(_ gesture: UILongPressGestureRecognizer) {
        guard gesture.state == .began else { return }
        showCompositionPicker()
    }

    func showCompositionPicker() {
        guard compositionPicker == nil, gridButton.isEnabled else { return }
        let guide = previewView.guide
        let picker = SCCompositionPickerView(selected: guide.isGuideVisible ? guide.mode : .off,
                                             remembered: guide.mode)
        picker.onSelect = { [weak self] mode in self?.applyCompositionGuide(mode) }
        picker.onClose = { [weak self] in self?.dismissCompositionPicker() }
        picker.viewfinderSize = { [weak self] in self?.previewView.bounds.size ?? .zero }

        let dismissLayer = UIControl(frame: stage.canvas.bounds)
        dismissLayer.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        dismissLayer.addTarget(self, action: #selector(dismissCompositionPicker), for: .touchUpInside)
        stage.canvas.addSubview(dismissLayer)
        picker.frame = stage.controls.bounds
        picker.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        stage.controls.addSubview(picker)
        compositionPicker = picker
        compositionPickerDismissLayer = dismissLayer
        stage.canvas.accessibilityElementsHidden = true
        picker.alpha = 0
        SCConstants.animate { picker.alpha = 1 }
        UIImpactFeedbackGenerator(style: .light).impactOccurred()
        UIAccessibility.post(notification: .layoutChanged, argument: picker)
    }

    @objc func dismissCompositionPicker() {
        guard let picker = compositionPicker else { return }
        compositionPicker = nil
        compositionPickerDismissLayer?.removeFromSuperview()
        compositionPickerDismissLayer = nil
        stage.canvas.accessibilityElementsHidden = false
        UIView.animate(withDuration: UIAccessibility.isReduceMotionEnabled ? 0 : 0.16,
                       delay: 0, options: [.beginFromCurrentState, .curveEaseOut]) {
            picker.alpha = 0
        } completion: { [weak self] _ in
            picker.removeFromSuperview()
            guard let self, self.compositionPicker == nil, self.visible else { return }
            UIAccessibility.post(notification: .layoutChanged,
                                 argument: self.gridButton.isHidden ? self.brand : self.gridButton)
        }
    }
}
