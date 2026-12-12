import UIKit
import AVFoundation
import CoreMotion
import PhotosUI
import AVKit
import SwiftMessages

final class SCCameraVC: UIViewController {
    let stage = SCStageView()
    let previewView = SCPreviewView()
    let gridButton = UIButton.icon("grid", "构图辅助线")
    var compositionPicker: SCCompositionPickerView? { didSet { updateHardwareShutter() } }
    var compositionPickerDismissLayer: UIControl?
    let settings = SCCameraSettingsManager.shared
    let toolBar = SCCameraToolBar()
    let flashButton = UIButton.icon("bolt", "闪光灯")
    let autoSaveButton = UIButton(type: .system)
    let levelButton = UIButton.icon("level", "水平仪")
    let flipButton = UIButton.icon("camera.rotate", "切换镜头", size: 25)
    let libraryButton = UIButton.icon("photo.on.rectangle", "导入照片", size: 24)
    let lensSelector = SCLensSelectorView()
    let camera = SCPhotoSession()
    var capabilities = SCCameraCapabilities()
    var configuration = SCCameraConfiguration()
    var demo = false
    var showingRawFallback = false
    var ready = false { didSet { updateControls() } }
    var visible = false
    var busy = false { didSet { updateControls() } }
    var backZoom: CGFloat = 1
    var retryAction: (() -> Void)?
    let message = UIButton(type: .system)
    let activity = UIActivityIndicatorView(style: .medium)
    let motion = CMMotionManager()
    let brand = UIButton(type: .system)
    let focusLock = UIButton(type: .system)
    // Store the sensor coordinate. The visible region changes with rotation, lens and aspect.
    private var lockedPoint: CGPoint?
    var guidePresented = false { didSet { updateHardwareShutter() } }
    var focusGeneration = 0
    var importProgress: Progress?
    var importID: UUID?
    var pendingEditor: SCPhotoPreviewVC?
    var pendingProblem: (Error, String)?
    var enableHardware: ((Bool) -> Void)?
    private let timerRing = CAShapeLayer()
    private let shutter = UIButton(type: .custom)
    private let disc = UIView()
    private let countdown = UILabel()
    private let zoomLabel = UILabel()
    private var timer: Timer?
    private var deadline: TimeInterval = 0
    private var pinchStart: CGFloat = 1
    private var hideZoom: DispatchWorkItem?
    var ratio: SCRatioState { SCRatioState(rawValue: settings.ratioMode) ?? .ratio4_3 }
    var orientation: AVCaptureVideoOrientation {
        switch view.window?.windowScene?.interfaceOrientation {
        case .landscapeRight: return .landscapeRight
        case .landscapeLeft: return .landscapeLeft
        case .portraitUpsideDown: return .portraitUpsideDown
        default: return .portrait
        }
    }

    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override func loadView() { view = stage }

