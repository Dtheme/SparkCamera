import UIKit

/// A revision has a unique URL. Never let a slow read overwrite a reused cell or a newer cover.
@MainActor
enum SCDraftCover {
    private static let queue: OperationQueue = {
        let queue = OperationQueue()
        queue.name = "camera.draft.covers"
        queue.maxConcurrentOperationCount = 2
        queue.qualityOfService = .userInitiated
        return queue
    }()
    private static let jobs = NSMapTable<UIImageView, BlockOperation>.weakToStrongObjects()
    private static let images: NSCache<NSURL, UIImage> = {
        let cache = NSCache<NSURL, UIImage>()
        cache.totalCostLimit = 12 * 1024 * 1024
        return cache
    }()

    static func clear(_ view: UIImageView) {
        jobs.object(forKey: view)?.cancel()
        jobs.removeObject(forKey: view)
        view.image = nil
    }

    static func load(_ url: URL, into view: UIImageView) {
        clear(view)
        if let cached = images.object(forKey: url as NSURL) {
            view.image = cached
            return
        }
        let job = BlockOperation()
        jobs.setObject(job, forKey: view)
        job.addExecutionBlock { [weak job, weak view] in
            guard let job, !job.isCancelled else { return }
            let image: UIImage? = autoreleasepool {
                guard let source = UIImage(contentsOfFile: url.path) else { return nil }
                return source.preparingForDisplay() ?? source
            }
            DispatchQueue.main.async { [weak view] in
                guard let view, jobs.object(forKey: view) === job else { return }
                jobs.removeObject(forKey: view)
                guard let image, let pixels = image.cgImage else { return }
                images.setObject(image, forKey: url as NSURL, cost: pixels.bytesPerRow * pixels.height)
                view.image = image
            }
        }
        queue.addOperation(job)
    }

    fileprivate static func evict(_ url: URL) {
        images.removeObject(forKey: url as NSURL)
    }
}

final class SCDraftsVC: UITableViewController {
    private typealias Item = SCDraftStore.Item
    private let onSelect: (Item) -> Void
    private let onChange: () -> Void
    private var items = [Item]()
    private var loading = false
    private var errorMessage: String?
    private var deleting = false
    private let dateFormatter: DateFormatter = {
        let format = DateFormatter()
        format.dateStyle = .medium
        format.timeStyle = .short
        format.doesRelativeDateFormatting = true
        return format
    }()

