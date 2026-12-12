import UIKit

/// Settings affect this edit only. Dismissing the sheet discards the draft.
final class SCExportOptionsVC: UIViewController {
    private let session: SCExportSession
    private let edit: SCEditHistory.Edit
    private let onApply: (SCExportOptions) -> Void
    private var draft: SCExportOptions
    private let format = UISegmentedControl(items: ["JPEG", "HEIF"])
    private let dimension = UISegmentedControl(items: ["全尺寸", "长边 2048"])
    private let quality = UISegmentedControl(items: ["高画质", "均衡"])
    private let details = UILabel()
    private let resolution = UILabel()
    private let measure = UIButton(type: .system)
    private var calculating = false

    init(session: SCExportSession, edit: SCEditHistory.Edit, options: SCExportOptions,
         onApply: @escaping (SCExportOptions) -> Void) {
        self.session = session
        self.edit = edit
        draft = options
        self.onApply = onApply
        super.init(nibName: nil, bundle: nil)
        preferredContentSize = CGSize(width: 430, height: 544)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "导出设置"
        view.backgroundColor = SCConstants.background
        navigationItem.leftBarButtonItem = UIBarButtonItem(title: "取消", style: .plain, target: self, action: #selector(cancel))
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "完成", style: .done, target: self, action: #selector(apply))
        let scroll = UIScrollView()
        let stack = UIStackView()
        stack.axis = .vertical
        stack.spacing = 8
        view.addSubview(scroll)
        scroll.addSubview(stack)
        scroll.translatesAutoresizingMaskIntoConstraints = false
        stack.translatesAutoresizingMaskIntoConstraints = false
        let safe = view.safeAreaLayoutGuide
        let content = scroll.contentLayoutGuide
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: safe.topAnchor),
            scroll.bottomAnchor.constraint(equalTo: safe.bottomAnchor),
            stack.leadingAnchor.constraint(equalTo: content.leadingAnchor, constant: 20),
            stack.trailingAnchor.constraint(equalTo: content.trailingAnchor, constant: -20),
            stack.topAnchor.constraint(equalTo: content.topAnchor, constant: 12),
            stack.bottomAnchor.constraint(equalTo: content.bottomAnchor, constant: -18),
            stack.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor, constant: -40)
        ])
        format.selectedSegmentIndex = draft.format.rawValue
        dimension.selectedSegmentIndex = draft.dimension.rawValue
        quality.selectedSegmentIndex = draft.quality.rawValue
        format.setEnabled(SCExportOptions.Format.supportsHEIF, forSegmentAt: SCExportOptions.Format.heif.rawValue)
        for (label, control) in [("文件格式", format), ("输出尺寸", dimension), ("导出画质", quality)] {
            let heading = UILabel()
            heading.text = label
            heading.font = .preferredFont(forTextStyle: .subheadline)
            heading.adjustsFontForContentSizeCategory = true
            heading.textColor = SCConstants.secondary
            control.accessibilityIdentifier = label
            control.accessibilityLabel = label
            control.selectedSegmentTintColor = SCConstants.themeColor
            control.setTitleTextAttributes([.foregroundColor: UIColor.black], for: .selected)
            control.addTarget(self, action: #selector(changed), for: .valueChanged)
            control.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
            stack.addArrangedSubview(heading)
            stack.addArrangedSubview(control)
            stack.setCustomSpacing(18, after: control)
        }
        let summary = UIStackView(arrangedSubviews: [resolution, measure])
        summary.axis = .vertical
        summary.isLayoutMarginsRelativeArrangement = true
        summary.directionalLayoutMargins = .init(top: 14, leading: 16, bottom: 4, trailing: 16)
        summary.backgroundColor = SCConstants.panel
        summary.layer.cornerCurve = .continuous
        summary.layer.cornerRadius = 14
        resolution.font = .preferredFont(forTextStyle: .headline)
        resolution.accessibilityTraits = .header
        details.font = .preferredFont(forTextStyle: .footnote)
        details.textColor = SCConstants.secondary
        measure.tintColor = SCConstants.themeColor
        measure.titleLabel?.numberOfLines = 0
        measure.titleLabel?.font = .preferredFont(forTextStyle: .subheadline)
        measure.titleLabel?.adjustsFontForContentSizeCategory = true
        measure.setTitleColor(SCConstants.secondary, for: .disabled)
        measure.contentHorizontalAlignment = .leading
        measure.heightAnchor.constraint(greaterThanOrEqualToConstant: 44).isActive = true
        measure.onPress { [weak self] in self?.calculateSize() }
        measure.accessibilityIdentifier = "导出文件大小"
        for label in [resolution, details] {
            label.numberOfLines = 0
            label.adjustsFontForContentSizeCategory = true
        }
        stack.addArrangedSubview(summary)
        stack.setCustomSpacing(14, after: summary)
        stack.addArrangedSubview(details)
        refresh()
    }

    @objc private func changed() {
        draft.format = SCExportOptions.Format(rawValue: format.selectedSegmentIndex) ?? .jpeg
        draft.dimension = SCExportOptions.Dimension(rawValue: dimension.selectedSegmentIndex) ?? .full
        draft.quality = SCExportOptions.Quality(rawValue: quality.selectedSegmentIndex) ?? .high
        UISelectionFeedbackGenerator().selectionChanged()
        refresh()
    }

    private func refresh(measuredBytes: Int? = nil) {
        let source = session.source
        let key = draft.key(source, edit)
        resolution.text = "\(key.resolution) 像素 · \(draft.format.title)"
        let reusesSource = draft.canReuseOriginal(source, parameters: edit.parameters, framing: edit.framing)
        let includesRAW = draft.preservesCapture(source, edit) && source.raw != nil
        var notes = [draft.format == .heif ? "HEIF 更节省空间，部分应用可能不兼容。" : "JPEG 适合在不同设备和应用间分享。"]
        if !SCExportOptions.Format.supportsHEIF { notes.append("当前设备不支持 HEIF 编码。") }
        if draft.dimension == .compact {
            notes.append("长边最多 2048 像素，较小的照片保持原尺寸。")
        }
        if reusesSource {
            notes.append("保留原始画质，无需重新压缩。")
        } else {
            notes.append(draft.quality == .high ? "优先保留细节，适合大屏查看和打印。" : "适度压缩，适合日常发送。")
        }
        if includesRAW, let raw = source.raw {
            let size = ByteCountFormatter.string(fromByteCount: Int64(raw.count), countStyle: .file)
            notes.append(source.isRawOnly ? "保存时保留完整 DNG（\(size)），分享时生成 JPEG 副本。" :
                            "保存时附带原始 DNG（\(size)），分享时仅发送 JPEG。")
        } else if source.raw != nil {
            notes.append("此设置仅输出成片。原始 DNG 可从更多操作中单独导出。")
        }
        notes.append("仅适用于这张照片，不改变自动保存设置。")
        details.text = notes.joined(separator: "\n")
        if let bytes = measuredBytes ?? session.cached(edit, draft)?.count {
            let size = ByteCountFormatter.string(fromByteCount: Int64(bytes), countStyle: .file)
            let message = "\(draft.format.title) 文件约 \(size)"
            measure.setTitle(message, for: .normal)
            measure.isEnabled = false
            if measuredBytes != nil && viewIfLoaded?.window != nil {
                UIAccessibility.post(notification: .announcement, argument: message)
            }
        } else {
            measure.setTitle(calculating ? "正在计算…" : "计算文件大小", for: .normal)
            measure.isEnabled = !calculating
        }
    }

    /// Large exports are opt-in. The next save/share can reuse this exact encoded data.
    private func calculateSize() {
        guard !calculating else { return }
        calculating = true
        refresh()
        SCImageRenderer.exportQueue.async { [weak self, session, edit, draft] in
            let result = Result { try autoreleasepool { try session.encode(edit, draft).count } }
            DispatchQueue.main.async {
                guard let self else { return }
                self.calculating = false
                guard draft == self.draft else { self.refresh(); return }
                self.refresh(measuredBytes: try? result.get())
                if case .failure(let error) = result, self.viewIfLoaded?.window != nil {
                    self.showProblem(error, title: "无法计算文件大小")
                }
            }
        }
    }

    @objc private func cancel() { dismiss(animated: true) }

    @objc private func apply() {
        onApply(draft)
        dismiss(animated: true)
    }
}
