import UIKit

final class SCPhotoPreviewVC: UIViewController {
    private let source: SCPhotoSource
    private let capture: Bool
    private let autoSave: Bool
    private let stage = SCStageView()
    private let photo = SCFilterView()
    private let histogram = SCLuminanceHistogram()
    private let header = UILabel()
    private let dimensions = UILabel()
    private let exportButton = UIButton(type: .system)
    private var options = SCExportOptions()
    private lazy var export = SCExportSession(source)
    private let exitCanvas = UIButton.icon("arrow.down.right.and.arrow.up.left", "退出全屏")
    private let retry = UIButton(type: .system)
    private let notice = UILabel()
    private var strengthMode = false
    private var immersive = false
    private var previewFailed = false
    private var originalBackedUp = false
    private var noticeDismissal: DispatchWorkItem?
    private let close = UIButton.icon("xmark", "返回相机")
    private let reframe = UIButton.icon("crop", "重新构图")
    private let more = UIButton.icon("ellipsis.circle", "更多操作")
    private let share = UIButton.icon("square.and.arrow.up", "分享照片")
    private let undo = UIButton.icon("arrow.uturn.backward", "撤销")
    private let redo = UIButton.icon("arrow.uturn.forward", "重做")
    private let reset = UIButton.icon("arrow.counterclockwise", "还原原图")
    private let save = UIButton(type: .system)
    private let parameters = SCParameterListView()
    private let slider = SCParameterEditorView()
    private let filters = SCFilterOptionView()
    private let activity = UIActivityIndicatorView(style: .medium)
    private var basePreview: CGImage?
    private var shownFraming: SCFraming?
    private var sample: CGImage?
    private var history = SCEditHistory()
    private var draftID: UUID?
    private var draftEdit: SCEditHistory.Edit?
    private var selection = SCFilterParameter.presetTemplates
    private var saved = [SCExportOptions.Key]()
    private var busy = false
    private var loaded = false
    private var appeared = false
    private var autoSavePending: Bool { autoSave && !didStartAutoSave }
    private var defaultKey: SCExportOptions.Key { SCExportOptions().key(source, SCEditHistory.Edit()) }
    private var currentSaved: Bool {
        if previewFailed { return originalBackedUp || saved.contains(defaultKey) }
        if saved.contains(options.key(source, history.current)) { return true }
        return originalBackedUp && options.preservesCapture(source, history.current) && (!source.isCropped || source.isRawOnly)
    }

    init(source: SCPhotoSource, capture: Bool, autoSave: Bool, fromHome: Bool = false,
         draft: (UUID, SCEditHistory.Edit)? = nil) {
        self.capture = capture
        self.source = source
        self.autoSave = autoSave
        super.init(nibName: nil, bundle: nil)
        if fromHome {
            close.accessibilityIdentifier = "返回首页"
            close.accessibilityLabel = "返回首页"
        }
        if let draft {
            draftID = draft.0
            draftEdit = draft.1
            history = SCEditHistory(startingWith: draft.1)
        }
        modalPresentationStyle = .fullScreen
        modalTransitionStyle = .crossDissolve
    }

    required init?(coder: NSCoder) { fatalError() }
    override var preferredStatusBarStyle: UIStatusBarStyle { .lightContent }
    override func loadView() { view = stage }

