import UIKit

/// Camera hardware is created only on a capture intent. Photo imports and drafts
/// remain available even with camera access disabled or restricted.
final class SCHomeVC: UIViewController {
    static let paper = UIColor(named: "StudioPaper") ?? .systemBackground
    private let ink = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.82, green: 0.9, blue: 0.88, alpha: 1) :
            UIColor(red: 0.10, green: 0.20, blue: 0.23, alpha: 1)
    }
    private let stage = SCStageView()
    private let brand = UIImageView(image: UIImage(named: "Brand"))
    private let titleLabel = UILabel()
    private let settings = UIButton.icon("gearshape", "拍摄选项", size: 20)
    private let cover = UIImageView(image: UIImage(named: "Highland"))
    private let lines = SCCompositionGuideView()
    private let grid = UIButton(type: .system)
    private let gridMenu = UIButton(type: .system)
    private let shutter = UIButton(type: .system)
    private let library = UIButton(type: .system)
    private let drafts = UIButton(type: .system)
    private let recent = UIButton(type: .system)
    private let divider = UIView()
    private let latestCover = UIImageView()
    private let importer = SCImportCoordinator()
    private var latest: SCDraftStore.Item?
    private var loading = false
    private var waiting: (() -> Void)?
    private var listRevision = 0
    var shortcut: SCShortcut?

    override func loadView() { view = stage }

    override func viewDidLoad() {
        super.viewDidLoad()
        stage.overrideUserInterfaceStyle = .unspecified
        stage.backgroundColor = Self.paper
        stage.controlsHeight = 218
        stage.layoutContent = { [weak self] in self?.layout() }
        [brand, titleLabel, settings, cover].forEach(stage.canvas.addSubview)
        [lines, gridMenu, grid].forEach(cover.addSubview)
        [shutter, library, drafts, recent, divider].forEach(stage.controls.addSubview)
        latestCover.contentMode = .scaleAspectFill
        latestCover.clipsToBounds = true
        latestCover.layer.cornerRadius = 8
        latestCover.layer.cornerCurve = .continuous
        latestCover.isAccessibilityElement = false
        recent.addSubview(latestCover)
        brand.layer.cornerCurve = .continuous
        brand.layer.cornerRadius = 12
        brand.clipsToBounds = true
        titleLabel.text = "Spark Camera"
        titleLabel.accessibilityTraits = .header
        titleLabel.font = UIFont(descriptor: UIFont.systemFont(ofSize: 28, weight: .semibold)
            .fontDescriptor.withDesign(.serif) ?? UIFont.systemFont(ofSize: 28).fontDescriptor, size: 28)
        titleLabel.textColor = ink
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.54
        settings.tintColor = ink
        settings.accessibilityLabel = "拍摄选项"
        settings.showsMenuAsPrimaryAction = true
        settings.menu = UIMenu(children: [
            UIAction(title: "相机设置", image: UIImage(systemName: "slider.horizontal.3")) { [weak self] _ in
                self?.showSettings()
            },
            UIAction(title: "操作指南", image: UIImage(systemName: "book")) { [weak self] _ in
                self?.presentShootingGuide()
            }
        ])
        brand.isAccessibilityElement = false
        cover.isAccessibilityElement = false
        cover.contentMode = .scaleAspectFill
        cover.layer.cornerCurve = .continuous
        cover.layer.cornerRadius = 24
        cover.clipsToBounds = true
        cover.isUserInteractionEnabled = true
        for button in [grid, gridMenu] {
            button.tintColor = .white
            button.backgroundColor = UIColor(white: 0.04, alpha: 0.57)
            button.layer.cornerRadius = 21
        }
        grid.accessibilityLabel = "显示构图线"
        grid.onPress { [weak self] in self?.toggleGuide() }
        gridMenu.accessibilityIdentifier = "取景构图"
        gridMenu.showsMenuAsPrimaryAction = true
        gridMenu.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        gridMenu.semanticContentAttribute = .forceRightToLeft
        gridMenu.setImage(UIImage(systemName: "chevron.down", withConfiguration:
            UIImage.SymbolConfiguration(pointSize: 11, weight: .bold)), for: .normal)
        styleAction(shutter, text: "拍摄", symbol: "camera.fill", primary: true)
        styleAction(library, text: "导入照片", symbol: "photo.on.rectangle", primary: false)
        shutter.onPress { [weak self] in _ = self?.perform(.shoot) }
        library.onPress { [weak self] in
            guard let self else { return }
            if self.importer.loading { self.importer.cancel() }
            else { _ = self.perform(.edit) }
        }
        divider.backgroundColor = .separator
        drafts.accessibilityIdentifier = "本机草稿"
        drafts.onPress { [weak self] in self?.openDrafts() }
        recent.onPress { [weak self] in
            guard let self else { return }
            if let item = self.latest { self.openDraft(item) }
            else { self.presentShootingGuide() }
        }
        importer.onLoading = { [weak self] active in self?.setLoading(active) }
        importer.onResult = { [weak self] result in
            self?.deliver { [weak self] in
                switch result {
                case .success(let source): self?.edit(source)
                case .failure(let error): self?.showProblem(error, title: "导入失败")
                }
            }
        }
        renderDrafts([])
        drafts.accessibilityValue = "正在载入"
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        refreshGuide()
        refreshDrafts()
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        resumePending()
    }

    private func styleAction(_ button: UIButton, text: String, symbol: String, primary: Bool) {
        var config = UIButton.Configuration.filled()
        config.title = text
        config.image = UIImage(systemName: symbol)
        config.preferredSymbolConfigurationForImage = .init(pointSize: 18, weight: .medium)
        config.imagePadding = 9
        config.baseForegroundColor = primary ? Self.paper : ink
        config.baseBackgroundColor = primary ? ink : ink.withAlphaComponent(0.09)
        config.contentInsets = .init(top: 4, leading: 4, bottom: 4, trailing: 4)
        config.cornerStyle = .fixed
        config.background.cornerRadius = 17
        button.configuration = config
        button.accessibilityIdentifier = text
        button.titleLabel?.adjustsFontSizeToFitWidth = true
        button.titleLabel?.minimumScaleFactor = 0.7
    }

    private func layout() {
        let canvas = stage.canvas.bounds
        let controls = stage.controls.bounds
        let side = stage.isWide
        guard canvas.width > 0, controls.width > 0 else { return }
        let margin = min(24, max(12, canvas.width * 0.052))
        let width = max(0, min(760, canvas.width - 2 * margin))
        let x = (canvas.width - width) / 2
        let header: CGFloat = canvas.height < 340 ? 56 : 76
        brand.isHidden = width < 210
        let titleIndent: CGFloat = brand.isHidden ? 0 : 53
        brand.frame = CGRect(x: x, y: header / 2 - 21, width: 42, height: 42)
        titleLabel.frame = CGRect(x: x + titleIndent, y: header / 2 - 20, width: max(0, width - titleIndent - 44), height: 40)
        settings.frame = CGRect(x: x + width - 44, y: header / 2 - 22, width: 44, height: 44)
        cover.frame = CGRect(x: x, y: header, width: width, height: max(0, canvas.height - header - (side ? margin : 0)))
        lines.frame = cover.bounds
        grid.frame = CGRect(x: max(0, width - 56), y: max(0, cover.bounds.height - 56), width: 44, height: 44)
        gridMenu.frame = CGRect(x: 12, y: grid.frame.minY, width: max(0, min(154, width - 76)), height: 44)
        let pad = side ? min(18, controls.width * 0.05) : margin
        let span = max(0, min(760, controls.width - 2 * pad))
        let left = (controls.width - span) / 2
        let stack = side && controls.height > 274
        let total: CGFloat = stack ? 260 : 194
        let top = max(0, (controls.height - total) / 2)
        let buttonWidth = stack ? span : max(0, (span - 12) / 2)
        shutter.frame = CGRect(x: left, y: top, width: buttonWidth, height: 56)
        library.frame = shutter.frame.offsetBy(dx: stack ? 0 : buttonWidth + 12, dy: stack ? 66 : 0)
        let start = library.frame.maxY + 12
        drafts.frame = CGRect(x: left, y: start, width: span, height: 60)
        divider.frame = CGRect(x: left + 37, y: start + 60, width: max(0, span - 37), height: 0.5)
        recent.frame = drafts.frame.offsetBy(dx: 0, dy: 61)
        latestCover.frame = CGRect(x: 1, y: 13, width: 34, height: 34)
        for row in [drafts, recent] {
            row.viewWithTag(71)?.frame = CGRect(x: row.bounds.width - 13, y: 23, width: 9, height: 14)
        }
    }

    private func refreshGuide() {
        let prefs = SCCameraSettingsManager.shared
        let chosen = SCCompositionType(rawValue: prefs.compositionGuideMode) ?? .off
        let mode = prefs.isCompositionGuideVisible ? chosen : .off
        lines.mode = mode
        gridMenu.setTitle((mode == .off ? "选择构图" : mode.title) + "  ", for: .normal)
        grid.setImage(UIImage(systemName: mode == .off ? "grid" : "eye.slash"), for: .normal)
        grid.accessibilityLabel = mode == .off ? "显示构图线" : "隐藏构图线"
        grid.accessibilityHint = "应用到下次拍摄"
        gridMenu.accessibilityLabel = "选择构图"
        gridMenu.accessibilityValue = mode.title
        gridMenu.accessibilityHint = mode == .off ? "选择辅助线后，将用于下次拍摄" : mode.advice
        let variants = SCCompositionType.families.map { family -> UIMenuElement in
            func action(_ type: SCCompositionType) -> UIAction {
                UIAction(title: type.title, image: type.icon, state: mode == type ? .on : .off) { [weak self] _ in
                    self?.applyGuide(type)
                }
            }
            if family.orientations.count == 1 { return action(family) }
            return UIMenu(title: family.familyTitle, image: family.icon, children: family.orientations.map(action))
        }
        gridMenu.menu = UIMenu(title: "选中的辅助线将用于拍摄", children: variants)
    }

    private func toggleGuide() {
        let remembered = SCCompositionType(rawValue: SCCameraSettingsManager.shared.compositionGuideMode) ?? .off
        applyGuide(lines.mode == .off ? (remembered == .off ? .thirds : remembered) : .off)
    }

    private func applyGuide(_ mode: SCCompositionType) {
        let prefs = SCCameraSettingsManager.shared
        if mode != .off { prefs.compositionGuideMode = mode.rawValue }
        prefs.isCompositionGuideVisible = mode != .off
        if UIAccessibility.isReduceMotionEnabled {
            refreshGuide()
        } else {
            UIView.transition(with: lines, duration: 0.18, options: [.transitionCrossDissolve, .beginFromCurrentState, .allowUserInteraction]) {
                self.refreshGuide()
            }
        }
        UISelectionFeedbackGenerator().selectionChanged()
    }

    func resumePending() {
        guard viewIfLoaded?.window != nil, presentedViewController == nil,
              UIApplication.shared.applicationState == .active else { return }
        if let block = waiting { waiting = nil; block(); return }
        if let action = shortcut { shortcut = nil; _ = perform(action) }
    }

    private func deliver(_ block: @escaping () -> Void) {
        waiting = block
        resumePending()
    }

    @discardableResult
    func perform(_ action: SCShortcut) -> Bool {
        guard !loading else { return false }
        if let camera = presentedViewController as? SCCameraVC, camera.presentedViewController == nil,
           !camera.busy, camera.visible {
            if action == .edit { camera.importPhoto() }
            return true
        }
        guard presentedViewController == nil, viewIfLoaded?.window != nil else { return false }
        switch action {
        case .shoot:
            let camera = SCCameraVC()
            camera.modalPresentationStyle = .fullScreen
            camera.modalTransitionStyle = .crossDissolve
            present(camera, animated: !UIAccessibility.isReduceMotionEnabled)
        case .edit: importer.present(from: self)
        }
        return true
    }

    private func setLoading(_ state: Bool) {
        loading = state
        for button in [shutter, drafts, recent, settings, gridMenu, grid] { button.isEnabled = !state }
        library.isEnabled = !state || importer.loading
        library.configuration?.title = importer.loading ? "取消载入" : "导入照片"
        library.configuration?.showsActivityIndicator = state
        if state { UIAccessibility.post(notification: .announcement, argument: "正在载入照片") }
    }

    private func edit(_ source: SCPhotoSource, draft: (UUID, SCEditHistory.Edit)? = nil) {
        let vc = SCPhotoPreviewVC(source: source, capture: false, autoSave: false, fromHome: true, draft: draft)
        present(vc, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func showSettings() {
        let screen = SCPreferencesVC { [weak self] in self?.refreshGuide() }
        present(UINavigationController(rootViewController: screen), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func refreshDrafts() {
        listRevision += 1
        let revision = listRevision
        SCDraftStore.shared.loadList { [weak self] result in
            guard let self, revision == self.listRevision else { return }
            switch result {
            case .success(let list): self.renderDrafts(list)
            case .failure:
                self.drafts.accessibilityValue = "暂时无法读取"
                self.drafts.configuration?.subtitle = "暂时无法读取，轻点重试"
            }
        }
    }

    private func renderDrafts(_ items: [SCDraftStore.Item]) {
        latest = items.first
        func row(_ button: UIButton, title: String, subtitle: String, icon: String) {
            var config = UIButton.Configuration.plain()
            config.image = UIImage(systemName: icon)
            config.contentInsets = .init(top: 0, leading: 5, bottom: 0, trailing: 4)
            config.imagePadding = 14
            config.preferredSymbolConfigurationForImage = .init(pointSize: 18, weight: .medium)
            config.title = title
            config.subtitle = subtitle
            config.titleAlignment = .leading
            config.titleTextAttributesTransformer = .init { input in
                var output = input
                output.font = .systemFont(ofSize: 16, weight: .medium)
                return output
            }
            config.subtitleTextAttributesTransformer = .init { [ink] input in
                var output = input
                output.font = .systemFont(ofSize: 13)
                output.foregroundColor = ink.withAlphaComponent(0.73)
                return output
            }
            config.baseForegroundColor = ink
            config.titlePadding = 3
            config.subtitleLineBreakMode = .byTruncatingTail
            button.configuration = config
            button.contentHorizontalAlignment = .leading
            button.accessibilityIdentifier = title
            button.accessibilityLabel = title
            button.accessibilityValue = subtitle
            if button.viewWithTag(71) == nil {
                let arrow = UIImageView(image: UIImage(systemName: "chevron.right", withConfiguration:
                    UIImage.SymbolConfiguration(pointSize: 13, weight: .semibold)))
                arrow.tintColor = .tertiaryLabel
                arrow.tag = 71
                arrow.autoresizingMask = [.flexibleLeftMargin, .flexibleTopMargin, .flexibleBottomMargin]
                button.addSubview(arrow)
            }
            button.configuration?.contentInsets.trailing = 18
        }
        row(drafts, title: "本机草稿", subtitle: items.isEmpty ? "保存原片和调整，随时回来继续" : "\(items.count) 份 · 仅保存在此设备", icon: "square.stack")
        drafts.accessibilityValue = "\(items.count) 份"
        latestCover.isHidden = latest == nil
        if let item = latest {
            row(recent, title: "继续编辑", subtitle: "\(item.title) · \(item.date.formatted(date: .abbreviated, time: .shortened))", icon: "slider.horizontal.3")
            recent.configuration?.image = nil
            recent.configuration?.contentInsets.leading = 45
            SCDraftCover.load(item.thumbnail, into: latestCover)
        } else {
            SCDraftCover.clear(latestCover)
            row(recent, title: "操作指南", subtitle: "了解构图、曝光与导出", icon: "book")
            recent.accessibilityIdentifier = "首页操作指南"
            recent.accessibilityLabel = "查看操作指南"
        }
        stage.setNeedsLayout()
    }

    private func openDrafts() {
        let list = SCDraftsVC(onSelect: { [weak self] in self?.openDraft($0) },
                              onChange: { [weak self] in self?.refreshDrafts() })
        present(UINavigationController(rootViewController: list), animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func openDraft(_ item: SCDraftStore.Item) {
        guard !loading else { return }
        setLoading(true)
        SCDraftStore.shared.read(id: item.id) { [weak self] result in
            self?.setLoading(false)
            self?.deliver { [weak self] in
                switch result {
                case .success(let pair): self?.edit(pair.0, draft: (item.id, pair.1))
                case .failure(let error):
                    self?.refreshDrafts()
                    self?.showProblem(error, title: "未能打开草稿")
                }
            }
        }
    }
}
