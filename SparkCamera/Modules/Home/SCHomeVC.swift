import UIKit

/// Camera hardware is created only on a capture intent. Photo imports and drafts
/// remain available even with camera access disabled or restricted.
final class SCHomeVC: UIViewController {
    static let paper = UIColor(named: "StudioPaper") ?? .systemBackground
    private static let ink = UIColor { traits in
        traits.userInterfaceStyle == .dark ? UIColor(red: 0.84, green: 0.91, blue: 0.89, alpha: 1) :
            UIColor(red: 0.10, green: 0.20, blue: 0.23, alpha: 1)
    }
    private let stage = SCStageView()
    private let brand = UIImageView(image: UIImage(named: "Brand"))
    private let titleLabel = UILabel()
    private let settings = UIButton(type: .custom)
    private let album = SCStudioAlbum()
    private let grid = UIButton(type: .custom)
    private let gridMenu = UIButton(type: .custom)
    private let guideMark = UIImageView(image: UIImage(named: "StudioGrid"))
    private let guideTitle = UILabel()
    private let guideCaption = UILabel()
    private let shutter = SCStudioAction("拍摄", artwork: "StudioCamera", ink: SCHomeVC.ink)
    private let library = SCStudioAction("导入照片", artwork: "StudioPrints", ink: SCHomeVC.ink)
    private let drafts = SCStudioAction("本机草稿", artwork: "StudioAlbum", ink: SCHomeVC.ink)
    private let recent = UIButton(type: .custom)
    private let divider = UIView()
    private let baseline = UIView()
    private let latestCover = UIImageView()
    private let recentTitle = UILabel()
    private let recentCaption = UILabel()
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
        stage.controlsHeight = 202
        stage.layoutContent = { [weak self] in self?.layout() }
        [brand, titleLabel, settings, album, gridMenu, grid, baseline].forEach(stage.canvas.addSubview)
        [shutter, library, drafts, recent, divider].forEach(stage.controls.addSubview)
        [guideMark, guideTitle, guideCaption].forEach(gridMenu.addSubview)
        [latestCover, recentTitle, recentCaption].forEach(recent.addSubview)
        for label in [guideTitle, guideCaption, recentTitle, recentCaption] {
            let primary = label === guideTitle || label === recentTitle
            let font = UIFont.systemFont(ofSize: primary ? 16 : 13, weight: primary ? .semibold : .regular)
            label.font = UIFontMetrics(forTextStyle: primary ? .headline : .footnote)
                .scaledFont(for: font, maximumPointSize: primary ? 20 : 16)
            label.adjustsFontForContentSizeCategory = true
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.84
            label.textColor = primary ? Self.ink : Self.ink.withAlphaComponent(0.71)
            label.isAccessibilityElement = false
        }
        for rule in [divider, baseline] {
            rule.backgroundColor = Self.ink.withAlphaComponent(0.16)
            rule.isUserInteractionEnabled = false
        }
        brand.layer.cornerCurve = .continuous
        brand.layer.cornerRadius = 10
        brand.clipsToBounds = true
        brand.isAccessibilityElement = false
        titleLabel.text = "Spark Camera"
        titleLabel.accessibilityTraits = .header
        titleLabel.font = UIFont(descriptor: UIFont.systemFont(ofSize: 28, weight: .semibold)
            .fontDescriptor.withDesign(.serif) ?? UIFont.systemFont(ofSize: 28).fontDescriptor, size: 28)
        titleLabel.textColor = Self.ink
        titleLabel.adjustsFontSizeToFitWidth = true
        titleLabel.minimumScaleFactor = 0.54
        settings.accessibilityIdentifier = "拍摄选项"
        settings.accessibilityLabel = "拍摄选项"
        let dial = UIImageView(image: UIImage(named: "StudioDial"))
        dial.frame = CGRect(x: 4, y: 4, width: 36, height: 36)
        dial.contentMode = .scaleAspectFit
        dial.isAccessibilityElement = false
        settings.addSubview(dial)
        settings.showsMenuAsPrimaryAction = true
        settings.menu = UIMenu(children: [
            UIAction(title: "相机设置") { [weak self] _ in self?.showSettings() },
            UIAction(title: "操作指南") { [weak self] _ in self?.presentShootingGuide() }
        ])
        album.onTurn = { [weak self] in self?.updateGuideCaption() }
        guideMark.contentMode = .scaleAspectFit
        gridMenu.accessibilityIdentifier = "取景构图"
        gridMenu.accessibilityLabel = "选择构图"
        gridMenu.showsMenuAsPrimaryAction = true
        grid.titleLabel?.font = .systemFont(ofSize: 14, weight: .medium)
        grid.titleLabel?.adjustsFontSizeToFitWidth = true
        grid.titleLabel?.minimumScaleFactor = 0.78
        grid.onPress { [weak self] in self?.toggleGuide() }
        shutter.onPress { [weak self] in _ = self?.perform(.shoot) }
        library.onPress { [weak self] in
            guard let self else { return }
            if self.importer.loading { self.importer.cancel() }
            else { _ = self.perform(.edit) }
        }
        drafts.onPress { [weak self] in self?.openDrafts() }
        recent.onPress { [weak self] in
            guard let self else { return }
            if let item = self.latest { self.openDraft(item) }
            else { self.presentShootingGuide() }
        }
        for button in [grid, recent] {
            button.addAction(UIAction { [weak button] _ in button?.alpha = 0.55 }, for: .touchDown)
            button.addAction(UIAction { [weak button] _ in button?.alpha = 1 }, for: [.touchUpInside, .touchUpOutside, .touchCancel, .touchDragExit])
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

    private func layout() {
        let canvas = stage.canvas.bounds, controls = stage.controls.bounds
        let side = stage.isWide
        guard canvas.width > 0, controls.width > 0 else { return }
        let margin = min(24, max(12, canvas.width * 0.05))
        let width = max(0, min(760, canvas.width - 2 * margin))
        let x = (canvas.width - width) / 2
        let header: CGFloat = canvas.height < 340 ? 52 : 70
        brand.isHidden = width < 212
        let indent: CGFloat = brand.isHidden ? 0 : 51
        brand.frame = CGRect(x: x, y: header / 2 - 20, width: 40, height: 40)
        titleLabel.frame = CGRect(x: x + indent, y: header / 2 - 20, width: max(0, width - indent - 44), height: 40)
        settings.frame = CGRect(x: x + width - 41, y: header / 2 - 22, width: 44, height: 44)
        let short = canvas.height < 245
        let note: CGFloat = short ? 48 : (side ? 65 : 74)
        let picture = max(0, canvas.height - header - note)
        album.frame = CGRect(x: x, y: header, width: width, height: picture)
        let toggleWidth: CGFloat = width < 275 ? 58 : 78
        let rowTop = header + picture
        let mark: CGFloat = width < 280 ? 0 : 42
        grid.frame = CGRect(x: x + width - toggleWidth, y: rowTop + note / 2 - 22, width: toggleWidth, height: 44)
        gridMenu.frame = CGRect(x: x, y: rowTop, width: max(0, width - toggleWidth - 5), height: note)
        guideMark.isHidden = mark == 0
        guideMark.frame = CGRect(x: 0, y: note / 2 - 16, width: 32, height: 32)
        let captionWidth = max(0, gridMenu.bounds.width - mark)
        guideTitle.frame = CGRect(x: mark, y: note / 2 - (short ? 12 : 22), width: captionWidth, height: 24)
        guideCaption.isHidden = short
        guideCaption.frame = CGRect(x: mark, y: note / 2 + 3, width: captionWidth, height: 19)
        baseline.isHidden = side
        baseline.frame = CGRect(x: x, y: canvas.height - 0.5, width: width, height: 0.5)
        let pad = side ? min(16, controls.width * 0.05) : margin
        let span = max(0, min(760, controls.width - 2 * pad))
        let left = (controls.width - span) / 2
        let stack = side && controls.height >= 206
        let height = min(controls.height, stack ? 420 : 202)
        let top = (controls.height - height) / 2
        let footer: CGFloat = min(height, height < 230 && stack ? 48 : 62)
        let space = max(0, height - footer)
        let step = floor((stack ? space : span) / 3)
        for (i, button) in [shutter, library, drafts].enumerated() {
            button.horizontal = stack
            button.frame = stack
                ? CGRect(x: left, y: top + CGFloat(i) * step, width: span, height: step)
                : CGRect(x: left + CGFloat(i) * step, y: top + 5, width: step, height: max(0, space - 10))
        }
        divider.frame = CGRect(x: left, y: top + space, width: span, height: 0.5)
        recent.frame = CGRect(x: left, y: top + space, width: span, height: footer)
        let coverWidth: CGFloat = latest == nil ? 45 : 38
        latestCover.frame = CGRect(x: 0, y: footer / 2 - 18, width: coverWidth, height: 36)
        let textX = coverWidth + 10
        let narrow = span < 320 || latest != nil
        recentTitle.frame = CGRect(x: textX, y: footer / 2 - (narrow ? 21 : 13), width: max(0, span - textX - 16), height: 26)
        recentCaption.textAlignment = narrow ? .left : .right
        let noteX = narrow ? textX : textX + 95
        recentCaption.frame = CGRect(x: noteX, y: footer / 2 + (narrow ? 2 : -11), width: max(0, span - noteX - 4), height: 22)
    }

    private func updateGuideCaption() {
        let active = album.mode != .off
        let plate = album.plate
        let selection = active ? album.mode : plate.guide
        let titleLine = NSMutableAttributedString(string: selection.title)
        titleLine.append(NSAttributedString(string: "  ▾", attributes: [
            .font: UIFont.systemFont(ofSize: 13, weight: .medium),
            .foregroundColor: Self.ink.withAlphaComponent(0.65)
        ]))
        guideTitle.attributedText = titleLine
        guideCaption.text = selection == plate.guide ? plate.caption : selection.advice
        gridMenu.accessibilityValue = selection.title
        gridMenu.accessibilityHint = guideCaption.text
        let title = active ? "隐藏构图线" : "显示构图线"
        grid.accessibilityLabel = title
        grid.accessibilityHint = active ? "下次拍摄时也会隐藏" : "将\(selection.title)用于下次拍摄"
        grid.setTitle(active ? "隐藏辅助线" : "显示辅助线", for: .normal)
        let activeInk = UIColor { traits in
            traits.userInterfaceStyle == .dark ? UIColor(red: 1, green: 0.70, blue: 0.48, alpha: 1) :
                UIColor(red: 0.63, green: 0.25, blue: 0.11, alpha: 1)
        }
        grid.setTitleColor(active ? activeInk : SCConstants.guideColor, for: .normal)
    }

    private func refreshGuide() {
        let prefs = SCCameraSettingsManager.shared
        let chosen = SCCompositionType(rawValue: prefs.compositionGuideMode) ?? .off
        let mode = prefs.isCompositionGuideVisible ? chosen : .off
        album.mode = mode
        updateGuideCaption()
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
        applyGuide(album.mode == .off ? album.plate.guide : .off)
    }

    private func applyGuide(_ mode: SCCompositionType) {
        let prefs = SCCameraSettingsManager.shared
        if mode != .off { prefs.compositionGuideMode = mode.rawValue }
        prefs.isCompositionGuideVisible = mode != .off
        if !UIAccessibility.isReduceMotionEnabled {
            let fade = CATransition()
            fade.duration = 0.18
            fade.type = .fade
            album.layer.add(fade, forKey: "guide")
        }
        refreshGuide()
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
        library.setLoading(importer.loading, title: importer.loading ? "取消载入" : "导入照片")
        album.isUserInteractionEnabled = !state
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
                self.drafts.accessibilityHint = "轻点重试"
            }
        }
    }

    private func renderDrafts(_ items: [SCDraftStore.Item]) {
        latest = items.first
        drafts.displayCount(items.count)
        drafts.accessibilityHint = "查看保存在这台设备上的照片与调整"
        recent.isAccessibilityElement = true
        latestCover.clipsToBounds = true
        latestCover.layer.cornerCurve = .continuous
        latestCover.isAccessibilityElement = false
        if let item = latest {
            latestCover.contentMode = .scaleAspectFill
            latestCover.layer.cornerRadius = 5
            SCDraftCover.load(item.thumbnail, into: latestCover)
            recentTitle.text = "继续编辑"
            recentCaption.text = "\(item.title) · \(item.date.formatted(date: .abbreviated, time: .shortened))"
            recent.accessibilityIdentifier = "继续编辑"
            recent.accessibilityLabel = "继续编辑"
        } else {
            SCDraftCover.clear(latestCover)
            latestCover.layer.cornerRadius = 0
            latestCover.contentMode = .scaleAspectFit
            latestCover.image = UIImage(named: "StudioBook")
            recentTitle.text = "拍摄手册"
            recentCaption.text = "取景、调色与导出"
            recent.accessibilityIdentifier = "首页操作指南"
            recent.accessibilityLabel = "查看拍摄手册"
        }
        recent.accessibilityValue = recentCaption.text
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
