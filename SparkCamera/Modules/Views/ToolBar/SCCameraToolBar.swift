import UIKit

/// Use system menus so a resize cannot leave detached option views over the shutter.
final class SCCameraToolBar: UIView {
    var onSelect: ((SCToolType, SCToolState) -> Void)?
    var onExposure: ((Float, Bool) -> Void)?
    private let types: [SCToolType] = [.ratio, .timer, .exposure, .whiteBalance, .iso, .shutterSpeed]
    private var buttons: [SCToolType: UIButton] = [:]
    private let exposure = UISlider()
    private let value = UILabel()
    private let done = UIButton.icon("checkmark", "完成曝光调整")
    private let stack = UIScrollView()
    var wide = false { didSet { if oldValue != wide { setNeedsLayout() } } }

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.showsHorizontalScrollIndicator = false
        stack.delaysContentTouches = false
        stack.contentInsetAdjustmentBehavior = .never
        addSubview(stack)
        let symbols = ["aspectratio", "timer", "plusminus.circle", "sun.max", "camera.aperture", "stopwatch"]
        for (type, symbol) in zip(types, symbols) {
            let button = UIButton.icon(symbol, type.defaultTitle)
            var config = UIButton.Configuration.plain()
            config.image = button.image(for: .normal)
            config.imagePlacement = .top
            config.imagePadding = 5
            config.contentInsets = .zero
            config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { incoming in
                var outgoing = incoming
                outgoing.font = .monospacedDigitSystemFont(ofSize: 11, weight: .medium)
                return outgoing
            }
            button.configuration = config
            if type == .exposure { button.onPress { [weak self] in self?.showSlider(true) } }
            else { button.showsMenuAsPrimaryAction = true }
            stack.addSubview(button)
            buttons[type] = button
        }
        value.font = .monospacedDigitSystemFont(ofSize: 13, weight: .semibold)
        value.textColor = SCConstants.themeColor
        value.textAlignment = .center
        exposure.minimumTrackTintColor = SCConstants.themeColor
        exposure.accessibilityLabel = "曝光补偿"
        exposure.addTarget(self, action: #selector(updateExposure), for: .valueChanged)
        exposure.addTarget(self, action: #selector(finishExposure), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        done.tintColor = SCConstants.themeColor
        done.onPress { [weak self] in self?.finishExposure(); self?.showSlider(false) }
        [exposure, value, done].forEach(addSubview)
        showSlider(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        stack.frame = bounds
        let columns = wide ? 3 : types.count
        let width = max(55, bounds.width / CGFloat(columns))
        let height = wide ? bounds.height / 2 : bounds.height
        stack.contentSize = CGSize(width: width * CGFloat(columns), height: bounds.height)
        for (i, type) in types.enumerated() {
            buttons[type]?.frame = CGRect(x: CGFloat(i % columns) * width, y: CGFloat(i / columns) * height,
                                          width: width, height: height)
        }
        value.frame = CGRect(x: 0, y: bounds.midY - 22, width: 66, height: 44)
        exposure.frame = CGRect(x: 70, y: bounds.midY - 22, width: max(0, bounds.width - 128), height: 44)
        done.frame = CGRect(x: bounds.width - 50, y: bounds.midY - 22, width: 44, height: 44)
    }

    func configure(settings: SCCameraSettingsManager.CameraSettings, config: SCCameraConfiguration,
                   capabilities caps: SCCameraCapabilities) {
        menu(.ratio, current: settings.ratioState, title: settings.ratioState.title)
        menu(.timer, current: settings.timerState, title: settings.timerState == .off ? "定时" : settings.timerState.title,
             active: settings.timerState != .off)
        let wb = caps.whiteBalance ? settings.whiteBalanceState : .auto
        menu(.whiteBalance, current: wb, title: wb == .auto ? "白平衡" : wb.title, active: wb != .auto)
        buttons[.whiteBalance]?.isEnabled = caps.whiteBalance
        let iso = caps.manual ? settings.isoState : .auto
        let shutter = SCShutterSpeedState.state(forStoredValue: caps.manual ? config.shutter : 0)
        let isoValue = caps.iso.upperBound > 0 ? min(caps.iso.upperBound, max(caps.iso.lowerBound, iso.value)) : iso.value
        let speed = caps.duration.upperBound > 0 ? min(caps.duration.upperBound, max(caps.duration.lowerBound, shutter.value)) : shutter.value
        let speedText = speed == shutter.value ? shutter.title : String(format: "%.0f ms", speed * 1000)
        menu(.iso, current: iso, title: iso == .auto ? "ISO" : "\(Int(isoValue.rounded()))",
             active: iso != .auto, range: caps.iso)
        menu(.shutterSpeed, current: shutter, title: shutter == .auto ? "快门" : speedText,
             active: shutter != .auto, range: caps.duration)
        buttons[.iso]?.isEnabled = caps.manual
        buttons[.shutterSpeed]?.isEnabled = caps.manual
        exposure.minimumValue = caps.exposure.lowerBound
        exposure.maximumValue = caps.exposure.upperBound
        exposure.value = config.exposure
        buttons[.exposure]?.isEnabled = caps.exposureAvailable
        updateExposureText()
    }

    private func menu(_ type: SCToolType, current: SCToolState, title: String, active: Bool = false,
                      range: ClosedRange<Float>? = nil) {
        guard let button = buttons[type] else { return }
        button.configuration?.title = title
        button.accessibilityLabel = type.defaultTitle
        button.accessibilityValue = current.title
        button.tintColor = active ? SCConstants.themeColor : .white
        button.menu = UIMenu(title: type.defaultTitle, children: type.defaultOptions.map { option in
            let state = option.state
            let value = (state as? SCISOState)?.value ?? (state as? SCShutterSpeedState)?.value ?? 0
            let allowed = value == 0 || range == nil || range?.upperBound == 0 || range?.contains(value) == true
            return UIAction(title: state.title, attributes: allowed ? [] : .disabled,
                            state: state.title == current.title ? .on : .off) { [weak self] _ in
                self?.onSelect?(type, state)
            }
        })
    }

    func showSlider(_ show: Bool) {
        stack.isHidden = show
        exposure.isHidden = !show
        value.isHidden = !show
        done.isHidden = !show
    }

    private func updateExposureText() {
        let text = String(format: "%+.1f", exposure.value)
        value.text = text + " EV"
        buttons[.exposure]?.configuration?.title = text
        buttons[.exposure]?.tintColor = exposure.value == 0 ? .white : SCConstants.themeColor
        buttons[.exposure]?.accessibilityValue = value.text
    }

    @objc private func updateExposure() {
        exposure.value = round(exposure.value * 10) / 10
        updateExposureText()
        onExposure?(exposure.value, !exposure.isTracking)
    }

    @objc private func finishExposure() { onExposure?(exposure.value, true) }
}
