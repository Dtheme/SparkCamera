import UIKit

final class SCPreferencesVC: UITableViewController {
    private typealias Settings = SCCameraSettingsManager
    private typealias Option = (value: Int, title: String)
    private enum Control {
        case choice(ReferenceWritableKeyPath<Settings, Int>, [Option])
        case toggle(ReferenceWritableKeyPath<Settings, Bool>)
        case reset
    }
    private typealias Row = (title: String, symbol: String, control: Control)
    private let groups: [[Row]] = [
        [
            ("自动保存", "square.and.arrow.down", .choice(\.autoSaveMode, [(0, "关闭"), (1, "JPEG"), (2, "DNG + JPEG")])),
            ("拍摄比例", "aspectratio", .choice(\.ratioMode, [SCRatioState.ratio4_3, .ratio1_1, .ratio16_9].map { ($0.rawValue, $0.title) })),
            ("延时拍摄", "timer", .choice(\.timerMode, [SCTimerState.off, .seconds3, .seconds5, .seconds10].map { ($0.rawValue, $0.title) }))
        ],
        [
            ("前置镜像", "arrow.left.and.right.righttriangle.left.righttriangle.right", .toggle(\.mirrorFront)),
            ("记住水平仪状态", "level", .toggle(\.rememberLevel)),
            ("倒计时触感反馈", "waveform", .toggle(\.countdownFeedback))
        ],
        [
            ("在多任务界面隐藏画面", "eye.slash", .toggle(\.maskAppSwitcher))
        ],
        [
            ("重置拍摄设置", "arrow.counterclockwise", .reset)
        ]
    ]
    private let settings = Settings.shared
    private let onChange: () -> Void
    private let accent = UIColor { traits in
        traits.userInterfaceStyle == .dark
            ? UIColor(red: 0.49, green: 0.81, blue: 0.76, alpha: 1)
            : UIColor(red: 0.13, green: 0.41, blue: 0.42, alpha: 1)
    }

