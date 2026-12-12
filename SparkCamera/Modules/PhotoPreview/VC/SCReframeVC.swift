import UIKit

/// The image stays fixed. Only the crop window, guide and dimmed margins move.
/// All edits are local until the user confirms, then one history entry is produced.
final class SCReframeVC: UIViewController {
    private let stage = SCStageView()
    private let photo = Canvas()
    private let selection = UIView()
    private let guide = SCCompositionGuideView()
    private let shade = CAShapeLayer()
    private let frame = CAShapeLayer()
    private let titleLabel = UILabel()
    private let detail = UILabel()
    private let strip = UIScrollView()
    private let hint = UILabel()
    private let cancel = UIButton.icon("xmark", "取消裁切")
    private let guides = UIButton.icon("grid", "裁切辅助线")
    private let flip = UIButton.icon("arrow.triangle.2.circlepath", "横竖切换")
    private let center = UIButton.icon("scope", "裁切居中")
    private let apply = UIButton(type: .system)
    private var picker: SCCompositionPickerView?

    private let pixels: CGSize
    private let onApply: (SCFraming) -> Void
    private var draft: SCFraming
    private let midpoint = CGPoint(x: 0.5, y: 0.5)
    private var dragStart = CGPoint.zero
    private var travel = CGSize.zero
    private var rememberedGuide: SCCompositionType = .thirds

    private struct Ratio {
        let w: Int
        let h: Int
        var name: String { w == 0 ? "原比例" : "\(w):\(h)" }
        var aspect: CGFloat? { w == 0 ? nil : CGFloat(w) / CGFloat(h) }
        var rotated: Ratio { Ratio(w: h, h: w) }
    }
    private let ratios: [Ratio] = [.init(w: 0, h: 0), .init(w: 1, h: 1), .init(w: 4, h: 5),
                                    .init(w: 3, h: 2), .init(w: 4, h: 3), .init(w: 16, h: 9)]
    private var buttons = [UIButton]()

    init(image: CGImage, framing: SCFraming, onApply: @escaping (SCFraming) -> Void) {
        pixels = CGSize(width: image.width, height: image.height)
        draft = framing
        self.onApply = onApply
        super.init(nibName: nil, bundle: nil)
        photo.image = UIImage(cgImage: image)
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError() }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override func loadView() { view = stage }