    init(onSelect: @escaping (SCDraftStore.Item) -> Void, onChange: @escaping () -> Void) {
        self.onSelect = onSelect
        self.onChange = onChange
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "本机草稿"
        let button = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(close))
        button.accessibilityIdentifier = "关闭本机草稿"
        button.accessibilityLabel = "关闭本机草稿"
        navigationItem.rightBarButtonItem = button
        tableView.register(DraftCell.self, forCellReuseIdentifier: "draft")
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 100
        load()
    }

    @objc private func close() {
        dismiss(animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func load() {
        guard !loading else { return }
        loading = true
        let activity = UIActivityIndicatorView(style: .medium)
        activity.startAnimating()
        tableView.backgroundView = activity
        tableView.reloadData()
        SCDraftStore.shared.loadList { [weak self] result in
            guard let self else { return }
            self.loading = false
            self.tableView.backgroundView = nil
            switch result {
            case .success(let items):
                self.items = items
                self.errorMessage = nil
            case .failure(let error):
                self.errorMessage = error.localizedDescription
            }
            self.tableView.reloadData()
        }
    }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        loading ? 0 : max(items.count, 1)
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        items.isEmpty ? nil : "最近更新"
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        items.isEmpty ? nil : "点按草稿继续编辑，向左轻扫可删除。草稿仅保存在这台设备上，删除 App 后无法恢复。"
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        guard !items.isEmpty else { return messageCell() }
        let item = items[indexPath.row]
        let cell = tableView.dequeueReusableCell(withIdentifier: "draft", for: indexPath) as! DraftCell
        cell.configure(item, date: dateFormatter.string(from: item.date))
        return cell
    }

    /// Use a self-sizing row so the complete instructions remain scrollable at large text sizes.
    private func messageCell() -> UITableViewCell {
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = UIListContentConfiguration.cell()
        content.text = errorMessage == nil ? "还没有草稿" : "点按重新加载"
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.textProperties.numberOfLines = 0
        content.secondaryText = errorMessage ?? "拍摄或导入照片后，在编辑页右上角点按「更多操作」，选择「存为草稿」。下次可在这里接着编辑。"
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        content.textToSecondaryTextVerticalPadding = 7
        content.image = UIImage(systemName: errorMessage == nil ? "photo.on.rectangle.angled" : "arrow.clockwise")
        content.imageProperties.tintColor = UIColor { traits in
            traits.userInterfaceStyle == .dark
                ? UIColor(red: 0.49, green: 0.81, blue: 0.76, alpha: 1)
                : UIColor(red: 0.13, green: 0.41, blue: 0.42, alpha: 1)
        }
        content.directionalLayoutMargins.top = 24
        content.directionalLayoutMargins.bottom = 24
        cell.contentConfiguration = content
        if errorMessage == nil {
            cell.selectionStyle = .none
            cell.isUserInteractionEnabled = false
        } else {
            cell.accessibilityTraits.insert(.button)
        }
        return cell
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt path: IndexPath) {
        tableView.deselectRow(at: path, animated: false)
        guard !deleting, !loading else { return }
        if errorMessage != nil { load(); return }
        guard items.indices.contains(path.row) else { return }
        let item = items[path.row]
        tableView.allowsSelection = false
        dismiss(animated: !UIAccessibility.isReduceMotionEnabled) { [onSelect] in onSelect(item) }
    }

    override func tableView(_ tableView: UITableView, canEditRowAt path: IndexPath) -> Bool {
        !deleting && items.indices.contains(path.row)
    }

    override func tableView(_ tableView: UITableView,
                            trailingSwipeActionsConfigurationForRowAt path: IndexPath) -> UISwipeActionsConfiguration? {
        guard !deleting, items.indices.contains(path.row) else { return nil }
        let item = items[path.row]
        let action = UIContextualAction(style: .destructive, title: "删除") { [weak self] _, _, finish in
            finish(false)
            self?.confirmDeletion(item)
        }
        let actions = UISwipeActionsConfiguration(actions: [action])
        actions.performsFirstActionWithFullSwipe = false
        return actions
    }

    private func confirmDeletion(_ item: Item) {
        let alert = UIAlertController(title: "删除「\(item.title)」草稿？",
                                      message: "这份草稿和随附的原片将从本机移除，无法恢复。相册中的照片会保留。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "删除", style: .destructive) { [weak self] _ in
            self?.delete(item)
        })
        present(alert, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    private func delete(_ item: Item) {
        guard !deleting else { return }
        deleting = true
        SCDraftStore.shared.delete(id: item.id) { [weak self, onChange] result in
            self?.deleting = false
            switch result {
            case .success:
                SCDraftCover.evict(item.thumbnail)
                onChange()
                guard let self, let index = self.items.firstIndex(where: { $0.id == item.id }) else { return }
                self.items.remove(at: index)
                if self.items.isEmpty {
                    self.tableView.reloadData()
                } else {
                    self.tableView.deleteRows(at: [IndexPath(row: index, section: 0)],
                                              with: UIAccessibility.isReduceMotionEnabled ? .none : .fade)
                }
                UIAccessibility.post(notification: .announcement, argument: "草稿已删除")
            case .failure(let error):
                let alert = UIAlertController(title: "未能删除草稿", message: error.localizedDescription,
                                              preferredStyle: .alert)
                alert.addAction(UIAlertAction(title: "好", style: .default))
                self?.present(alert, animated: !UIAccessibility.isReduceMotionEnabled)
            }
        }
    }

    private final class DraftCell: UITableViewCell {
        private let cover = UIImageView()
        private let name = UILabel()
        private let date = UILabel()
        private let resolution = UILabel()
        private let row = UIStackView()

        override init(style: UITableViewCell.CellStyle, reuseIdentifier: String?) {
            super.init(style: style, reuseIdentifier: reuseIdentifier)
            accessoryType = .disclosureIndicator
            isAccessibilityElement = true
            accessibilityIdentifier = "草稿作品"
            accessibilityHint = "继续编辑这份草稿"
            cover.contentMode = .scaleAspectFill
            cover.backgroundColor = .tertiarySystemFill
            cover.clipsToBounds = true
            cover.layer.cornerRadius = 11
            cover.layer.cornerCurve = .continuous
            name.font = .preferredFont(forTextStyle: .headline)
            date.font = .preferredFont(forTextStyle: .subheadline)
            date.textColor = .secondaryLabel
            resolution.font = UIFontMetrics(forTextStyle: .footnote)
                .scaledFont(for: .monospacedDigitSystemFont(ofSize: 13, weight: .regular))
            resolution.textColor = .secondaryLabel
            let labels = UIStackView(arrangedSubviews: [name, date, resolution])
            labels.axis = .vertical
            labels.spacing = 3
            for label in [name, date, resolution] {
                label.adjustsFontForContentSizeCategory = true
                label.numberOfLines = 0
            }
            row.addArrangedSubview(cover)
            row.addArrangedSubview(labels)
            updateArrangement()
            row.translatesAutoresizingMaskIntoConstraints = false
            contentView.addSubview(row)
            let margins = contentView.layoutMarginsGuide
            NSLayoutConstraint.activate([
                cover.widthAnchor.constraint(equalToConstant: 72),
                cover.heightAnchor.constraint(equalTo: cover.widthAnchor),
                row.leadingAnchor.constraint(equalTo: margins.leadingAnchor),
                row.trailingAnchor.constraint(equalTo: margins.trailingAnchor),
                row.topAnchor.constraint(equalTo: contentView.topAnchor, constant: 13),
                row.bottomAnchor.constraint(equalTo: contentView.bottomAnchor, constant: -13)
            ])
        }

        required init?(coder: NSCoder) { fatalError() }

        override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
            super.traitCollectionDidChange(previousTraitCollection)
            updateArrangement()
        }

        private func updateArrangement() {
            let largeType = traitCollection.preferredContentSizeCategory.isAccessibilityCategory
            row.axis = largeType ? .vertical : .horizontal
            row.alignment = largeType ? .leading : .center
            row.spacing = largeType ? 8 : 14
        }

        override func prepareForReuse() {
            super.prepareForReuse()
            SCDraftCover.clear(cover)
        }

        func configure(_ item: Item, date: String) {
            let pixels = item.size == .zero ? "尺寸未知" : "\(Int(item.size.width)) × \(Int(item.size.height))"
            name.text = item.title
            self.date.text = date
            resolution.text = pixels
            accessibilityLabel = item.title
            accessibilityValue = "\(date)，\(pixels)" + (item.size == .zero ? "" : " 像素")
            SCDraftCover.load(item.thumbnail, into: cover)
        }
    }
}
