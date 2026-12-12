import UIKit

final class SCLensSelectorView: UIStackView {
    var onSelect: ((CGFloat) -> Void)?
    private var stops = [CGFloat]()
    private var selected: Int?
    private var displayZoom: CGFloat?
    private var zoom: CGFloat = 1
    private var buttons = [UIButton]()
    private let marker = UIView()

    override init(frame: CGRect) {
        super.init(frame: frame)
        distribution = .fillEqually
        semanticContentAttribute = .forceLeftToRight
        backgroundColor = UIColor { traits in
            UIColor(white: 0, alpha: traits.accessibilityContrast == .high ? 0.95 : 0.72)
        }
        layer.cornerRadius = 22
        marker.backgroundColor = SCConstants.themeColor
        marker.isUserInteractionEnabled = false
        addSubview(marker)
        isHidden = true
    }

    required init(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        sendSubviewToBack(marker)
        positionMarker()
    }

    private func positionMarker() {
        guard let selected else { return }
        let frame = buttons[selected].frame.insetBy(dx: 3, dy: 4)
        guard !frame.isEmpty else { return }
        marker.frame = frame
        marker.layer.cornerRadius = min(frame.width, frame.height) / 2
    }

    private func label(_ number: CGFloat) -> String {
        let rounded = (number * 10).rounded() / 10
        return String(format: rounded == rounded.rounded() ? "%.0f" : "%.1f", rounded)
    }

    func update(stops: [CGFloat], zoom: CGFloat) {
        guard let first = stops.first, zoom.isFinite, zoom > 0 else {
            isHidden = true
            return
        }
        // A single camera still needs a way back to its native framing after pinching.
        self.zoom = zoom
        let hide = stops.count == 1 && abs(zoom - first) < 0.01
        let wasVisible = !isHidden && window != nil
        if isHidden != hide { isHidden = hide }
        if self.stops != stops {
            self.stops = stops
            selected = nil
            buttons.forEach { $0.removeFromSuperview() }
            buttons = stops.map { stop in
                // Custom titles update without the system crossfade on each pinch tick.
                let button = UIButton(type: .custom)
                button.isPointerInteractionEnabled = true
                button.titleLabel?.font = UIFontMetrics(forTextStyle: .footnote).scaledFont(
                    for: .monospacedDigitSystemFont(ofSize: 14, weight: .semibold), maximumPointSize: 18)
                button.titleLabel?.adjustsFontForContentSizeCategory = true
                button.titleLabel?.adjustsFontSizeToFitWidth = true
                button.titleLabel?.minimumScaleFactor = 0.72
                button.accessibilityIdentifier = "焦段 \(label(stop))×"
                button.accessibilityLabel = "\(label(stop)) 倍"
                button.onPress { [weak self] in
                    guard let self, abs(self.zoom - stop) > 0.001 else { return }
                    UISelectionFeedbackGenerator().selectionChanged()
                    self.onSelect?(stop)
                }
                addArrangedSubview(button)
                return button
            }
        }
        let active = stops.lastIndex(where: { $0 <= zoom + 0.001 }) ?? 0
        let display = (zoom * 10).rounded() / 10
        guard active != selected || displayZoom != display else { return }
        let previous = selected
        selected = active
        displayZoom = display
        for (index, button) in buttons.enumerated() where previous == nil || index == active || index == previous {
            let current = index == active
            let number = label(current ? display : stops[index])
            button.setTitle(number + (current ? "×" : ""), for: .normal)
            let color: UIColor = current ? .black : .white
            button.setTitleColor(color, for: .normal)
            button.setTitleColor(color.withAlphaComponent(0.55), for: .highlighted)
            button.accessibilityTraits = current ? [.button, .selected] : .button
            button.accessibilityValue = current ? "当前 \(number) 倍" : nil
            button.accessibilityHint = current && display != stops[index] ? "点按回到 \(label(stops[index])) 倍" : nil
        }
        if wasVisible, let previous, previous != active {
            SCConstants.animate { self.positionMarker() }
        } else if previous == nil {
            setNeedsLayout()
        }
    }
}