    init(onChange: @escaping () -> Void) {
        self.onChange = onChange
        super.init(style: .insetGrouped)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "相机设置"
        let close = UIBarButtonItem(barButtonSystemItem: .close, target: self, action: #selector(closeSettings))
        close.accessibilityIdentifier = "关闭相机设置"
        close.accessibilityLabel = "关闭相机设置"
        navigationItem.rightBarButtonItem = close
        tableView.tintColor = accent
        tableView.rowHeight = UITableView.automaticDimension
        tableView.estimatedRowHeight = 52

        let header = UIView(frame: CGRect(x: 0, y: 0, width: tableView.bounds.width, height: 84))
        let icon = UIImageView(image: UIImage(named: "Brand"))
        icon.contentMode = .scaleAspectFill
        icon.clipsToBounds = true
        icon.layer.cornerRadius = 16
        icon.layer.cornerCurve = .continuous
        icon.frame = CGRect(x: header.bounds.midX - 34, y: 10, width: 68, height: 68)
        icon.autoresizingMask = [.flexibleLeftMargin, .flexibleRightMargin]
        header.addSubview(icon)
        tableView.tableHeaderView = header
    }

    @objc private func closeSettings() { dismiss(animated: true) }

    override func numberOfSections(in tableView: UITableView) -> Int { groups.count }

    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int {
        groups[section].count
    }

    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? {
        switch section {
        case 0: return "拍摄"
        case 1: return "取景与反馈"
        case 2: return "隐私"
        default: return nil
        }
    }

    override func tableView(_ tableView: UITableView, titleForFooterInSection section: Int) -> String? {
        switch section {
        case 0:
            return "自动保存会将照片添加到系统相册。镜头不支持 DNG 时，只保存 JPEG。"
        case 1:
            return "开启前置镜像，自拍成片的左右方向与取景画面一致。"
        case 2:
            return "导入时只读取你选中的照片。草稿保存在本机 App 内，分享 JPEG 或 HEIF 时移除位置信息，原始 DNG 可能包含位置。"
        default:
            let bundle = Bundle.main
            let version = bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
            let build = bundle.object(forInfoDictionaryKey: "CFBundleVersion") as? String
            return ["SparkCamera", version, build.map { "(\($0))" }].compactMap { $0 }.joined(separator: " ")
        }
    }

    override func tableView(_ tableView: UITableView, cellForRowAt indexPath: IndexPath) -> UITableViewCell {
        let item = groups[indexPath.section][indexPath.row]
        let cell = UITableViewCell(style: .default, reuseIdentifier: nil)
        var content = UIListContentConfiguration.valueCell()
        content.text = item.title
        content.textProperties.numberOfLines = 0
        content.secondaryTextProperties.numberOfLines = 0
        content.image = UIImage(systemName: item.symbol)
        content.imageProperties.tintColor = accent
        content.imageProperties.reservedLayoutSize = CGSize(width: 24, height: 24)
        content.directionalLayoutMargins.top = 14
        content.directionalLayoutMargins.bottom = 14
        cell.selectionStyle = .none

        switch item.control {
        case let .choice(key, options):
            let selected = options.first { $0.value == settings[keyPath: key] } ?? options[0]
            content.secondaryText = selected.title
            let menu = UIMenu(title: item.title, children: options.map { choice in
                UIAction(title: choice.title, state: choice.value == selected.value ? .on : .off) { [weak self] _ in
                    guard let self, self.settings[keyPath: key] != choice.value else { return }
                    self.settings[keyPath: key] = choice.value
                    self.tableView.reloadRows(at: [indexPath], with: .none)
                    self.onChange()
                }
            })
            addMenu(menu, to: cell, content: content)
        case let .toggle(key):
            cell.contentConfiguration = content
            let toggle = UISwitch()
            toggle.isOn = settings[keyPath: key]
            toggle.onTintColor = accent
            toggle.accessibilityIdentifier = item.title
            toggle.accessibilityLabel = item.title
            toggle.addAction(UIAction { [weak self, weak toggle] _ in
                guard let self, let toggle, self.settings[keyPath: key] != toggle.isOn else { return }
                self.settings[keyPath: key] = toggle.isOn
                self.onChange()
            }, for: .valueChanged)
            cell.accessoryView = toggle
            cell.isAccessibilityElement = false
            cell.accessibilityElements = [toggle]
        case .reset:
            content.textProperties.color = .systemRed
            content.imageProperties.tintColor = .systemRed
            cell.contentConfiguration = content
            cell.selectionStyle = .default
            cell.accessibilityIdentifier = item.title
            cell.accessibilityTraits = .button
        }
        return cell
    }

    /// The entire row opens the native menu, even when large text wraps the selected value.
    private func addMenu(_ menu: UIMenu, to cell: UITableViewCell, content: UIListContentConfiguration) {
        let indicator = UIImageView(image: UIImage(systemName: "chevron.up.chevron.down",
                                                   withConfiguration: UIImage.SymbolConfiguration(textStyle: .caption1)))
        indicator.tintColor = .secondaryLabel
        indicator.setContentCompressionResistancePriority(.required, for: .horizontal)
        let labels = UIListContentView(configuration: content)
        let row = UIStackView(arrangedSubviews: [labels, indicator])
        row.alignment = .center
        row.translatesAutoresizingMaskIntoConstraints = false
        let area = cell.contentView
        area.addSubview(row)
        NSLayoutConstraint.activate([
            row.leadingAnchor.constraint(equalTo: area.leadingAnchor),
            row.trailingAnchor.constraint(equalTo: area.layoutMarginsGuide.trailingAnchor),
            row.topAnchor.constraint(equalTo: area.topAnchor),
            row.bottomAnchor.constraint(equalTo: area.bottomAnchor),
            row.heightAnchor.constraint(greaterThanOrEqualToConstant: 48)
        ])
        let button = UIButton(type: .system)
        button.frame = area.bounds
        button.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        button.menu = menu
        button.showsMenuAsPrimaryAction = true
        button.accessibilityIdentifier = content.text
        button.accessibilityLabel = content.text
        button.accessibilityValue = content.secondaryText
        area.addSubview(button)
        cell.isAccessibilityElement = false
        cell.accessibilityElements = [button]
    }

    override func tableView(_ tableView: UITableView, didSelectRowAt indexPath: IndexPath) {
        tableView.deselectRow(at: indexPath, animated: true)
        guard case .reset = groups[indexPath.section][indexPath.row].control else { return }
        let alert = UIAlertController(title: "重置拍摄设置？",
                                      message: "拍摄参数、构图和保存方式将恢复默认。草稿、自定义预设和隐私设置会保留。",
                                      preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel))
        alert.addAction(UIAlertAction(title: "重置", style: .destructive) { [weak self] _ in
            guard let self else { return }
            self.settings.resetShootingSettings()
            self.tableView.reloadData()
            self.onChange()
            UIAccessibility.post(notification: .announcement, argument: "拍摄设置已重置")
        })
        present(alert, animated: true)
    }
}
