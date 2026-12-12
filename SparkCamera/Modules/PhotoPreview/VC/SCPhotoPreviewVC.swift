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
    private let close = UIButton.icon("xmark", "返回相机")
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
    private var sample: CGImage?
    private var history = SCEditHistory()
    private var selection = SCFilterParameter.presetTemplates
    private var saved = [[String: Float]]()
    private var busy = false
    private var loaded = false
    private var appeared = false
    private var autoSavePending: Bool { autoSave && !didStartAutoSave }
    private var currentSaved: Bool { saved.contains(history.current.values) }

    init(source: SCPhotoSource, capture: Bool, autoSave: Bool) {
        self.capture = capture
        self.source = source
        self.autoSave = autoSave
        super.init(nibName: nil, bundle: nil)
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
        [photo, histogram, close, header, dimensions, more, activity].forEach(stage.canvas.addSubview)
        [parameters, slider, filters, undo, redo, reset, share, save].forEach(stage.controls.addSubview)
        header.font = .systemFont(ofSize: 16, weight: .semibold)
        dimensions.font = .monospacedDigitSystemFont(ofSize: 12, weight: .regular)
        dimensions.textColor = SCConstants.secondary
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
        share.onPress { [weak self] in self?.sharePhoto() }
        undo.onPress { [weak self] in self?.history.undo(); self?.refresh() }
        redo.onPress { [weak self] in self?.history.redo(); self?.refresh() }
        reset.onPress { [weak self] in self?.select(SCFilterTemplate.templates[0]) }
        filters.onSelect = { [weak self] in self?.select($0) }
        parameters.onSelect = { [weak self] in self?.choose($0) }
        parameters.onReset = { [weak self] parameter in
            guard let self else { return }
            if parameter == .presetTemplates { self.select(SCFilterTemplate.templates[0]) }
            else { self.history.change(parameter, uiValue: nil); self.refresh() }
        }
        slider.reset.onPress { [weak self] in
            guard let self else { return }
            self.history.change(self.selection, uiValue: nil)
            self.refresh()
        }
        slider.slider.addTarget(self, action: #selector(beginAdjustment), for: .touchDown)
        slider.slider.addTarget(self, action: #selector(endAdjustment), for: [.touchUpInside, .touchUpOutside, .touchCancel])
        slider.onChange = { [weak self] value in
            guard let self else { return }
            self.history.change(self.selection, uiValue: value)
            self.photo.apply(self.history.current)
            if self.slider.slider.isTracking { self.updateActions() }
            else { self.refresh(render: false) }
        }
        photo.onCompare = { [weak self] comparing in
            guard let self else { return }
            self.header.text = comparing ? "原图对比" : self.history.current.name
            self.header.textColor = comparing ? SCConstants.themeColor : .white
        }
        photo.onRenderError = { [weak self] in self?.showProblem(SCError.error("请还原参数后重试。"), title: "无法预览") }
        photo.onDisplay = { [weak self] image in
            guard let self, !self.histogram.isHidden else { return }
            self.histogram.update(image)
        }
        more.showsMenuAsPrimaryAction = true
        updateMenu()
        slider.isHidden = true
        updateActions()
        activity.startAnimating()
        loadPreview()
    }

    private func updateMenu() {
        var actions = [
            UIAction(title: "亮度直方图", image: UIImage(systemName: "chart.bar.fill"),
                     state: histogram.isHidden ? .off : .on) { [weak self] _ in
                guard let self else { return }
                self.histogram.isHidden.toggle()
                self.histogram.update(self.photo.displayedImage)
                self.updateMenu()
            },
            UIAction(title: "照片信息", image: UIImage(systemName: "info.circle")) { [weak self] _ in
                guard let self else { return }
                let info = UIAlertController(title: "照片信息", message: self.source.information, preferredStyle: .alert)
                info.addAction(UIAlertAction(title: "好", style: .default))
                self.present(info, animated: true)
            },
            UIAction(title: "保存为预设", image: UIImage(systemName: "plus.square.on.square")) { [weak self] _ in
                self?.namePreset()
            }
        ]
        if source.raw != nil {
            actions.append(UIAction(title: "导出原始 DNG", image: UIImage(systemName: "doc")) { [weak self] _ in
                self?.sharePhoto(raw: true)
            })
        }
        more.menu = UIMenu(children: actions)
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        appeared = true
        startAutoSaveIfNeeded()
    }

    override func didReceiveMemoryWarning() {
        super.didReceiveMemoryWarning()
        SCImageRenderer.context.clearCaches()
    }

    private func layoutContent() {
        let canvas = stage.canvas.bounds
        let controls = stage.controls.bounds
        close.frame = CGRect(x: 4, y: 2, width: 48, height: 48)
        more.frame = CGRect(x: canvas.width - 52, y: 2, width: 48, height: 48)
        header.frame = CGRect(x: 52, y: 5, width: canvas.width - 104, height: 22)
        dimensions.frame = CGRect(x: 52, y: 27, width: canvas.width - 104, height: 18)
        photo.frame = CGRect(x: 0, y: 54, width: canvas.width, height: max(0, canvas.height - 58))
        activity.center = CGPoint(x: canvas.midX, y: canvas.midY)
        let plotWidth = min(156, canvas.width * 0.4, photo.bounds.height * 0.7)
        histogram.frame = CGRect(x: 12, y: photo.frame.minY + 10, width: plotWidth, height: plotWidth * 0.46)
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

    private func loadPreview() {
        let limit = Int(min(2048, max(1280, max(view.bounds.width, view.bounds.height) * traitCollection.displayScale)))
        DispatchQueue.global(qos: .userInitiated).async { [weak self, source] in
            let result = Result { try (source.preview(maxPixel: limit), source.preview(maxPixel: 220)) }
            DispatchQueue.main.async {
                guard let self else { return }
                self.activity.stopAnimating()
                switch result {
                case .success(let (image, thumbnail)):
                    self.loaded = true
                    self.sample = thumbnail
                    self.photo.setImage(image)
                    self.reloadFilters()
                    self.refresh()
                    self.startAutoSaveIfNeeded()
                case .failure(let error):
                    self.close.isEnabled = true
                    self.showProblem(error, title: "无法打开照片")
                }
            }
        }
    }

    private var didStartAutoSave = false
    private func startAutoSaveIfNeeded() {
        guard autoSavePending, loaded, appeared else { return }
        didStartAutoSave = true
        savePhoto()
    }

    private func reloadFilters() {
        guard let sample else { return }
        filters.load(sample: sample, customs: SCCustomFilterManager.shared.allFilters().map { $0.toTemplate() })
    }

    private func select(_ template: SCFilterTemplate) {
        history.select(template)
        refresh()
    }

    private func choose(_ parameter: SCFilterParameter) {
        guard selection != parameter else { return }
        selection = parameter
        let presets = parameter == .presetTemplates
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
        if render { photo.apply(edit) }
        header.text = edit.name
        dimensions.text = "\(Int(source.size.width)) × \(Int(source.size.height))   \(edit.isOriginal ? source.format : "JPEG")"
        filters.select(name: edit.name, scroll: render)
        parameters.refresh(selected: selection, modified: edit.modified, scroll: !render)
        if let key = selection.key, let value = edit.values[key] { slider.configure(selection, value: value) }
        updateActions()
    }

    private func updateActions() {
        let ready = !busy && loaded && !autoSavePending
        close.isEnabled = !busy && !autoSavePending && (!capture || loaded)
        more.isEnabled = ready
        filters.isUserInteractionEnabled = ready
        parameters.isUserInteractionEnabled = ready
        slider.isUserInteractionEnabled = ready
        share.isEnabled = ready
        undo.isEnabled = ready && history.canUndo
        redo.isEnabled = ready && history.canRedo
        reset.isEnabled = ready && !history.current.isOriginal
        save.isEnabled = ready && !currentSaved
        save.alpha = save.isEnabled ? 1 : 0.55
        save.setTitle(busy ? "处理中…" : currentSaved ? "已保存" : "保存", for: .normal)
    }

    private func closeEditor() {
        guard !busy else { return }
        let animate = !UIAccessibility.isReduceMotionEnabled
        let unsavedCapture = capture && saved.isEmpty && loaded
        guard unsavedCapture || (!history.current.isOriginal && !currentSaved) else {
            dismiss(animated: animate)
            return
        }
        let alert = UIAlertController(title: unsavedCapture ? "照片尚未保存" : "放弃未保存的调整？",
                                      message: unsavedCapture ? "放弃后将无法找回这张照片。" : nil, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "保存照片", style: .default) { [weak self] _ in self?.savePhoto() })
        alert.addAction(UIAlertAction(title: "继续编辑", style: .cancel))
        alert.addAction(UIAlertAction(title: "放弃", style: .destructive) { [weak self] _ in self?.dismiss(animated: animate) })
        present(alert, animated: true)
    }

    private func savePhoto() {
        guard loaded, !busy, !currentSaved else { return }
        let edit = history.current
        busy = true
        updateActions()
        SCPhotoLibrary.save(source, edit: edit) { [weak self] result in
            guard let self else { return }
            self.busy = false
            switch result {
            case .success:
                self.saved.append(edit.values)
                UINotificationFeedbackGenerator().notificationOccurred(.success)
                UIAccessibility.post(notification: .announcement, argument: "已保存到相册")
            case .failure(let error): self.showProblem(error, title: "未能保存照片")
            }
            self.updateActions()
        }
    }

    private func sharePhoto(raw: Bool = false) {
        guard loaded, !busy else { return }
        busy = true
        updateActions()
        let params = history.current.parameters
        SCImageRenderer.exportQueue.async { [weak self, source] in
            let result = Result { () throws -> URL in
                let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
                    .appendingPathExtension(raw ? "dng" : "jpg")
                let data: Data
                if raw, let rawData = source.raw { data = rawData }
                else { data = try SCImageRenderer.jpeg(source, parameters: params) }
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

    private func namePreset() {
        let alert = UIAlertController(title: "保存为预设", message: "下次可直接在滤镜栏中使用。", preferredStyle: .alert)
        alert.addTextField { $0.placeholder = "预设名称" }
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "保存", style: .default) { [weak self, weak alert] _ in
            guard let self, let name = alert?.textFields?.first?.text?.trimmingCharacters(in: .whitespacesAndNewlines) else { return }
            let manager = SCCustomFilterManager.shared
            guard !name.isEmpty, name.count <= 24, !SCFilterTemplate.templates.contains(where: { $0.name == name }),
                  !manager.allFilters().contains(where: { $0.name == name }) else {
                self.showProblem(SCError.error("请使用 1 至 24 个字符，并避开已有名称。"), title: "无法保存预设")
                return
            }
            do {
                let preset = try manager.saveFilter(name: name, parameters: self.history.current.values)
                self.reloadFilters()
                self.choose(.presetTemplates)
                self.select(preset.toTemplate())
            } catch { self.showProblem(error, title: "无法保存预设") }
        })
        present(alert, animated: true)
    }
}