    override func viewDidLoad() {
        super.viewDidLoad()
        stage.controlsHeight = 214
        stage.layoutContent = { [weak self] in self?.layoutContent() }
        [photo, histogram, close, header, dimensions, exportButton, reframe, more, activity, notice, retry].forEach(stage.canvas.addSubview)
        stage.addSubview(exitCanvas)
        exitCanvas.isHidden = true
        exitCanvas.backgroundColor = .black.withAlphaComponent(0.5)
        exitCanvas.layer.cornerRadius = 22
        exitCanvas.onPress { [weak self] in self?.toggleCanvas() }
        retry.tintColor = SCConstants.themeColor
        retry.titleLabel?.numberOfLines = 0
        retry.titleLabel?.textAlignment = .center
        retry.isHidden = true
        retry.onPress { [weak self] in self?.loadPreview() }
        notice.font = .systemFont(ofSize: 13, weight: .medium)
        notice.layer.cornerRadius = 12
        notice.backgroundColor = .black.withAlphaComponent(0.8)
        notice.clipsToBounds = true
        notice.textAlignment = .center
        notice.numberOfLines = 0
        notice.isHidden = true
        [parameters, slider, filters, undo, redo, reset, share, save].forEach(stage.controls.addSubview)
        header.font = .systemFont(ofSize: 16, weight: .semibold)
        dimensions.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        dimensions.textColor = SCConstants.secondary
        exportButton.accessibilityIdentifier = "导出设置"
        exportButton.accessibilityLabel = "导出设置"
        exportButton.accessibilityHint = "选择保存和分享照片的格式、尺寸和画质"
        exportButton.onPress { [weak self] in self?.presentExportOptions() }
        exportButton.isHidden = true
        dimensions.isAccessibilityElement = false
        for label in [header, dimensions] {
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.7
        }
        save.backgroundColor = SCConstants.themeColor
        save.layer.cornerRadius = 22
        save.setTitleColor(.black, for: .normal)
        save.setTitleColor(.black, for: .disabled)
        save.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        save.accessibilityIdentifier = "保存照片"
        close.onPress { [weak self] in self?.closeEditor() }
        save.onPress { [weak self] in self?.savePhoto() }
        share.onPress { [weak self] in
            guard let self else { return }
            self.sharePhoto(raw: self.previewFailed)
        }
        undo.onPress { [weak self] in self?.history.undo(); self?.refresh() }
        redo.onPress { [weak self] in self?.history.redo(); self?.refresh() }
        reframe.onPress { [weak self] in self?.presentReframe() }
        reset.onPress { [weak self] in self?.history.restore(); self?.refresh() }
        filters.onSelect = { [weak self] template in
            guard let self else { return }
            if template.name == self.history.current.name, self.history.current.canBlend {
                self.choose(.presetTemplates, strength: true)
            } else { self.select(template) }
        }
        filters.manage = { [weak self] name, delete in self?.managePreset(name: name, delete: delete) }
        parameters.onStrength = { [weak self] in self?.choose(.presetTemplates, strength: true) }
        parameters.onSelect = { [weak self] in self?.choose($0) }
        parameters.onReset = { [weak self] parameter in
            guard let self else { return }
            if parameter == .presetTemplates { self.select(SCFilterTemplate.templates[0]) }
            else { self.history.change(parameter, uiValue: nil); self.refresh() }
        }
        slider.reset.onPress { [weak self] in
            guard let self else { return }
            if self.strengthMode { self.history.setStrength(100) }
            else { self.history.change(self.selection, uiValue: nil) }
            self.refresh()
        }
        slider.slider.addTarget(self, action: #selector(beginAdjustment), for: .touchDown)
        slider.slider.addTarget(self, action: #selector(endAdjustment), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.onChange = { [weak self] value in
            guard let self else { return }
            if self.strengthMode {
                self.history.setStrength(value)
                self.header.text = self.history.current.title
            } else { self.history.change(self.selection, uiValue: value) }
            self.photo.apply(self.history.current)
            if self.slider.slider.isTracking { self.updateActions() }
            else { self.refresh(render: false) }
        }
        photo.onToggleCanvas = { [weak self] in self?.toggleCanvas() }
        photo.onCompare = { [weak self] comparing in
            guard let self else { return }
            self.header.text = comparing ? "原图对比" : self.history.current.title
            self.exitCanvas.accessibilityValue = comparing ? "原图对比" : nil
            self.header.textColor = comparing ? SCConstants.themeColor : .white
        }
        photo.onRenderError = { [weak self] in self?.showProblem(SCError.error("请还原参数后重试。"), title: "无法预览") }
        histogram.onMask = { [weak self] mask in self?.photo.setWarning(mask) }
        histogram.onPress { [weak self] in
            guard let self else { return }
            self.histogram.isSelected.toggle()
            self.histogram.update(self.photo.displayedImage)
            UISelectionFeedbackGenerator().selectionChanged()
        }
        photo.onDisplay = { [weak self] image in
            guard let self, !self.immersive, !self.histogram.isHidden else { return }
            self.histogram.update(image)
        }
        more.showsMenuAsPrimaryAction = true
        updateMenu()
        slider.isHidden = true
        updateActions()
        activity.startAnimating()
        loadPreview()
    }

    private func toggleCanvas() {
        guard loaded, !busy else { return }
        immersive.toggle()
        photo.setComparison(false)
        if immersive { stage.insertSubview(photo, belowSubview: exitCanvas) }
        else { stage.canvas.insertSubview(photo, at: 0) }
        exitCanvas.isHidden = !immersive
        if !histogram.isHidden { histogram.update(immersive ? nil : photo.displayedImage) }
        stage.canvas.isHidden = immersive
        stage.controls.isHidden = immersive
        stage.setNeedsLayout()
        stage.layoutIfNeeded()
        UIAccessibility.post(notification: .layoutChanged, argument: immersive ? exitCanvas : close)
    }

    override func accessibilityPerformEscape() -> Bool {
        if immersive { toggleCanvas() } else { closeEditor() }
        return true
    }

    private func updateMenu() {
        var actions = [
            UIAction(title: draftID == nil ? "存为草稿" : "更新草稿", image: UIImage(systemName: "square.stack")) { [weak self] _ in
                self?.saveDraft()
            },
            UIAction(title: "导出设置", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
                self?.presentExportOptions()
            },
            UIAction(title: "亮度直方图", image: UIImage(systemName: "chart.bar.fill"),
                     state: histogram.isHidden ? .off : .on) { [weak self] _ in
                guard let self else { return }
                self.histogram.isHidden.toggle()
                self.histogram.update(self.photo.displayedImage)
                self.updateMenu()
            },
            UIAction(title: "照片信息", image: UIImage(systemName: "info.circle")) { [weak self] _ in
                guard let self else { return }
                let key = self.options.key(self.source, self.history.current)
                var summary = "\(self.source.information)\n\n当前导出\n\(key.resolution) · \(key.format.title) · \(self.options.qualityTitle)"
                if let data = self.export.cached(self.history.current, self.options) {
                    summary += "\n文件约 " + ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
                }
                let info = UIAlertController(title: "照片信息", message: summary, preferredStyle: .alert)
                info.addAction(UIAlertAction(title: "好", style: .default))
                self.present(info, animated: true)
            },
            UIAction(title: "保存为预设", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in
                self?.namePreset()
            }
        ]
        // Reopened camera drafts still own the full sensor frame outside the capture crop.
        if (capture || (draftID != nil && source.isCropped)) && !source.isRawOnly &&
            !originalBackedUp && (source.isCropped || !saved.contains(defaultKey)) {
            actions.append(UIAction(title: "保留未裁切原片", image: UIImage(systemName: "photo.badge.plus")) { [weak self] _ in
                self?.savePhoto(backup: true)
            })
        }
        if source.originalDNG != nil {
            actions.append(UIAction(title: "导出原始 DNG", image: UIImage(systemName: "doc")) { [weak self] _ in
                self?.sharePhoto(raw: true)
            })
        }
        more.menu = UIMenu(children: actions)
    }

    private func presentExportOptions() {
        guard loaded, !busy else { return }
        history.endDrag()
        let settings = SCExportOptionsVC(session: export, edit: history.current, options: options) { [weak self] options in
            self?.options = options
            self?.refresh(render: false)
        }
        let nav = UINavigationController(rootViewController: settings)
        nav.overrideUserInterfaceStyle = .dark
        nav.navigationBar.tintColor = SCConstants.themeColor
        nav.modalPresentationStyle = .formSheet
        nav.sheetPresentationController?.prefersGrabberVisible = true
        present(nav, animated: true)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        if !appeared, let warning = source.captureWarning { announce(warning) }
        appeared = true
        startAutoSaveIfNeeded()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        export.clear()
        SCImageRenderer.context.clearCaches()
    }

    private func layoutContent() {
        let canvas = stage.canvas.bounds
        let controls = stage.controls.bounds
        close.frame = CGRect(x: 4, y: 2, width: 48, height: 48)
        more.frame = CGRect(x: canvas.width - 52, y: 2, width: 48, height: 48)
        reframe.frame = CGRect(x: canvas.width - 100, y: 2, width: 48, height: 48)
        let margin = max(52, min(100, (canvas.width - 144) / 2))
        let textWidth = max(0, canvas.width - margin - 100)
        header.frame = CGRect(x: margin, y: 5, width: textWidth, height: 22)
        dimensions.frame = CGRect(x: margin, y: 27, width: textWidth, height: 18)
        exportButton.frame = CGRect(x: margin, y: 2, width: textWidth, height: 48)
        let viewport = CGRect(x: 0, y: 54, width: canvas.width, height: max(0, canvas.height - 58))
        let full = stage.canvas.frame.union(stage.controls.frame)
        photo.frame = immersive ? full : viewport
        exitCanvas.frame = CGRect(x: full.minX + 10, y: full.minY + 6, width: 44, height: 44)
        retry.frame = viewport.insetBy(dx: 16, dy: 0)
        let noticeWidth = max(0, min(viewport.width - 28, 440))
        let noticeHeight = min(viewport.height, notice.sizeThatFits(CGSize(width: max(1, noticeWidth - 22), height: 100)).height + 18)
        notice.frame = CGRect(x: viewport.midX - noticeWidth / 2, y: viewport.maxY - noticeHeight - 10,
                              width: noticeWidth, height: noticeHeight)
        activity.center = CGPoint(x: canvas.midX, y: canvas.midY)
        let plotWidth = min(156, max(108, canvas.width * 0.4), photo.bounds.height * 0.84)
        histogram.frame = CGRect(x: 12, y: photo.frame.minY + 10, width: plotWidth, height: max(44, plotWidth * 0.51))
        let width = min(controls.width, 620)
        let x = (controls.width - width) / 2
        let stacked = (stage.isWide || width < 290) && controls.height >= 254
        let y = max(0, (controls.height - (stacked ? 258 : 204)) / 2)
        parameters.frame = CGRect(x: x, y: y, width: width, height: 46)
        filters.frame = CGRect(x: x, y: y + 48, width: width, height: 90)
        slider.frame = filters.frame
        let rowY = y + 150
        let actions = [undo, redo, reset, share]
        let saveWidth = stacked ? width - 28 : max(68, min(156, width - 194))
        let span = stacked ? width : width - saveWidth - 14
        for (index, button) in actions.enumerated() {
            button.frame = CGRect(x: x + CGFloat(index) * span / 4, y: rowY, width: span / 4, height: 46)
        }
        save.frame = CGRect(x: x + width - saveWidth - 14, y: rowY + (stacked ? 58 : 0), width: saveWidth, height: 46)
    }

    private func announce(_ message: String) {
        noticeDismissal?.cancel()
        notice.text = message
        notice.isHidden = false
        stage.setNeedsLayout()
        UIAccessibility.post(notification: .announcement, argument: message)
        let dismiss = DispatchWorkItem { [weak self] in self?.notice.isHidden = true }
        noticeDismissal = dismiss
        DispatchQueue.main.asyncAfter(deadline: .now() + 6, execute: dismiss)
    }

    private func loadPreview() {
        previewFailed = false
        retry.isHidden = true
        activity.startAnimating()
        updateActions()
        let limit = Int(min(2048, max(1280, max(view.bounds.width, view.bounds.height) * traitCollection.displayScale)))
        DispatchQueue.global(qos: .userInitiated).async { [weak self, source] in
            let result = Result { try source.preview(maxPixel: limit) }
            let thumbnail = (try? result.get()).flatMap { image -> CGImage? in
                let input = CIImage(cgImage: image)
                let scale = min(1, 220 / max(input.extent.width, input.extent.height))
                let resized = input.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
                return SCImageRenderer.context.createCGImage(resized, from: resized.extent.integral)
            }
            DispatchQueue.main.async {
                guard let self else { return }
                self.activity.stopAnimating()
                switch result {
                case .success(let image):
                    self.loaded = true
                    self.sample = thumbnail ?? image
                    self.basePreview = image
                    self.refresh()
                case .failure(let error):
                    self.previewFailed = true
                    self.retry.setTitle(error.localizedDescription + "\n点按重试预览", for: .normal)
                    self.retry.isHidden = false
                    self.header.text = "原始照片"
                    self.dimensions.text = self.source.format
                    self.updateActions()
                }
            }
        }
    }

    private var didStartAutoSave = false
    private func startAutoSaveIfNeeded() {
        guard autoSavePending, appeared else { return }
        didStartAutoSave = true
        savePhoto(automatic: true)
    }

    private func reloadFilters() {
        guard let sample else { return }
        filters.load(sample: history.current.framing.preview(sample), customs: SCCustomFilterManager.shared.allFilters().map { $0.toTemplate() })
    }

    private func presentReframe() {
        guard let basePreview, !busy else { return }
        history.endDrag()
        let edit = history.current
        busy = true
        updateActions()
        SCImageRenderer.exportQueue.async { [weak self] in
            let graded = SCImageRenderer.preview(basePreview, parameters: edit.parameters) ?? basePreview
            DispatchQueue.main.async {
                guard let self else { return }
                self.busy = false
                self.updateActions()
                let editor = SCReframeVC(image: graded, framing: edit.framing) { [weak self] framing in
                    guard let self else { return }
                    let crop = framing.rect(in: self.source.size)
                    guard crop != self.history.current.framing.rect(in: self.source.size) else { return }
                    self.history.reframe(crop.size == self.source.size ? SCFraming() : framing)
                    self.refresh()
                }
                self.present(editor, animated: !UIAccessibility.isReduceMotionEnabled)
            }
        }
    }

    private func select(_ template: SCFilterTemplate) {
        history.select(template)
        refresh()
    }

    private func choose(_ parameter: SCFilterParameter, strength: Bool = false) {
        guard selection != parameter || strength != strengthMode else { return }
        history.endDrag()
        selection = parameter
        strengthMode = strength
        let presets = parameter == .presetTemplates && !strength
        filters.isHidden = !presets
        slider.isHidden = presets
        let visible: UIView = presets ? filters : slider
        visible.alpha = 0
        SCConstants.animate { visible.alpha = 1 }
        UISelectionFeedbackGenerator().selectionChanged()
        refresh(render: false)
    }

    @objc private func beginAdjustment() { history.beginDrag() }
    @objc private func endAdjustment() {
        history.endDrag()
        refresh(render: false)
    }

    private func refresh(render: Bool = true) {
        let edit = history.current
        if shownFraming != edit.framing, let basePreview {
            photo.setImage(edit.framing.preview(basePreview))
            shownFraming = edit.framing
            reloadFilters()
        }
        if render { photo.apply(edit) }
        if strengthMode && !edit.canBlend {
            strengthMode = false
            filters.isHidden = false
            slider.isHidden = true
        }
        header.text = edit.title
        reframe.tintColor = edit.framing.aspect == nil ? .white : SCConstants.themeColor
        reframe.accessibilityValue = edit.framing.aspect == nil ? "原比例" : "已裁切"
        let key = options.key(source, edit)
        let type = source.raw != nil && options.preservesCapture(source, edit) ? source.format : options.format.title
        dimensions.text = "\(key.resolution) · \(type) ﹀"
        dimensions.textColor = options == SCExportOptions() ? SCConstants.secondary : SCConstants.themeColor
        exportButton.accessibilityValue = "\(key.resolution) · \(options.format.title) · \(options.qualityTitle)"
        filters.select(name: edit.name, strength: edit.strength, scroll: render)
        parameters.refresh(selected: selection, edit: edit, strengthMode: strengthMode)
        if strengthMode { slider.configure(.presetTemplates, value: Float(edit.strength), reference: 100) }
        else if let key = selection.key, let value = edit.values[key], let baseline = edit.baseline[key] {
            slider.configure(selection, value: value, reference: baseline)
        }
        updateActions()
    }

    private func updateActions() {
        let ready = !busy && loaded && !autoSavePending
        close.isEnabled = !busy && !autoSavePending && (!capture || loaded || previewFailed)
        retry.isEnabled = !busy
        more.isEnabled = ready
        exportButton.isHidden = !loaded
        exportButton.isEnabled = ready
        reframe.isEnabled = ready
        filters.isUserInteractionEnabled = ready
        parameters.isUserInteractionEnabled = ready
        slider.isUserInteractionEnabled = ready
        let recover = previewFailed && !busy && !autoSavePending
        share.isEnabled = ready || (recover && source.originalDNG != nil)
        share.accessibilityLabel = previewFailed && source.originalDNG != nil ? "导出原始 DNG" : "分享照片"
        undo.isEnabled = ready && history.canUndo
        redo.isEnabled = ready && history.canRedo
        reset.isEnabled = ready && !history.current.isOriginal
        save.isEnabled = (ready || (recover && (capture || draftID != nil))) && !currentSaved
        save.alpha = save.isEnabled ? 1 : 0.55
        save.setTitle(busy ? "处理中…" : currentSaved ? "已保存" : previewFailed ? "保留原片" : "保存", for: .normal)
    }

    private func addDraftAction(to alert: UIAlertController, leave: Bool) {
        guard draftEdit != history.current else { return }
        let title = (draftID == nil ? "存为草稿" : "更新草稿") + (leave ? "并返回" : "")
        alert.addAction(UIAlertAction(title: title, style: .default) { [weak self] _ in
            self?.saveDraft(leave: leave)
        })
    }

    private func saveDraft(leave: Bool = false) {
        // The store can use its own thumbnail or a DNG placeholder even if preview failed.
        guard !busy else { return }
        history.endDrag()
        let edit = history.current
        busy = true
        updateActions()
        let task = SCPhotoLibrary.SaveTask()
        SCDraftStore.shared.save(id: draftID, source: source, edit: edit) { [weak self] result in
            task.end()
            guard let self else { return }
            self.busy = false
            switch result {
            case .success(let id):
                self.draftID = id
                self.draftEdit = edit
                self.updateMenu()
                if leave { self.dismiss(animated: !UIAccessibility.isReduceMotionEnabled) }
                else { self.announce("已保存到本机草稿") }
            case .failure(let error):
                self.showProblem(error, title: "草稿未保存")
            }
            self.updateActions()
        }
    }

    private func closeEditor() {
        guard !busy else { return }
        history.endDrag()
        let animate = !UIAccessibility.isReduceMotionEnabled
        let state = SCExitState(capture: capture, backedUp: originalBackedUp, draft: draftEdit,
                                current: history.current, saved: saved, original: defaultKey)
        func atRiskOriginal(including next: SCExportOptions.Key? = nil) -> String? {
            guard state.needsOriginal(including: next) else { return nil }
            return source.originalDNG == nil ? "原片" : "原始 DNG"
        }
        if draftEdit == history.current {
            dismiss(animated: animate)
            return
        }
        if state.needsDraftUpdate && (currentSaved || state.exported) {
            let alert = UIAlertController(title: "更新本机草稿？",
                                          message: "成片已保存到相册。更新草稿后，下次可以继续调整这次的编辑参数。", preferredStyle: .alert)
            addDraftAction(to: alert, leave: true)
            alert.addAction(UIAlertAction(title: "继续编辑", style: .cancel))
            alert.addAction(UIAlertAction(title: "保留旧草稿", style: .destructive) { [weak self] _ in self?.dismiss(animated: animate) })
            present(alert, animated: true)
            return
        }
        let unsavedCapture = state.needsOriginal() && saved.isEmpty
        let unsavedEdit = state.needsDraftUpdate || (!history.current.isOriginal && !currentSaved && !state.exported)
        if !unsavedCapture && !unsavedEdit {
            guard let original = atRiskOriginal() else {
                dismiss(animated: animate)
                return
            }
            let alert = UIAlertController(title: "保留\(original)？",
                                          message: "成片已保存。放弃原片后将无法找回\(original)。", preferredStyle: .alert)
            alert.addAction(UIAlertAction(title: "保留原片并返回", style: .default) { [weak self] _ in
                self?.savePhoto(backup: true, returnToCamera: true)
            })
            addDraftAction(to: alert, leave: true)
            alert.addAction(UIAlertAction(title: "继续编辑", style: .cancel))
            alert.addAction(UIAlertAction(title: "放弃原片", style: .destructive) { [weak self] _ in self?.dismiss(animated: animate) })
            present(alert, animated: true)
            return
        }

        // Explain both outcomes before saving so leaving never prompts a second time.
        let message: String?
        if !previewFailed, let original = atRiskOriginal(including: options.key(source, history.current)) {
            message = "直接保存仅保留成片。选择存为草稿可同时保留\(original)和调整。"
        } else if state.needsDraftUpdate {
            message = "更新草稿可保留本次调整。保存到相册只导出成片，草稿仍为上次的版本。"
        } else if unsavedCapture {
            message = "放弃后将无法找回这张照片。"
        } else if let original = atRiskOriginal() {
            message = "放弃调整也会丢失尚未保存的\(original)。"
        } else {
            message = nil
        }
        let alert = UIAlertController(title: unsavedCapture ? "照片尚未保存" : "放弃未保存的调整？",
                                      message: message, preferredStyle: .alert)
        addDraftAction(to: alert, leave: true)
        alert.addAction(UIAlertAction(title: "保存并返回", style: .default) { [weak self] _ in self?.savePhoto(returnToCamera: true) })
        alert.addAction(UIAlertAction(title: "继续编辑", style: .cancel))
        alert.addAction(UIAlertAction(title: "放弃", style: .destructive) { [weak self] _ in self?.dismiss(animated: animate) })
        present(alert, animated: true)
    }

    private func savePhoto(automatic: Bool = false, backup: Bool = false, returnToCamera: Bool = false) {
        guard !busy, automatic || backup || !currentSaved else { return }
        let preserveOriginal = backup || (previewFailed && !automatic)
        let edit = automatic ? SCEditHistory.Edit() : history.current
        let settings = automatic ? SCExportOptions() : options
        busy = true
        updateActions()
        let completion: SCPhotoLibrary.Completion = { [weak self] result in
            guard let self else { return }
            self.busy = false
            switch result {
            case .success(let bytes):
                if preserveOriginal {
                    self.originalBackedUp = true
                    self.announce("已将未裁切原片保存到相册")
                } else {
                    self.saved.append(settings.key(self.source, edit))
                    if automatic {
                        UIAccessibility.post(notification: .announcement, argument: "已保存到相册")
                    } else {
                        let size = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
                        self.announce("已保存到相册 · \(size)")
                    }
                }
                self.updateMenu()
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                if returnToCamera { self.dismiss(animated: !UIAccessibility.isReduceMotionEnabled) }
            case .failure(let error):
                self.showSaveFailure(error, leave: returnToCamera)
            }
            self.updateActions()
        }
        SCPhotoLibrary.save(export, edit: preserveOriginal ? nil : edit, options: settings, completion: completion)
    }

    private func showSaveFailure(_ error: Error, leave: Bool) {
        let alert = UIAlertController(title: "照片尚未写入相册", message: error.localizedDescription, preferredStyle: .alert)
        if case SCError.photoAccess = error {
            alert.addAction(UIAlertAction(title: "前往设置", style: .default) { _ in
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            })
        }
        addDraftAction(to: alert, leave: leave)
        if source.originalDNG != nil {
            alert.addAction(UIAlertAction(title: "导出原始 DNG", style: .default) { [weak self] _ in self?.sharePhoto(raw: true) })
        }
        if loaded {
            alert.addAction(UIAlertAction(title: "分享副本", style: .default) { [weak self] _ in self?.sharePhoto() })
        }
        alert.addAction(UIAlertAction(title: "稍后再试", style: .cancel))
        present(alert, animated: true)
    }

    private func sharePhoto(raw: Bool = false) {
        guard !busy, raw ? source.originalDNG != nil : loaded else { return }
        busy = true
        updateActions()
        let edit = history.current
        SCImageRenderer.exportQueue.async { [weak self, source, export, options] in
            let result = Result { () throws -> URL in
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(raw ? "dng" : options.format.fileExtension)
                let data: Data
                if raw {
                    guard let original = source.originalDNG else { throw SCError.error("原始 DNG 不可用。") }
                    data = original
                } else {
                    data = try autoreleasepool { try export.shareData(edit, options) }
                }
                try data.write(to: url, options: .atomic)
                return url
            }
            DispatchQueue.main.async {
                guard let self else {
                    if let url = try? result.get() { try? FileManager.default.removeItem(at: url) }
                    return
                }
                self.busy = false
                self.updateActions()
                switch result {
                case .success(let url):
                    let sheet = UIActivityViewController(activityItems: [url], applicationActivities: nil)
                    sheet.popoverPresentationController?.sourceView = raw ? self.more : self.share
                    sheet.completionWithItemsHandler = { [weak self] _, _, _, error in
                        try? FileManager.default.removeItem(at: url)
                        if let error { self?.showProblem(error, title: "分享失败") }
                    }
                    self.present(sheet, animated: true)
                case .failure(let error): self.showProblem(error, title: "导出失败")
                }
            }
        }
    }

    private func managePreset(name: String, delete: Bool) {
        guard !busy else { return }
        let manager = SCCustomFilterManager.shared
        guard let id = manager.allFilters().first(where: { $0.name == name })?.id else { return }
        if !delete { namePreset(existing: (id, name)); return }
        let alert = UIAlertController(title: "删除「\(name)」？", message: "当前照片和已保存的照片不会改变。", preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            guard let self else { return }
            do {
                try manager.deleteFilter(id: id)
                self.history.rename(name, to: "未命名调整")
                self.reloadFilters()
                self.refresh(render: false)
            } catch { self.showProblem(error, title: "无法删除预设") }
        })
        present(alert, animated: true)
    }