    override func viewDidLoad() {
        super.viewDidLoad()
        stage.layoutContent = { [weak self] in self?.layoutContent() }
        previewView.onRotation = { [weak self] in self?.stage.setNeedsLayout() }
        [previewView, brand, flashButton, gridButton, levelButton, autoSaveButton, lensSelector,
         message, zoomLabel, countdown, activity].forEach(stage.canvas.addSubview)
        [toolBar, shutter, libraryButton, flipButton].forEach(stage.controls.addSubview)
        configureShootingMenu()
        installHardwareShutter()
        focusLock.isHidden = true
        focusLock.setImage(UIImage(systemName: "lock.fill", withConfiguration: UIImage.SymbolConfiguration(pointSize: 12)), for: .normal)
        focusLock.tintColor = SCConstants.themeColor
        focusLock.backgroundColor = .black.withAlphaComponent(0.7)
        focusLock.titleLabel?.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        focusLock.layer.cornerRadius = 16
        focusLock.accessibilityIdentifier = "解除锁定"
        focusLock.accessibilityHint = "轻点恢复连续对焦和测光"
        focusLock.onPress { [weak self] in self?.releaseFocus() }
        stage.canvas.addSubview(focusLock)
        autoSaveButton.accessibilityIdentifier = "自动保存"
        autoSaveButton.setTitleColor(SCConstants.secondary, for: .disabled)
        autoSaveButton.titleLabel?.font = .monospacedSystemFont(ofSize: 13, weight: .semibold)
        autoSaveButton.showsMenuAsPrimaryAction = true
        flashButton.showsMenuAsPrimaryAction = true
        gridButton.accessibilityHint = "点按切换，长按选择构图方式"
        gridButton.onPress { [weak self] in self?.toggleCompositionGuide() }
        gridButton.addGestureRecognizer(UILongPressGestureRecognizer(target: self, action: #selector(handleGridButtonLongPress(_:))))
        gridButton.accessibilityCustomActions = [UIAccessibilityCustomAction(name: "选择构图方式") { [weak self] _ in
            self?.showCompositionPicker()
            return true
        }]
        levelButton.onPress { [weak self] in self?.toggleLevel() }
        flipButton.onPress { [weak self] in self?.flipCamera() }
        libraryButton.onPress { [weak self] in self?.importPhoto() }
        libraryButton.menu = UIMenu(children: [
            UIAction(title: "打开示例照片", image: UIImage(systemName: "photo")) { [weak self] _ in self?.openSample() }
        ])
        libraryButton.accessibilityHint = "长按可使用示例照片"
        for button in [libraryButton, flipButton] {
            button.backgroundColor = SCConstants.panel
            button.layer.cornerRadius = 25
        }
        shutter.accessibilityIdentifier = "快门"
        shutter.layer.cornerRadius = 38
        shutter.layer.borderColor = UIColor.white.cgColor
        shutter.layer.borderWidth = 3
        disc.backgroundColor = .white
        disc.isUserInteractionEnabled = false
        shutter.addSubview(disc)
        timerRing.path = UIBezierPath(arcCenter: CGPoint(x: 38, y: 38), radius: 32, startAngle: -.pi / 2,
                                      endAngle: 1.5 * .pi, clockwise: true).cgPath
        timerRing.strokeColor = SCConstants.themeColor.cgColor
        timerRing.lineWidth = 3
        timerRing.lineCap = .round
        timerRing.fillColor = nil
        timerRing.isHidden = true
        shutter.layer.addSublayer(timerRing)
        shutter.addTarget(self, action: #selector(shutterDown), for: .touchDown)
        shutter.addTarget(self, action: #selector(shutterUp), for: [.touchCancel, .touchUpInside, .touchUpOutside])
        shutter.onPress { [weak self] in self?.takePhoto() }
        message.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        message.titleLabel?.numberOfLines = 0
        message.titleLabel?.textAlignment = .center
        message.isHidden = true
        message.backgroundColor = .black.withAlphaComponent(0.72)
        message.layer.cornerRadius = 16
        message.tintColor = SCConstants.themeColor
        message.onPress { [weak self] in self?.retryAction?() }
        countdown.font = .monospacedDigitSystemFont(ofSize: 90, weight: .semibold)
        countdown.textAlignment = .center
        countdown.layer.shadowOpacity = 0.55
        countdown.layer.shadowRadius = 8
        countdown.isHidden = true
        zoomLabel.backgroundColor = .black.withAlphaComponent(0.56)
        zoomLabel.layer.cornerRadius = 16
        zoomLabel.clipsToBounds = true
        zoomLabel.textAlignment = .center
        zoomLabel.font = .monospacedDigitSystemFont(ofSize: 16, weight: .semibold)
        zoomLabel.textColor = SCConstants.themeColor
        zoomLabel.isHidden = true
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(toggleLevel))
        doubleTap.numberOfTapsRequired = 2
        let tap = UITapGestureRecognizer(target: self, action: #selector(focus(_:)))
        tap.require(toFail: doubleTap)
        let hold = UILongPressGestureRecognizer(target: self, action: #selector(holdFocus(_:)))
        hold.minimumPressDuration = 0.42
        previewView.addGestureRecognizer(hold)
        previewView.addGestureRecognizer(tap)
        previewView.addGestureRecognizer(doubleTap)
        previewView.addGestureRecognizer(UIPinchGestureRecognizer(target: self, action: #selector(pinch(_:))))
        lensSelector.onSelect = { [weak self] in self?.zoom(to: $0, final: true) }
        restoreCompositionGuide()
        configureTools()
        connectCamera()
        NotificationCenter.default.addObserver(self, selector: #selector(resume),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(pause),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(cancelCountdown),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        updateControls()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        visible = true
        resume()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        visible = false
        pause()
    }

    private var finderAspect: CGFloat {
        let horizontal: Bool
        if demo {
            horizontal = stage.bounds.width > stage.bounds.height
        } else if #available(iOS 17, *), let connection = previewView.previewLayer.connection,
                  previewView.captureAngle != nil {
            horizontal = Int((connection.videoRotationAngle / 90).rounded()).isMultiple(of: 2)
        } else {
            horizontal = orientation == .landscapeLeft || orientation == .landscapeRight
        }
        return horizontal ? ratio.aspectRatio : 1 / ratio.aspectRatio
    }

    private func layoutContent() {
        let canvas = stage.canvas.bounds
        let controls = stage.controls.bounds
        let space = CGRect(x: 0, y: 52, width: canvas.width, height: max(0, canvas.height - 54))
        previewView.frame = SCStageLayout.fit(finderAspect, in: space)
        previewView.updateOrientation(orientation)
        let compact = canvas.width < 318
        brand.frame = CGRect(x: 4, y: 1, width: compact ? 44 : 96, height: 48)
        let title = compact ? "" : "SPARK "
        if brand.currentTitle != title {
            brand.setTitle(title, for: .normal)
            brand.setImage(UIImage(systemName: compact ? "ellipsis.circle" : "chevron.down",
                                   withConfiguration: UIImage.SymbolConfiguration(pointSize: compact ? 18 : 11, weight: .bold)), for: .normal)
        }
        let width = max(0, min(48, (canvas.width - brand.frame.maxX - 66) / 3))
        let row = max(brand.frame.maxX, canvas.width - width * 3 - 70)
        autoSaveButton.frame = CGRect(x: row, y: 2, width: 64, height: 46)
        for (index, button) in [flashButton, gridButton, levelButton].enumerated() {
            button.frame = CGRect(x: row + 64 + width * CGFloat(index), y: 2, width: width, height: 46)
        }
        let finder = previewView.frame
        if let point = lockedPoint {
            let location = demo ? CGPoint(x: point.x * finder.width, y: point.y * finder.height) :
                previewView.previewLayer.layerPointConverted(fromCaptureDevicePoint: point)
            if previewView.bounds.contains(location) { previewView.indicateFocus(at: location, held: true, animated: false) }
            else { previewView.clearFocus() }
        }
        let messageWidth = max(0, min(canvas.width - 20, 320))
        let messageHeight = min(max(44, message.sizeThatFits(CGSize(width: max(1, messageWidth - 20), height: 200)).height + 26),
                                max(0, space.height - 8))
        message.frame = CGRect(x: finder.midX - messageWidth / 2, y: finder.midY - messageHeight / 2 + (busy ? 30 : 0),
                               width: messageWidth, height: messageHeight)
        focusLock.frame = CGRect(x: finder.midX - 66, y: finder.minY + 9, width: 132, height: 36)
        activity.center = CGPoint(x: finder.midX, y: finder.midY)
        countdown.frame = finder
        zoomLabel.frame = CGRect(x: finder.midX - 36, y: finder.minY + 12, width: 72, height: 32)
        let chooserWidth = min(finder.width, CGFloat(capabilities.stops.count) * 54)
        lensSelector.frame = CGRect(x: finder.midX - chooserWidth / 2, y: finder.maxY - 54, width: chooserWidth, height: 44)

        let wide = stage.isWide
        let span = min(wide ? 342 : 540, controls.width)
        let pad = (controls.width - span) / 2
        let toolHeight: CGFloat = wide ? 122 : 64
        let gap = min(wide ? 46 : 16, max(4, controls.height - toolHeight - 86))
        let y = max(0, (controls.height - toolHeight - gap - 76) / 2)
        toolBar.wide = wide
        toolBar.frame = CGRect(x: pad, y: y, width: span, height: toolHeight)
        let shutterY = y + toolHeight + gap
        shutter.bounds = CGRect(x: 0, y: 0, width: 76, height: 76)
        shutter.center = CGPoint(x: controls.midX, y: shutterY + 38)
        let inset = max(8, min(80, (span - 216) * 0.28))
        libraryButton.frame = CGRect(x: pad + inset, y: shutterY + 13, width: 50, height: 50)
        flipButton.frame = CGRect(x: pad + span - 50 - inset, y: shutterY + 13, width: 50, height: 50)
    }

    func updateControls() {
        let available = ready && !busy
        let free = available && timer == nil
        brand.isEnabled = !busy && timer == nil
        focusLock.isEnabled = free
        if !ready { clearFocusState() }
        updateHardwareShutter()
        shutter.isEnabled = available
        shutter.alpha = available ? 1 : 0.36
        shutter.accessibilityLabel = timer != nil ? "取消倒计时" : demo ? "试拍示例" : "拍照"
        let size: CGFloat = timer != nil ? 30 : 62
        SCConstants.animate {
            self.disc.bounds = CGRect(x: 0, y: 0, width: size, height: size)
            self.disc.center = CGPoint(x: 38, y: 38)
            self.disc.layer.cornerRadius = self.timer == nil ? 31 : 7
            self.disc.backgroundColor = self.timer == nil ? .white : SCConstants.themeColor
        }
        flipButton.isEnabled = free && capabilities.hasAlternateCamera
        flashButton.isEnabled = free && capabilities.flash
        autoSaveButton.isEnabled = free && !demo
        gridButton.isEnabled = free
        levelButton.isEnabled = free && motion.isDeviceMotionAvailable
        toolBar.isUserInteractionEnabled = free
        toolBar.alpha = free ? 1 : 0.38
        lensSelector.isUserInteractionEnabled = free
        lensSelector.alpha = free ? 1 : 0
        libraryButton.isEnabled = !busy && timer == nil
        previewView.isUserInteractionEnabled = free
        if busy { activity.startAnimating() } else { activity.stopAnimating() }
    }

    @objc private func shutterDown() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        SCConstants.animate { self.disc.transform = CGAffineTransform(scaleX: 0.86, y: 0.86) }
    }

    @objc private func shutterUp() { SCConstants.animate { self.disc.transform = .identity } }

    private func configureShootingMenu() {
        brand.titleLabel?.font = .systemFont(ofSize: 17, weight: .heavy)
        brand.tintColor = SCConstants.themeColor
        brand.semanticContentAttribute = .forceRightToLeft
        brand.accessibilityIdentifier = "拍摄选项"
        brand.accessibilityLabel = "拍摄选项"
        brand.showsMenuAsPrimaryAction = true
        brand.menu = UIMenu(children: [
            UIAction(title: "选择构图方式", image: UIImage(systemName: "grid")) { [weak self] _ in
                self?.showCompositionPicker()
            },
            UIAction(title: "恢复自动测光与白平衡", image: UIImage(systemName: "arrow.counterclockwise")) { [weak self] _ in
                guard let self, !self.busy else { return }
                self.settings.restoreAutomaticExposure()
                self.configuration.exposure = 0
                self.configuration.iso = 0
                self.configuration.shutter = 0
                self.configuration.whiteBalance = .auto
                self.toolBar.showSlider(false)
                self.releaseFocus()
                self.refreshTools()
                if self.ready && !self.demo {
                    self.ready = false
                    self.camera.start(self.configuration)
                }
                UISelectionFeedbackGenerator().selectionChanged()
            },
            UIAction(title: "操作指南", image: UIImage(systemName: "questionmark.circle")) { [weak self] _ in
                self?.presentShootingGuide()
            }
        ])
    }

    private func installHardwareShutter() {
        if #available(iOS 17.2, *) {
            let capture = AVCaptureEventInteraction { [weak self] event in
                guard let self else { return }
                switch event.phase {
                case .began: self.shutterDown()
                case .ended: self.shutterUp(); self.takePhoto()
                default: self.shutterUp()
                }
            }
            stage.addInteraction(capture)
            enableHardware = { [weak capture] in capture?.isEnabled = $0 }
        }
    }

    private func updateHardwareShutter() {
        enableHardware?(ready && !demo && !busy && visible && !guidePresented && compositionPicker == nil)
    }

    private func clearFocusState() {
        focusGeneration += 1
        lockedPoint = nil
        focusLock.isHidden = true
        previewView.clearFocus()
    }

    func releaseFocus() {
        clearFocusState()
        if !demo, ready { camera.focus(at: CGPoint(x: 0.5, y: 0.5)) }
    }

    @objc private func holdFocus(_ press: UILongPressGestureRecognizer) {
        guard press.state == .began, ready, !busy else { return }
        let point = press.location(in: previewView)
        clearFocusState()
        let generation = focusGeneration
        previewView.indicateFocus(at: point, held: true)
        let target = demo ? CGPoint(x: point.x / max(1, previewView.bounds.width), y: point.y / max(1, previewView.bounds.height)) :
            previewView.previewLayer.captureDevicePointConverted(fromLayerPoint: point)
        let show: (String?) -> Void = { [weak self] modes in
            guard let self, self.focusGeneration == generation, self.ready else { return }
            guard let modes else {
                self.clearFocusState()
                SwiftMessages.showInfoMessage("当前镜头不支持锁定")
                return
            }
            self.zoomLabel.isHidden = true
            self.lockedPoint = target
            self.focusLock.setTitle("  \(modes) 锁定", for: .normal)
            self.focusLock.isHidden = false
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            UIAccessibility.post(notification: .announcement, argument: "\(modes) 已锁定")
        }
        if demo { show("示例") }
        else { camera.focus(at: target, hold: true, completion: show) }
    }

    @objc private func focus(_ tap: UITapGestureRecognizer) {
        let location = tap.location(in: previewView)
        clearFocusState()
        previewView.indicateFocus(at: location)
        if !demo { camera.focus(at: previewView.previewLayer.captureDevicePointConverted(fromLayerPoint: location)) }
    }

    @objc private func pinch(_ gesture: UIPinchGestureRecognizer) {
        guard !demo else { return }
        switch gesture.state {
        case .began: pinchStart = configuration.zoom
        case .changed, .ended: zoom(to: gesture.scale * pinchStart, final: gesture.state == .ended)
        default: break
        }
    }

    private func zoom(to value: CGFloat, final: Bool) {
        guard !busy, ready else { return }
        if !focusLock.isHidden { releaseFocus() }
        camera.zoom(value, final: final) { [weak self] zoom in
            guard let self, self.ready else { return }
            self.configuration.zoom = zoom
            self.lensSelector.update(stops: self.capabilities.stops, zoom: zoom)
            self.zoomLabel.text = String(format: "%.1f×", zoom)
            self.zoomLabel.isHidden = false
            self.hideZoom?.cancel()
            let hide = DispatchWorkItem { [weak self] in self?.zoomLabel.isHidden = true }
            self.hideZoom = hide
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.1, execute: hide)
        }
    }

    @objc private func toggleLevel() {
        guard motion.isDeviceMotionAvailable else { return }
        previewView.level.isHidden.toggle()
        levelButton.tintColor = previewView.level.isHidden ? .white : SCConstants.themeColor
        levelButton.accessibilityValue = previewView.level.isHidden ? "关闭" : "开启"
        updateMotion()
    }

    func updateMotion() {
        motion.stopDeviceMotionUpdates()
        previewView.level.clear()
        guard !previewView.level.isHidden && visible && !demo && motion.isDeviceMotionAvailable else { return }
        motion.deviceMotionUpdateInterval = 1.0 / 20
        motion.startDeviceMotionUpdates(to: .main) { [weak self] motion, _ in
            guard let self, let gravity = motion?.gravity else { return }
            let x = gravity.x, y = gravity.y
            switch self.orientation {
            case .portraitUpsideDown: self.previewView.level.update(x: -x, y: -y)
            case .landscapeRight: self.previewView.level.update(x: -y, y: x)
            case .landscapeLeft: self.previewView.level.update(x: y, y: -x)
            default: self.previewView.level.update(x: x, y: y)
            }
        }
    }

    func takePhoto() {
        guard ready, !busy, visible, compositionPicker == nil, presentedViewController == nil else { return }
        if timer != nil { cancelCountdown(); return }
        let seconds = SCTimerState(rawValue: settings.timerMode)?.seconds ?? 0
        guard seconds > 0 else { capture(); return }
        deadline = ProcessInfo.processInfo.systemUptime + Double(seconds)
        if !UIAccessibility.isReduceMotionEnabled {
            let progress = CABasicAnimation(keyPath: "strokeEnd")
            progress.fromValue = 1
            progress.toValue = 0
            progress.duration = Double(seconds)
            progress.fillMode = .forwards
            progress.isRemovedOnCompletion = false
            timerRing.isHidden = false
            timerRing.add(progress, forKey: "remaining")
        }
        let ticker = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in self?.tick() }
        timer = ticker
        RunLoop.main.add(ticker, forMode: .common)
        updateControls()
        tick()
    }

    @objc func cancelCountdown() {
        guard timer != nil else { return }
        timerRing.removeAllAnimations()
        timerRing.isHidden = true
        timer?.invalidate()
        timer = nil
        countdown.isHidden = true
        countdown.text = nil
        updateControls()
    }

    private func tick() {
        let seconds = Int(ceil(deadline - ProcessInfo.processInfo.systemUptime))
        guard seconds > 0 else {
            cancelCountdown()
            capture()
            return
        }
        guard countdown.text != String(seconds) else { return }
        countdown.isHidden = false
        countdown.text = String(seconds)
        UISelectionFeedbackGenerator().selectionChanged()
        UIAccessibility.post(notification: .announcement, argument: countdown.text)
        if !UIAccessibility.isReduceMotionEnabled {
            countdown.transform = CGAffineTransform(scaleX: 1.24, y: 1.24)
            SCConstants.animate { self.countdown.transform = .identity }
        }
    }

    private func capture() {
        guard ready, !busy, visible else { return }
        toolBar.showSlider(false)
        previewView.shutterFeedback()
        if demo { openSample(aspect: finderAspect); return }
        busy = true
        let mode = settings.autoSaveMode
        let flash = SCFlashState(rawValue: settings.flashMode)?.avFlashMode ?? .auto
        camera.takePhoto(aspect: ratio.aspectRatio, orientation: orientation,
                         captureAngle: previewView.captureAngle, flash: flash) { [weak self] result in
            guard let self else { return }
            self.busy = false
            switch result {
            case .success(let source):
                self.presentEditor(source, capture: true, autoSave: mode != 0)
            case .failure(let error):
                if !self.ready { self.resume() }
                self.deliverProblem(error, title: "拍照失败")
            }
        }
    }

    func presentEditor(_ source: SCPhotoSource, capture: Bool = false, autoSave: Bool = false) {
        pendingEditor = SCPhotoPreviewVC(source: source, capture: capture, autoSave: autoSave)
        _ = deliverPending()
    }

    func deliverProblem(_ error: Error, title: String) {
        pendingProblem = (error, title)
        _ = deliverPending()
    }

    /// A call or a lock-screen transition can race the capture delegate.
    func deliverPending() -> Bool {
        guard visible, presentedViewController == nil, UIApplication.shared.applicationState == .active else { return false }
        if let editor = pendingEditor {
            pendingEditor = nil
            present(editor, animated: !UIAccessibility.isReduceMotionEnabled)
            return true
        }
        if let problem = pendingProblem {
            pendingProblem = nil
            showProblem(problem.0, title: problem.1)
        }
        return false
    }
}
