import UIKit

/// Replaces the controls while choosing a guide. The actual viewfinder stays unobstructed.
final class SCCompositionPickerView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onSelect: ((SCCompositionType) -> Void)?
    var onClose: (() -> Void)?
    var viewfinderSize: (() -> CGSize)?

    private let title = UILabel()
    private let hint = UILabel()
    private let turn = UIButton.icon("arrow.triangle.2.circlepath", "切换方向", size: 17)
    private let done = UIButton(type: .system)
    private let flow = UICollectionViewFlowLayout()
    private let collection: UICollectionView
    private var options = SCCompositionType.families
    private var selected: SCCompositionType
    private var previousSize: CGSize = .zero
    private var diagramSize = CGSize(width: 48, height: 36)

    init(selected: SCCompositionType, remembered: SCCompositionType) {
        self.selected = selected
        collection = UICollectionView(frame: .zero, collectionViewLayout: flow)
        super.init(frame: .zero)
        if let index = options.firstIndex(of: remembered.family) { options[index] = remembered }

        backgroundColor = SCConstants.background
        accessibilityViewIsModal = true
        title.font = .systemFont(ofSize: 16, weight: .semibold)
        title.adjustsFontSizeToFitWidth = true
        title.minimumScaleFactor = 0.75
        title.accessibilityTraits = .header
        hint.textColor = SCConstants.secondary
        hint.font = .systemFont(ofSize: 13)
        hint.numberOfLines = 2
        hint.adjustsFontSizeToFitWidth = true
        hint.minimumScaleFactor = 0.87
        turn.tintColor = SCConstants.themeColor
        turn.accessibilityHint = "切换这组辅助线的方向"
        turn.onPress { [weak self] in
            guard let self else { return }
            self.choose(self.selected.nextState())
        }
        done.setTitle("完成", for: .normal)
        done.accessibilityIdentifier = "完成构图"
        done.titleLabel?.font = .systemFont(ofSize: 16, weight: .semibold)
        done.tintColor = SCConstants.themeColor
        done.onPress { [weak self] in self?.onClose?() }
        collection.contentInsetAdjustmentBehavior = .never
        collection.backgroundColor = .clear
        collection.delaysContentTouches = false
        collection.showsHorizontalScrollIndicator = false
        flow.minimumLineSpacing = 6
        flow.minimumInteritemSpacing = 6
        collection.register(Cell.self, forCellWithReuseIdentifier: "guide")
        collection.dataSource = self
        collection.delegate = self
        [title, turn, done, hint, collection].forEach(addSubview)
        updateHeader()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func accessibilityPerformEscape() -> Bool {
        onClose?()
        return true
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty else { return }
        let span = min(bounds.width, 650)
        let pad = (bounds.width - span) / 2
        let horizontal = bounds.height < 258
        let top = horizontal ? max(0, (bounds.height - 174) / 2) : 6
        let header: CGFloat = horizontal ? min(82, max(64, bounds.height - 88)) : 92
        title.frame = CGRect(x: pad + 14, y: top, width: max(1, span - 122), height: 44)
        turn.frame = CGRect(x: pad + span - 105, y: top, width: 44, height: 44)
        done.frame = CGRect(x: pad + span - 60, y: top, width: 54, height: 44)
        hint.frame = CGRect(x: pad + 14, y: top + 39, width: max(1, span - 28), height: max(24, header - 44))

        let frameSize = viewfinderSize?() ?? .zero
        let diagram = (frameSize.width <= 0 || frameSize.height <= 0) ? diagramSize : SCStageLayout.fit(frameSize.width / frameSize.height,
            in: CGRect(x: 0, y: 0, width: 56, height: 44)).size
        let changed = diagram != diagramSize
        diagramSize = diagram
        guard previousSize != bounds.size || changed else { return }
        previousSize = bounds.size
        let y = top + header
        let h = max(1, bounds.height - y - 4)
        collection.frame = CGRect(x: pad, y: y, width: span, height: h)
        flow.sectionInset = UIEdgeInsets(top: 0, left: 10, bottom: 0, right: 10)
        flow.scrollDirection = horizontal ? .horizontal : .vertical
        let columns = max(2, floor((span - 14) / 84))
        let itemWidth = horizontal ? 76 : floor((span - 20 - 6 * (columns - 1)) / columns)
        flow.itemSize = CGSize(width: max(1, itemWidth), height: min(84, h))
        flow.invalidateLayout()
        if changed { collection.reloadData() }
        collection.layoutIfNeeded()
        focusSelection(animated: false)
    }

    private func focusSelection(animated: Bool) {
        guard let index = options.firstIndex(of: selected), !collection.bounds.isEmpty else { return }
        collection.selectItem(at: IndexPath(item: index, section: 0),
                              animated: animated && !UIAccessibility.isReduceMotionEnabled,
                              scrollPosition: flow.scrollDirection == .horizontal ? .centeredHorizontally : .centeredVertically)
    }

    private func updateHeader() {
        title.text = selected == .off ? "构图辅助线" : selected.title
        hint.text = selected.advice
        turn.isHidden = selected.orientations.count == 1
        turn.accessibilityValue = selected.title
    }

    private func choose(_ option: SCCompositionType) {
        guard let index = options.firstIndex(where: { $0.family == option.family }) else { return }
        if selected == option {
            onClose?()
            return
        }
        selected = option
        options[index] = option
        updateHeader()
        let path = IndexPath(item: index, section: 0)
        (collection.cellForItem(at: path) as? Cell)?.configure(option, size: diagramSize)
        focusSelection(animated: true)
        onSelect?(option)
        if UIAccessibility.isVoiceOverRunning {
            UIAccessibility.post(notification: .announcement, argument: "\(option.title)，\(option.advice)")
        }
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        options.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "guide", for: indexPath) as! Cell
        let option = options[indexPath.item]
        cell.configure(option, size: diagramSize)
        cell.isSelected = option == selected
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        choose(options[indexPath.item])
    }

    private final class Cell: UICollectionViewCell {
        private let icon = UIImageView()
        private let title = UILabel()

        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            icon.contentMode = .center
            title.textAlignment = .center
            title.font = .systemFont(ofSize: 12, weight: .medium)
            title.adjustsFontSizeToFitWidth = true
            title.minimumScaleFactor = 0.8
            contentView.layer.cornerRadius = 12
            contentView.layer.cornerCurve = .continuous
            contentView.layer.borderWidth = 1.5
            contentView.addSubview(icon)
            contentView.addSubview(title)
            restyle()
        }

        required init?(coder: NSCoder) { fatalError() }

        override func layoutSubviews() {
            super.layoutSubviews()
            let h = bounds.height
            icon.frame = CGRect(x: 0, y: 0, width: bounds.width, height: max(0, h - 24))
            title.frame = CGRect(x: 3, y: h - 25, width: bounds.width - 6, height: 20)
        }

        func configure(_ option: SCCompositionType, size: CGSize) {
            icon.image = option.diagram(size: size)
            title.text = option.familyTitle
            accessibilityIdentifier = option.familyTitle
            accessibilityLabel = option.title
            accessibilityHint = option.advice
        }

        override var isSelected: Bool { didSet { restyle() } }
        override var isHighlighted: Bool { didSet { contentView.alpha = isHighlighted ? 0.65 : 1 } }

        private func restyle() {
            let color: UIColor = isSelected ? SCConstants.themeColor : .white
            title.textColor = color
            icon.tintColor = color
            contentView.backgroundColor = isSelected ? color.withAlphaComponent(0.12) : SCConstants.panel
            contentView.layer.borderColor = isSelected ? color.cgColor : UIColor.clear.cgColor
            accessibilityTraits = isSelected ? [.button, .selected] : .button
        }
    }
}