    private func namePreset(existing: (id: String, name: String)? = nil) {
        let manager = SCCustomFilterManager.shared
        let reserved = Set(SCFilterTemplate.templates.map(\.name) + ["未命名调整", "手动调整", "重新构图"] +
                           manager.allFilters().filter { $0.id != existing?.id }.map(\.name))
        let alert = UIAlertController(title: existing == nil ? "保存为预设" : "重命名预设",
                                      message: "名称最多 24 个字符，不能与已有名称重复。", preferredStyle: .alert)
        alert.addTextField {
            $0.placeholder = "预设名称"
            $0.text = existing?.name
            $0.clearButtonMode = .whileEditing
        }
        guard let field = alert.textFields?.first else { return }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        let confirm = UIAlertAction(title: "保存", style: .default) { [weak self, weak field] _ in
            guard let self, let name = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            do {
                if let existing {
                    try manager.updateFilter(id: existing.id, name: name, parameters: nil)
                    self.history.rename(existing.name, to: name)
                } else {
                    let preset = try manager.saveFilter(name: name, parameters: self.history.current.values)
                    self.history.select(preset.toTemplate())
                }
                self.reloadFilters()
                self.choose(.presetTemplates)
                self.refresh()
                self.announce("已保存「\(name)」 · 长按可管理")
            } catch { self.showProblem(error, title: "无法保存预设") }
        }
        confirm.isEnabled = false
        field.addAction(UIAction { [weak field, weak confirm] _ in
            let text = field?.text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            confirm?.isEnabled = !text.isEmpty && text.count <= 24 && text != existing?.name && !reserved.contains(text)
        }, for: .editingChanged)
        alert.addAction(confirm)
        present(alert, animated: true)
    }
}
