import UIKit

final class SCParameterEditorView: UIView {
    let slider = UISlider()
    let reset = UIButton(type: .system)
    private let decrease = UIButton.icon("minus", "减小参数", size: 15)
    private let increase = UIButton.icon("plus", "增大参数", size: 15)
    private let baselineMark = UIView()
    private let selection = UISelectionFeedbackGenerator()
    private var parameter = SCFilterParameter.brightness
    private var reference: Float = 0
    private var lastValue: Float = 0
    private var step: Float { parameter == .presetTemplates ? 1 : parameter.step }
    var onChange: ((Float) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        slider.minimumTrackTintColor = SCConstants.themeColor
        slider.maximumTrackTintColor = .darkGray
        slider.accessibilityIdentifier = "参数值"
        slider.addTarget(self, action: #selector(changed), for: .valueChanged)
        reset.accessibilityIdentifier = "还原参数"
        reset.tintColor = SCConstants.themeColor
        reset.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 17, weight: .semibold)
        reset.setImage(UIImage(systemName: "arrow.counterclockwise", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12, weight: .semibold)), for: .normal)
        baselineMark.backgroundColor = SCConstants.secondary
        baselineMark.layer.cornerRadius = 1
        baselineMark.isUserInteractionEnabled = false
        decrease.onPress { [weak self] in self?.nudge(-1) }
        increase.onPress { [weak self] in self?.nudge(1) }
        [decrease, increase, reset, slider, baselineMark].forEach(addSubview)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let span = min(236, max(0, bounds.width - 16))
        decrease.frame = CGRect(x: bounds.midX - span / 2, y: 0, width: 44, height: 44)
        increase.frame = CGRect(x: bounds.midX + span / 2 - 44, y: 0, width: 44, height: 44)
        reset.frame = CGRect(x: decrease.frame.maxX, y: 0, width: span - 88, height: 44)
        slider.frame = CGRect(x: 20, y: 40, width: max(0, bounds.width - 40), height: 44)
        let track = slider.trackRect(forBounds: slider.bounds)
        let anchor = slider.thumbRect(forBounds: slider.bounds, trackRect: track, value: reference)
        baselineMark.frame = CGRect(x: slider.frame.minX + anchor.midX - 1, y: 83, width: 2, height: 6)
    }

    func configure(_ parameter: SCFilterParameter, value: Float, reference: Float) {
        self.parameter = parameter
        let strength = parameter == .presetTemplates
        slider.minimumValue = strength ? 0 : parameter.minValue
        slider.maximumValue = strength ? 100 : parameter.maxValue
        slider.value = strength ? value : parameter.engineToUi(value)
        self.reference = strength ? 100 : parameter.engineToUi(reference)
        lastValue = slider.value
        slider.accessibilityLabel = strength ? "滤镜强度" : parameter.displayName
        reset.accessibilityLabel = strength ? "还原滤镜强度" : "还原\(parameter.displayName)"
        setNeedsLayout()
        updateValue()
    }

    private func updateValue() {
        let value = slider.value
        let text: String
        switch parameter {
        case .exposure: text = String(format: "%+.1f EV", parameter.uiToEngine(value))
        case .presetTemplates: text = String(format: "%.0f%%", value)
        default: text = String(format: value > 0 && parameter.minValue < 0 ? "%+.0f" : "%.0f", value == 0 ? 0 : value)
        }
        reset.setTitle("  " + text, for: .normal)
        reset.accessibilityValue = text
        slider.accessibilityValue = text
        decrease.isEnabled = value > slider.minimumValue
        increase.isEnabled = value < slider.maximumValue
        baselineMark.backgroundColor = abs(reference - value) < 0.01 ? SCConstants.themeColor : SCConstants.secondary
    }

    private func nudge(_ direction: Float) {
        // Move in single steps even when a preset falls between two ticks.
        let current = slider.value / step
        let target = direction > 0 ? floor(current + 0.0001) + 1 : ceil(current - 0.0001) - 1
        slider.value = target * step
        changed()
    }

    @objc private func changed() {
        let value = round(slider.value / step) * step
        slider.value = value
        guard value != lastValue else { return }
        if (lastValue - reference) * (value - reference) <= 0 && lastValue != reference {
            selection.selectionChanged()
        }
        lastValue = value
        updateValue()
        onChange?(value)
    }
}
