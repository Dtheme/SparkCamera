import UIKit

final class SCParameterEditorView: UIView {
    let slider = UISlider()
    let reset = UIButton.icon("arrow.counterclockwise", "还原参数", size: 16)
    private let valueLabel = UILabel()
    var onChange: ((Float) -> Void)?
    private var parameter = SCFilterParameter.brightness

    override init(frame: CGRect) {
        super.init(frame: frame)
        valueLabel.font = .monospacedDigitSystemFont(ofSize: 18, weight: .semibold)
        valueLabel.textColor = SCConstants.themeColor
        valueLabel.textAlignment = .center
        slider.minimumTrackTintColor = SCConstants.themeColor
        slider.maximumTrackTintColor = .darkGray
        slider.accessibilityIdentifier = "参数值"
        slider.addTarget(self, action: #selector(changed), for: .valueChanged)
        addSubview(valueLabel)
        addSubview(slider)
        addSubview(reset)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        valueLabel.frame = CGRect(x: 44, y: 0, width: bounds.width - 88, height: 42)
        reset.frame = CGRect(x: bounds.width - 56, y: 0, width: 44, height: 44)
        slider.frame = CGRect(x: 22, y: 42, width: bounds.width - 44, height: 44)
    }

    func configure(_ parameter: SCFilterParameter, value: Float) {
        self.parameter = parameter
        slider.minimumValue = parameter.minValue
        slider.maximumValue = parameter.maxValue
        slider.value = parameter.engineToUi(value)
        slider.accessibilityLabel = parameter.displayName
        updateValue()
    }

    private func updateValue() {
        let text = parameter == .exposure
            ? String(format: "%+.1f EV", parameter.uiToEngine(slider.value))
            : String(format: "%.0f", slider.value)
        valueLabel.text = text
        slider.accessibilityValue = text
    }

    @objc private func changed() {
        let value = round(slider.value / parameter.step) * parameter.step
        slider.value = value
        updateValue()
        onChange?(value)
    }
}