    override func viewDidLoad() {
        super.viewDidLoad()
        stage.controlsHeight = 174
        stage.layoutContent = { [weak self] in self?.layoutContent() }
        [photo, cancel, titleLabel, detail, guides].forEach(stage.canvas.addSubview)
        [hint, strip, flip, center, apply].forEach(stage.controls.addSubview)
        titleLabel.font = .systemFont(ofSize: 16, weight: .semibold)
        titleLabel.textAlignment = .center
        titleLabel.text = "重新构图"
        titleLabel.accessibilityTraits = .header
        detail.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        detail.textColor = SCConstants.secondary
        detail.textAlignment = .center
        detail.adjustsFontSizeToFitWidth = true
        detail.minimumScaleFactor = 0.75
        strip.delaysContentTouches = false
        strip.showsHorizontalScrollIndicator = false
        strip.contentInsetAdjustmentBehavior = .never
        hint.font = .systemFont(ofSize: 13)
        hint.textAlignment = .center
        hint.textColor = SCConstants.secondary
        hint.adjustsFontSizeToFitWidth = true
        hint.minimumScaleFactor = 0.8

        photo.contentMode = .scaleAspectFit
        photo.isUserInteractionEnabled = true
        photo.isAccessibilityElement = true
        photo.accessibilityIdentifier = "裁切选区"
        photo.accessibilityLabel = "裁切选区"
        photo.onAdjust = { [weak self] step in self?.adjust(step) }
        photo.addGestureRecognizer(UIPanGestureRecognizer(target: self, action: #selector(drag(_:))))
        photo.addGestureRecognizer(UITapGestureRecognizer(target: self, action: #selector(place(_:))))
        shade.fillRule = .evenOdd
        shade.fillColor = UIColor.black.withAlphaComponent(0.66).cgColor
        photo.layer.addSublayer(shade)
        photo.addSubview(selection)
        selection.isUserInteractionEnabled = false
        selection.layer.borderWidth = 1
        selection.layer.borderColor = UIColor.white.withAlphaComponent(0.9).cgColor
        selection.addSubview(guide)
        guide.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        frame.fillColor = nil
        frame.strokeColor = SCConstants.themeColor.cgColor
        frame.lineWidth = 2.5
        photo.layer.addSublayer(frame)

        cancel.onPress { [weak self] in self?.finish(accept: false) }
        guides.onPress { [weak self] in self?.togglePicker() }
        center.onPress { [weak self] in
            guard let self else { return }
            self.move(to: self.midpoint, feedback: true)
        }
        flip.onPress { [weak self] in
            guard let self, let aspect = self.draft.aspect else { return }
            self.select(1 / aspect)
        }
        apply.setTitle("完成", for: .normal)
        apply.accessibilityIdentifier = "完成裁切"
        apply.backgroundColor = SCConstants.themeColor
        apply.setTitleColor(.black, for: .normal)
        apply.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        apply.layer.cornerRadius = 23
        apply.onPress { [weak self] in self?.finish(accept: true) }

        for ratio in ratios {
            let button = UIButton(type: .system)
            button.accessibilityIdentifier = ratio.name
            button.layer.cornerRadius = 12
            button.layer.cornerCurve = .continuous
            button.onPress { [weak self] in
                guard let self else { return }
                let aspect = self.option(ratio).aspect
                if aspect != self.draft.aspect { self.select(aspect) }
            }
            buttons.append(button)
            strip.addSubview(button)
        }
        let settings = SCCameraSettingsManager.shared
        let saved = SCCompositionType(rawValue: settings.compositionGuideMode) ?? .off
        if saved != .off { rememberedGuide = saved }
        setGuide(settings.isCompositionGuideVisible ? rememberedGuide : .off)
        updateRatios()
    }

    private func layoutContent() {
        let c = stage.canvas.bounds
        cancel.frame = CGRect(x: 4, y: 2, width: 48, height: 48)
        guides.frame = CGRect(x: c.width - 52, y: 2, width: 48, height: 48)
        titleLabel.frame = CGRect(x: 52, y: 5, width: max(0, c.width - 104), height: 22)
        detail.frame = CGRect(x: 52, y: 27, width: max(0, c.width - 104), height: 18)
        let viewport = CGRect(x: 8, y: 54, width: max(0, c.width - 16), height: max(0, c.height - 62))
        let fitted = SCStageLayout.fit(pixels.width / pixels.height, in: viewport)
        if photo.frame != fitted {
            photo.frame = fitted
            updateCrop()
            picker?.setNeedsLayout()
        }

        let area = stage.controls.bounds
        let width = min(540, area.width)
        let x = (area.width - width) / 2
        let rows = width < 330 && area.height >= 225 ? 2 : 1
        let columns = buttons.count / rows
        let spacing: CGFloat = 4
        let cell = max(50, (width - 16 + spacing) / CGFloat(columns))
        let y = max(0, (area.height - 92 - CGFloat(rows) * 66) / 2)
        hint.frame = CGRect(x: x + 6, y: y, width: width - 12, height: 24)
        strip.frame = CGRect(x: x, y: y + 29, width: width, height: CGFloat(rows) * 66)
        strip.contentSize = CGSize(width: cell * CGFloat(columns) + 16 - spacing, height: strip.bounds.height)
        for (i, button) in buttons.enumerated() {
            button.frame = CGRect(x: 8 + CGFloat(i % columns) * cell,
                                  y: CGFloat(i / columns) * 66, width: cell - spacing, height: 60)
        }
        revealSelectedRatio()
        let actionsY = y + 46 + CGFloat(rows) * 66
        let saveWidth = min(174, max(76, width - 146))
        let step = (width - saveWidth - 14) / 2
        center.frame = CGRect(x: x, y: actionsY, width: step, height: 46)
        flip.frame = center.frame.offsetBy(dx: step, dy: 0)
        apply.frame = CGRect(x: x + width - saveWidth - 14, y: actionsY, width: saveWidth, height: 46)
        picker?.frame = area
    }

    private func option(_ ratio: Ratio) -> Ratio {
        ratio.rotated.aspect == draft.aspect ? ratio.rotated : ratio
    }

    private func revealSelectedRatio() {
        guard !strip.bounds.isEmpty, strip.contentSize.width > strip.bounds.width,
              let active = buttons.first(where: { $0.accessibilityTraits.contains(.selected) }) else { return }
        strip.scrollRectToVisible(active.frame.insetBy(dx: -8, dy: 0), animated: false)
    }

    private func updateDetail() {
        let ratio = ratios.map(option).first { $0.aspect == draft.aspect }?.name ?? "自定画幅"
        detail.text = guide.mode == .off ? ratio : "\(ratio)  ·  \(guide.mode.title)"
    }

    private func updateRatios() {
        for (button, base) in zip(buttons, ratios) {
            let ratio = option(base)
            let active = draft.aspect == ratio.aspect
            let aspect = ratio.aspect ?? pixels.width / pixels.height
            let icon = UIGraphicsImageRenderer(size: CGSize(width: 28, height: 22)).image { _ in
                let box = SCStageLayout.fit(aspect, in: CGRect(x: 1, y: 1, width: 26, height: 20))
                let path = UIBezierPath(roundedRect: box, cornerRadius: 2)
                path.lineWidth = 1.5
                UIColor.white.setStroke()
                path.stroke()
            }
            var config = UIButton.Configuration.plain()
            config.image = icon.withRenderingMode(.alwaysTemplate)
            config.imagePlacement = .top
            config.imagePadding = 6
            config.contentInsets = .zero
            config.attributedTitle = AttributedString(ratio.name, attributes: AttributeContainer([
                .font: UIFont.monospacedDigitSystemFont(ofSize: 12, weight: .medium)
            ]))
            button.configuration = config
            button.tintColor = active ? SCConstants.themeColor : .white
            button.backgroundColor = active ? SCConstants.themeColor.withAlphaComponent(0.14) : SCConstants.panel
            button.accessibilityLabel = ratio.name
            button.accessibilityTraits = active ? [.button, .selected] : .button
        }
        flip.isEnabled = draft.aspect != nil && draft.aspect != 1
        updateDetail()
        revealSelectedRatio()
    }

    private func select(_ aspect: CGFloat?) {
        draft = SCFraming(aspect: aspect, anchor: aspect == nil ? midpoint : draft.anchor)
        UISelectionFeedbackGenerator().selectionChanged()
        updateRatios()
        updateCrop()
    }

    private func updateCrop() {
        let bounds = photo.bounds
        guard !bounds.isEmpty else { return }
        let crop = draft.rect(in: pixels)
        let rect = crop.applying(CGAffineTransform(scaleX: bounds.width / pixels.width,
                                                   y: bounds.height / pixels.height))
        travel = CGSize(width: max(0, bounds.width - rect.width), height: max(0, bounds.height - rect.height))
        selection.frame = rect
        guide.frame = selection.bounds
        let dim = UIBezierPath(rect: bounds)
        dim.append(UIBezierPath(rect: rect))
        let corners = UIBezierPath()
        let length = min(15, min(rect.width, rect.height) / 5)
        for x in [rect.minX, rect.maxX] {
            for y in [rect.minY, rect.maxY] {
                corners.move(to: CGPoint(x: x + (x == rect.minX ? length : -length), y: y))
                corners.addLine(to: CGPoint(x: x, y: y))
                corners.addLine(to: CGPoint(x: x, y: y + (y == rect.minY ? length : -length)))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        shade.frame = bounds
        shade.path = dim.cgPath
        frame.frame = bounds
        frame.path = corners.cgPath
        CATransaction.commit()
        let canMove = max(travel.width, travel.height) > 0.01
        let horizontal = travel.width > travel.height
        let axis = horizontal ? "左右" : "上下"
        hint.text = canMove ? "\(axis)拖动选区，轻点定位" : "选择画幅，点右上角切换辅助线"
        let position = horizontal ? draft.anchor.x : draft.anchor.y
        center.isEnabled = canMove && abs(position - 0.5) > 0.001
        photo.accessibilityTraits = canMove ? [.image, .adjustable] : .image
        photo.accessibilityValue = canMove ? "\(axis)位置 \(Int((position * 100).rounded()))%" : "完整画面"
    }

    private func move(to point: CGPoint, feedback: Bool) {
        let x = travel.width > 0.01 ? min(1, max(0, point.x)) : draft.anchor.x
        let y = travel.height > 0.01 ? min(1, max(0, point.y)) : draft.anchor.y
        draft = SCFraming(aspect: draft.aspect, anchor: CGPoint(x: x, y: y))
        updateCrop()
        if feedback { UISelectionFeedbackGenerator().selectionChanged() }
    }

    @objc private func drag(_ recognizer: UIPanGestureRecognizer) {
        let delta = recognizer.translation(in: photo)
        switch recognizer.state {
        case .began: dragStart = draft.anchor
        case .changed, .ended:
            func offset(_ start: CGFloat, _ distance: CGFloat, _ span: CGFloat) -> CGFloat {
                guard span > 0.01 else { return start }
                let value = start + distance / span
                return abs(value - 0.5) * span < min(3, span * 0.05) ? 0.5 : value
            }
            move(to: CGPoint(x: offset(dragStart.x, delta.x, travel.width),
                             y: offset(dragStart.y, delta.y, travel.height)), feedback: false)
        case .cancelled: move(to: dragStart, feedback: false)
        default: break
        }
    }

    @objc private func place(_ recognizer: UITapGestureRecognizer) {
        guard max(travel.width, travel.height) > 0.01 else { return }
        let point = recognizer.location(in: photo)
        move(to: CGPoint(x: (point.x - guide.bounds.midX) / max(0.01, travel.width),
                         y: (point.y - guide.bounds.midY) / max(0.01, travel.height)), feedback: true)
    }

    private func adjust(_ step: CGFloat) {
        move(to: CGPoint(x: draft.anchor.x + step, y: draft.anchor.y + step), feedback: false)
    }

    private func setGuide(_ mode: SCCompositionType) {
        if mode != .off { rememberedGuide = mode }
        guide.mode = mode
        updateDetail()
        guides.accessibilityValue = mode.title
        guides.tintColor = mode == .off ? .white : SCConstants.themeColor
    }

    private func togglePicker() {
        if let picker {
            picker.removeFromSuperview()
            self.picker = nil
            UIAccessibility.post(notification: .layoutChanged, argument: guides)
            return
        }
        let panel = SCCompositionPickerView(selected: guide.mode, remembered: rememberedGuide)
        panel.viewfinderSize = { [weak self] in self?.guide.bounds.size ?? .zero }
        panel.onSelect = { [weak self] mode in self?.setGuide(mode) }
        panel.onClose = { [weak self] in self?.togglePicker() }
        panel.frame = stage.controls.bounds
        panel.alpha = 0
        stage.controls.addSubview(panel)
        picker = panel
        SCConstants.animate { panel.alpha = 1 }
        UIAccessibility.post(notification: .layoutChanged, argument: panel)
    }

    private func finish(accept: Bool) {
        guard !isBeingDismissed else { return }
        if accept { onApply(draft) }
        dismiss(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    override func accessibilityPerformEscape() -> Bool {
        if picker != nil { togglePicker() } else { finish(accept: false) }
        return true
    }

    private final class Canvas: UIImageView {
        var onAdjust: ((CGFloat) -> Void)?
        override func accessibilityIncrement() { onAdjust?(0.05) }
        override func accessibilityDecrement() { onAdjust?(-0.05) }
    }
}
