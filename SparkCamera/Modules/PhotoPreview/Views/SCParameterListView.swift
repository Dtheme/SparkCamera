import UIKit

final class SCParameterListView: UIScrollView {
    var onSelect: ((SCFilterParameter) -> Void)?
    var onReset: ((SCFilterParameter) -> Void)?
    private var buttons = [UIButton]()

    override init(frame: CGRect) {
        super.init(frame: frame)
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        delaysContentTouches = false
        for (index, parameter) in SCFilterParameter.allCases.enumerated() {
            let button = UIButton(type: .system)
            button.tag = index
            button.titleLabel?.font = .systemFont(ofSize: 15, weight: .medium)
            button.setTitle(parameter.displayName, for: .normal)
            button.accessibilityIdentifier = parameter.displayName
            button.onPress { [weak self] in self?.onSelect?(parameter) }
            button.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(reset(_:))))
            addSubview(button)
            buttons.append(button)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        var x: CGFloat = 6
        for button in buttons {
            let width = max(54, button.intrinsicContentSize.width + 22)
            button.frame = CGRect(x: x, y: 0, width: width, height: bounds.height)
            x += width
        }
        contentSize = CGSize(width: x + 6, height: bounds.height)
    }

    func refresh(selected: SCFilterParameter, modified: Set<SCFilterParameter>, scroll: Bool) {
        for (button, parameter) in zip(buttons, SCFilterParameter.allCases) {
            let active = parameter == selected
            let changed = modified.contains(parameter)
            button.tintColor = active ? SCConstants.themeColor : changed ? .white : SCConstants.secondary
            button.accessibilityTraits = active ? [.selected, .button] : .button
            button.accessibilityValue = changed ? "已调整" : nil
            button.setTitle(parameter.displayName + (changed ? "·" : ""), for: .normal)
            if active && scroll { scrollRectToVisible(button.frame, animated: !UIAccessibility.isReduceMotionEnabled) }
        }
        setNeedsLayout()
    }

    @objc private func reset(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, let index = press.view?.tag else { return }
        onReset?(SCFilterParameter.allCases[index])
    }
}
