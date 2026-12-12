import UIKit

extension UIViewController {
    func presentShootingGuide() {
        let instructions = SCShootingGuideVC(style: .insetGrouped)
        let camera = self as? SCCameraVC
        camera?.guidePresented = true
        instructions.onClose = { [weak camera] in camera?.guidePresented = false }
        let guide = UINavigationController(rootViewController: instructions)
        if camera != nil { guide.overrideUserInterfaceStyle = .dark }
        guide.view.tintColor = SCConstants.guideColor
        if let sheet = guide.sheetPresentationController {
            sheet.detents = [.medium(), .large()]
            sheet.prefersGrabberVisible = true
        }
        present(guide, animated: !UIAccessibility.isReduceMotionEnabled)
    }
}

private final class SCShootingGuideVC: UITableViewController {
    var onClose: (() -> Void)?

    override func viewDidDisappear(_ animated: Bool) {
        super.viewDidDisappear(animated)
        onClose?()
    }

    private let sections = [
        ("工作台", [
            ("StudioGrid", "构图画册", "左右滑动照片，看看不同构图。点「显示辅助线」即可用于下次拍摄。点构图名称可更换线型。"),
            ("StudioPrints", "导入照片", "选取相册中的照片即可开始编辑。长按桌面的 App 图标，也能直接导入或拍摄。"),
            ("StudioAlbum", "保留草稿", "编辑时点右上角的更多，选择存为草稿。草稿保留原片与调整参数，仅存放在这台设备上。"),
            ("StudioDial", "导出选项", "点编辑页顶部的尺寸选择文件格式、长边和画质。保存和分享使用同一组设置。")
        ]),
        ("取景", [
            ("grid", "选择构图", "点网格选择辅助线。选好后，点按可隐藏或显示，长按可更换构图。"),
            ("viewfinder", "对焦与锁定", "点按主体对焦和测光，长按锁定。点按锁定标记可恢复连续对焦，点按别处可以重新测光。"),
            ("level", "找平", "双击画面打开水平仪。平拍时让两段线对齐，俯拍时将十字移入圆心。对齐后标记变为金色。"),
            ("plusminus.circle", "曝光补偿", "在自动测光下调节 EV，点数值归零。单独指定 ISO 或快门会锁定另一项的测光值。"),
            ("timer", "定时拍摄", "点快门开始倒计时，再点一次取消。离开相机时也会取消。")
        ]),
        ("照片", [
            ("camera.aperture", "保留原片", "在取景页顶部选择手动保存、JPEG 或 RAW+。RAW+ 使用原生焦段，DNG 会保留完整画幅。"),
            ("rectangle.expand.vertical", "分辨率", "支持多种分辨率时，点按工具栏内的像素数切换。最高分辨率只在本次使用相机时保留。"),
            ("crop", "重新构图", "点裁切图标选比例，拖动选区或轻点定位。切换滤镜会保留构图，点还原可同时复位裁切与色彩。"),
            ("camera.filters", "滤镜与强度", "再次点按选中的滤镜调节强度。单独修改的参数会保留，长按参数恢复预设值。"),
            ("rectangle.expand.vertical", "检查细节", "轻点照片切换全屏，长按看原图，双击或双指缩放。右上角可打开亮度直方图。"),
            ("chart.bar.fill", "检查曝光", "点按直方图标记接近纯黑和纯白的区域。蓝色表示暗部，红色表示高光。百分比为预览估算，标记不会写进照片。"),
            ("square.and.arrow.up", "保存与分享", "调色后另存 JPEG 或 HEIF。分享成片时移除位置等元数据，原始 DNG 保留原文件。")
        ])
    ]

    override func viewDidLoad() {
        super.viewDidLoad()
        title = "操作指南"
        navigationItem.rightBarButtonItem = UIBarButtonItem(title: "完成", style: .done, target: self, action: #selector(close))
        navigationItem.rightBarButtonItem?.accessibilityIdentifier = "关闭操作指南"
        tableView.register(UITableViewCell.self, forCellReuseIdentifier: "tip")
        tableView.rowHeight = UITableView.automaticDimension
    }

    @objc private func close() { dismiss(animated: !UIAccessibility.isReduceMotionEnabled) }
    override func numberOfSections(in tableView: UITableView) -> Int { sections.count }
    override func tableView(_ tableView: UITableView, titleForHeaderInSection section: Int) -> String? { sections[section].0 }
    override func tableView(_ tableView: UITableView, numberOfRowsInSection section: Int) -> Int { sections[section].1.count }
    override func tableView(_ tableView: UITableView, cellForRowAt path: IndexPath) -> UITableViewCell {
        let cell = tableView.dequeueReusableCell(withIdentifier: "tip", for: path)
        let (icon, name, body) = sections[path.section].1[path.row]
        var content = cell.defaultContentConfiguration()
        content.text = name
        content.textProperties.font = .preferredFont(forTextStyle: .headline)
        content.secondaryText = body
        content.secondaryTextProperties.font = .preferredFont(forTextStyle: .subheadline)
        content.secondaryTextProperties.color = .secondaryLabel
        content.secondaryTextProperties.numberOfLines = 0
        if path.section == 0 {
            content.image = UIImage(named: icon)
            content.imageProperties.maximumSize = CGSize(width: 32, height: 32)
            content.imageProperties.reservedLayoutSize = CGSize(width: 32, height: 32)
        } else {
            content.image = UIImage(systemName: icon)
        }
        content.imageProperties.tintColor = SCConstants.guideColor
        content.textToSecondaryTextVerticalPadding = 5
        content.directionalLayoutMargins.top = 13
        content.directionalLayoutMargins.bottom = 13
        cell.contentConfiguration = content
        cell.selectionStyle = .none
        return cell
    }
}
