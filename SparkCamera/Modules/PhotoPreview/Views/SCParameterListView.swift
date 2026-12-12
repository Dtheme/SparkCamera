import UIKit

/// Pin the route back to the preset strip while the adjustments scroll independently.
final class SCParameterListView: UIView {
    var onSelect: ((SCFilterParameter) -> Void)?
    var onReset: ((SCFilterParameter) -> Void)?
    var onStrength: (() -> Void)?
    private let scroller = UIScrollView()
    private let separator = UIView()
    private let strength = UIButton(type: .system)
    private var buttons = [UIButton]()
    private var active: UIButton?
    private var lastSize = CGSize.zero

    override init(frame: CGRect) {
        super.init(frame: frame)
        scroller.showsHorizontalScrollIndicator = false
        scroller.contentInsetAdjustmentBehavior = .never
        scroller.delaysContentTouches = false
        addSubview(scroller)
        separator.backgroundColor = .white.withAlphaComponent(0.2)
        addSubview(separator)
        for (index, parameter) in SCFilterParameter.allCases.enumerated() {
            let button = makeButton(parameter == .presetTemplates ? "滤镜" : parameter.displayName)
            button.tag = index
            button.accessibilityIdentifier = parameter.displayName
            button.onPress { [weak self] in self?.onSelect?(parameter) }
            button.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(reset(_:))))
            button.accessibilityCustomActions = [UIAccessibilityCustomAction(name: parameter == .presetTemplates ? "还原色彩" : "还原参数") { [weak self] _ in
                self?.onReset?(parameter)
                return true
            }]
            if index == 0 { addSubview(button) } else { scroller.addSubview(button) }
            buttons.append(button)
        }
        decorate(strength, title: "强度")
        strength.accessibilityIdentifier = "滤镜强度"
        strength.accessibilityHint = "调整滤镜，保留单独修改的参数"
        strength.onPress { [weak self] in self?.onStrength?() }
        strength.isHidden = true
        scroller.addSubview(strength)
    }

    required init?(coder: NSCoder) { fatalError() }

    private func makeButton(_ title: String) -> UIButton {
        let button = UIButton(type: .system)
        decorate(button, title: title)
        return button
    }

    private func decorate(_ button: UIButton, title: String) {
        button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
        button.setTitle(title, for: .normal)
        button.tintColor = SCConstants.secondary
        for tag in [101, 102] {
            let mark = UIView()
            mark.tag = tag
            mark.isHidden = true
            mark.backgroundColor = SCConstants.themeColor
            mark.layer.cornerRadius = tag == 101 ? 1 : 2
            mark.isUserInteractionEnabled = false
            button.addSubview(mark)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset: CGFloat = 63
        buttons[0].frame = CGRect(x: 4, y: 0, width: inset - 6, height: bounds.height)
        separator.frame = CGRect(x: inset, y: bounds.midY - 8, width: 1, height: 16)
        scroller.frame = CGRect(x: inset + 1, y: 0, width: max(0, bounds.width - inset - 1), height: bounds.height)
        var x: CGFloat = 2
        for button in [strength] + buttons.dropFirst() where !button.isHidden {
            let width = max(52, button.intrinsicContentSize.width + 22)
            button.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
            x += width
        }
        for button in buttons + [strength] {
            button.viewWithTag(101)?.frame = CGRect(x: button.bounds.midX - 8, y: bounds.height - 6, width: 16, height: 2)
            button.viewWithTag(102)?.frame = CGRect(x: button.bounds.width - 10, y: 9, width: 4, height: 4)
        }
        scroller.contentSize = CGSize(width: x + 6, height: bounds.height)
        if lastSize != bounds.size {
            lastSize = bounds.size
            reveal(animated: false)
        }
    }

    private func reveal(animated: Bool) {
        guard let active else { return }
        let target = active === buttons.first ? 0 : active.frame.midX - scroller.bounds.midX + scroller.contentOffset.x
        let x = min(max(0, scroller.contentSize.width - scroller.bounds.width), max(0, target))
        scroller.setContentOffset(CGPoint(x: x, y: 0), animated: animated && !UIAccessibility.isReduceMotionEnabled)
    }

    func refresh(selected: SCFilterParameter, edit: SCEditHistory.Edit, strengthMode: Bool) {
        let previous = active
        active = strengthMode ? strength : buttons.first { SCFilterParameter.allCases[$0.tag] == selected }
        let layoutChanged = strength.isHidden == edit.canBlend
        strength.isHidden = !edit.canBlend
        for button in buttons + [strength] {
            let selected = button === active
            let changed = button === strength ? edit.strength != 100 : edit.modified.contains(SCFilterParameter.allCases[button.tag])
            button.tintColor = selected ? SCConstants.themeColor : changed ? .white : SCConstants.secondary
            button.accessibilityTraits = selected ? [.selected, .button] : .button
            button.accessibilityValue = button === strength ? "\(edit.strength)%" : changed ? "已调整" : nil
            button.viewWithTag(101)?.isHidden = !selected
            button.viewWithTag(102)?.isHidden = !changed
        }
        if layoutChanged { setNeedsLayout(); layoutIfNeeded() }
        if layoutChanged || active !== previous { reveal(animated: previous != nil) }
    }

    @objc private func reset(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let index = press.view?.tag else { return }
        onReset?(SCFilterParameter.allCases[index])
    }
}
