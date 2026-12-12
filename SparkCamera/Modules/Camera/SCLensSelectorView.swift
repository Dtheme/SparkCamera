import UIKit

final class SCLensSelectorView: UIStackView {
    var onSelect: ((CGFloat) -> Void)?
    private var stops = [CGFloat]()
    private var selected: CGFloat?
    private var buttons = [UIButton]()

    override init(frame: CGRect) {
        super.init(frame: frame)
        distribution = .fillEqually
        backgroundColor = .black.withAlphaComponent(0.56)
        layer.cornerRadius = 22
        isHidden = true
    }
    required init(coder: NSCoder) { fatalError() }

    func update(stops: [CGFloat], zoom: CGFloat) {
        if self.stops != stops {
            self.stops = stops
            isHidden = stops.count < 2
            buttons.forEach { $0.removeFromSuperview() }
            buttons = stops.map { stop in
                let button = UIButton(type: .system)
                button.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 15, weight: .semibold)
                button.onPress { [weak self] in self?.onSelect?(stop) }
                addArrangedSubview(button)
                return button
            }
            selected = nil
        }
        let active = stops.last(where: { $0 <= zoom + 0.01 }) ?? stops.first
        guard active != selected else { return }
        selected = active
        for (button, stop) in zip(buttons, stops) {
            let label = stop == stop.rounded() ? String(format: "%.0f", stop) : String(format: "%.1f", stop)
            button.setTitle(label + (active == stop ? "×" : ""), for: .normal)
            button.tintColor = active == stop ? SCConstants.themeColor : .white
            button.accessibilityLabel = "\(label) 倍"
            button.accessibilityTraits = active == stop ? [.button, .selected] : .button
        }
    }
}
