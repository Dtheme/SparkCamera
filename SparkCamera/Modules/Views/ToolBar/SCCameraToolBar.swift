import UIKit
import AVFoundation

/// Use system menus so a resize cannot leave detached option views over the shutter.
final class SCCameraToolBar: UIView {
    var onSelect: ((SCToolType, SCToolState) -> Void)?
    var onExposure: ((Float, Bool) -> Void)?
    var onResolution: ((Bool) -> Void)?
    var onAutoExposure: (() -> Void)?
    private let resolution = SCCameraToolBar.makeButton(symbol: "arrow.up.left.and.arrow.down.right", title: "拍摄分辨率")
    private let types: [SCToolType] = [.ratio, .timer, .exposure, .whiteBalance, .iso, .shutterSpeed]
    private var buttons: [SCToolType: UIButton] = [:]
    private let exposure = ExposureSlider()
    private let value = UIButton.icon("arrow.counterclockwise", "曝光归零", size: 13)
    private let feedback = UISelectionFeedbackGenerator()
    private var cameraID: String?
    private var lastEV: Float = 0
    private let done = UIButton.icon("checkmark", "完成曝光调整")
    private let stack = UIScrollView()
    var wide = false { didSet { if oldValue != wide { setNeedsLayout() } } }

    private static func makeButton(symbol: String, title: String) -> UIButton {
        let button = UIButton.icon(symbol, title, size: 18)
        var config = UIButton.Configuration.plain()
        config.image = button.image(for: .normal)
        config.imagePlacement = .top
        config.imagePadding = 5
        config.contentInsets = .zero
        let disabled = UIColor { traits in
            UIColor(white: traits.accessibilityContrast == .high ? 0.72 : 0.55, alpha: 1)
        }
        config.imageColorTransformer = UIConfigurationColorTransformer { [weak button] color in
            button?.isEnabled == false ? disabled : color
        }
        config.titleTextAttributesTransformer = UIConfigurationTextAttributesTransformer { [weak button] incoming in
            var outgoing = incoming
            outgoing.font = .monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            if button?.isEnabled == false { outgoing.foregroundColor = disabled }
            return outgoing
        }
        button.configuration = config
        button.titleLabel?.numberOfLines = 1
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.8
        return button
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        stack.showsHorizontalScrollIndicator = false
        stack.delaysContentTouches = false
        stack.contentInsetAdjustmentBehavior = .never
        addSubview(stack)
        let symbols = ["aspectratio", "timer", "plusminus.circle", "sun.max", "camera.aperture", "stopwatch"]
        for (type, symbol) in zip(types, symbols) {
            let button = Self.makeButton(symbol: symbol, title: type.defaultTitle)
            if type == .exposure { button.onPress { [weak self] in self?.showSlider(true) } }
            else { button.showsMenuAsPrimaryAction = true }
            stack.addSubview(button)
            buttons[type] = button
        }
        resolution.showsMenuAsPrimaryAction = true
        resolution.isHidden = true
        stack.addSubview(resolution)
        value.titleLabel?.font = .monospacedDigitSystemFont(ofSize: 12, weight: .semibold)
        value.titleLabel?.adjustsFontSizeToFitWidth = true
        value.onPress { [weak self] in self?.resetExposure() }
        exposure.minimumTrackTintColor = SCConstants.themeColor
        exposure.accessibilityLabel = "曝光补偿"
        exposure.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "曝光归零") { [weak self] _ in
            self?.resetExposure()
            return true
        }]
        exposure.addTarget(self, action: #selector(updateExposure), for: .valueChanged)
        exposure.addTarget(self, action: #selector(finishExposure), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        done.tintColor = SCConstants.themeColor
        done.onPress { [weak self] in self?.showSlider(false) }
        [exposure, value, done].forEach(addSubview)
        showSlider(false)
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        stack.frame = bounds
        var tools = types.compactMap { buttons[$0] }
        if !resolution.isHidden { tools.insert(resolution, at: 1) }
        let columns = wide ? (tools.count + 1) / 2 : tools.count
        let span = max(44 * CGFloat(columns), bounds.width)
        let height = wide ? bounds.height / 2 : bounds.height
        stack.contentSize = CGSize(width: span, height: bounds.height)
        for (i, button) in tools.enumerated() {
            let row = i / columns
            let count = row == 0 ? columns : tools.count - columns
            let width = span / CGFloat(count)
            button.frame = CGRect(x: CGFloat(i % columns) * width, y: CGFloat(row) * height, width: width, height: height)
        }
        if stack.contentOffset.x > span - bounds.width { stack.contentOffset.x = span - bounds.width }
        let top = wide ? bounds.midY - 47 : bounds.midY - 22
        value.frame = CGRect(x: wide ? bounds.midX - 49 : 0, y: top, width: wide ? 98 : 84, height: 44)
        done.frame = CGRect(x: bounds.width - 46, y: top, width: 44, height: 44)
        let left: CGFloat = wide ? 14 : 88
        let right: CGFloat = wide ? 14 : 54
        exposure.frame = CGRect(x: left, y: wide ? top + 50 : top, width: max(0, bounds.width - left - right), height: 44)
    }

    func configure(settings: SCCameraSettingsManager.CameraSettings, config: SCCameraConfiguration,
                   capabilities caps: SCCameraCapabilities) {
        configureResolution(caps.resolution, maximize: config.maximizeResolution)
        menu(.ratio, current: settings.ratioState, title: settings.ratioState.title, active: settings.ratioState != .ratio4_3)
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
        let heldISO = shutter != .auto
        let heldShutter = iso != .auto
        let isoText = iso == .auto ? (heldISO ? "ISO 锁" : "ISO") : "ISO \(Int(isoValue.rounded()))"
        let shutterText = shutter == .auto ? (heldShutter ? "快门锁" : "快门") : speedText
        menu(.iso, current: iso, title: isoText, active: iso != .auto || heldISO, range: caps.iso, hold: heldISO)
        menu(.shutterSpeed, current: shutter, title: shutterText, active: shutter != .auto || heldShutter,
             range: caps.duration, hold: heldShutter)
        buttons[.iso]?.isEnabled = caps.manual
        buttons[.shutterSpeed]?.isEnabled = caps.manual
        let enabled = caps.exposureAvailable && caps.exposure.upperBound > caps.exposure.lowerBound
        let nextID = caps.activeDevice?.uniqueID
        if !enabled || cameraID != nextID { showSlider(false) }
        cameraID = nextID
        exposure.minimumValue = caps.exposure.lowerBound
        exposure.maximumValue = caps.exposure.upperBound
        exposure.value = config.exposure
        lastEV = exposure.value
        buttons[.exposure]?.isEnabled = enabled
        buttons[.exposure]?.accessibilityHint = !enabled && caps.manual && config.manual
            ? "将 ISO 和快门都设为自动后可用" : nil
        updateExposureText()
    }

    private func configureResolution(_ sizes: SCPhotoResolution?, maximize: Bool) {
        if resolution.isHidden != (sizes == nil) {
            resolution.isHidden = sizes == nil
            setNeedsLayout()
        }
        guard let sizes else { resolution.menu = nil; return }
        func megapixels(_ size: CMVideoDimensions) -> String {
            String(format: "%.0f MP", Double(size.width) * Double(size.height) / 1_000_000)
        }
        let current = maximize ? sizes.maximum : sizes.standard
        resolution.configuration?.title = megapixels(current)
        resolution.tintColor = maximize ? SCConstants.themeColor : .white
        resolution.accessibilityValue = "最高 \(current.width) × \(current.height) 像素"
        resolution.accessibilityHint = "选择 JPEG 裁切前的分辨率上限"
        let options = [false, true].map { high in
            let size = high ? sizes.maximum : sizes.standard
            let title = high ? "最高" : "标准"
            let detail = high ? "文件较大，处理较慢" : "适合日常拍摄"
            return UIAction(title: "\(title) · \(megapixels(size))", subtitle: "\(size.width) × \(size.height) · \(detail)",
                            state: maximize == high ? .on : .off) { [weak self] _ in
                guard maximize != high else { return }
                self?.onResolution?(high)
            }
        }
        resolution.menu = UIMenu(title: "JPEG 分辨率上限（裁切前）", children: options)
    }

    private func menu(_ type: SCToolType, current: SCToolState, title: String, active: Bool = false,
                      range: ClosedRange<Float>? = nil, hold: Bool = false) {
        guard let button = buttons[type] else { return }
        button.configuration?.title = title
        button.accessibilityLabel = type.defaultTitle
        let held = "锁定当前测光值"
        let selectedValue = (current as? SCISOState)?.value ?? (current as? SCShutterSpeedState)?.value
        if let selectedValue, selectedValue > 0 {
            button.accessibilityValue = title
        } else {
            button.accessibilityValue = hold ? held : current.title
        }
        button.tintColor = active ? SCConstants.themeColor : .white
        var choices = type.defaultOptions.map { option in
            let state = option.state
            let value = (state as? SCISOState)?.value ?? (state as? SCShutterSpeedState)?.value ?? 0
            let allowed = value == 0 || range == nil || range?.upperBound == 0 || range?.contains(value) == true
            let name = hold && value == 0 ? held : state.title
            return UIAction(title: name, attributes: allowed ? [] : .disabled,
                            state: state.title == current.title ? .on : .off) { [weak self] _ in
                self?.onSelect?(type, state)
            }
        }
        if hold {
            choices.insert(UIAction(title: "恢复自动曝光", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                self?.onAutoExposure?()
            }, at: 0)
        }
        button.menu = UIMenu(title: type.defaultTitle, children: choices)
    }

    func showSlider(_ show: Bool) {
        guard !show || buttons[.exposure]?.isEnabled == true else { return }
        let wasShowing = !exposure.isHidden
        stack.isHidden = show
        exposure.isHidden = !show
        value.isHidden = !show
        done.isHidden = !show
        guard show != wasShowing, window != nil else { return }
        if !UIAccessibility.isReduceMotionEnabled {
            let visible: [UIView] = show ? [value, exposure, done] : [stack]
            visible.forEach { $0.alpha = 0 }
            SCConstants.animate { visible.forEach { $0.alpha = 1 } }
        }
        if show { feedback.prepare() }
        let focus: UIView? = show ? exposure : buttons[.exposure]
        UIAccessibility.post(notification: .layoutChanged, argument: focus)
    }

    private func updateExposureText() {
        let ev = exposure.value
        let text = abs(ev) < 0.05 ? "0.0" : String(format: "%+.1f", ev)
        let description = text + " EV"
        exposure.accessibilityValue = description
        value.setTitle(" " + description, for: .normal)
        value.tintColor = ev == 0 ? SCConstants.secondary : SCConstants.themeColor
        value.accessibilityValue = description
        let button = buttons[.exposure]
        let enabled = button?.isEnabled == true
        button?.configuration?.title = enabled ? (ev == 0 ? "曝光" : "EV " + text) : "曝光"
        button?.tintColor = ev == 0 || !enabled ? .white : SCConstants.themeColor
        button?.accessibilityValue = enabled ? description : "不可用"
    }

    private func resetExposure() {
        guard exposure.value != 0, exposure.minimumValue <= 0, exposure.maximumValue >= 0 else { return }
        exposure.setValue(0, animated: !UIAccessibility.isReduceMotionEnabled)
        updateExposure()
        UIAccessibility.post(notification: .announcement, argument: "曝光已归零")
    }

    @objc private func updateExposure() {
        exposure.value = round(exposure.value * 10) / 10
        let ev = exposure.value
        guard ev != lastEV else { return }
        if lastEV != 0 && (ev == 0 || ev.sign != lastEV.sign) {
            feedback.selectionChanged()
            feedback.prepare()
        }
        lastEV = ev
        updateExposureText()
        onExposure?(ev, !exposure.isTracking)
    }

    @objc private func finishExposure() { onExposure?(exposure.value, true) }

    private final class ExposureSlider: UISlider {
        override func accessibilityIncrement() { move(by: 0.1) }
        override func accessibilityDecrement() { move(by: -0.1) }
        private func move(by amount: Float) {
            value += amount
            sendActions(for: .valueChanged)
        }
    }
}
