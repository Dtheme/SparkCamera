//
//  SCCompositionPickerView.swift
//  SparkCamera
//
//  Created by dzw on 2026/8/21.
//

import UIKit
import SnapKit

/// 构图辅助线快捷选择面板：长按顶部网格按钮后在其下方弹出
class SCCompositionPickerView: UIView {

    /// 面板尺寸参数
    enum Metrics {
        static let itemWidth: CGFloat = 72
        static let itemHeight: CGFloat = 66
        static let spacing: CGFloat = 8
        static let columns: Int = 3
        static let inset: CGFloat = 12
        static let maxHeight: CGFloat = 300

        static var width: CGFloat {
            CGFloat(columns) * itemWidth + CGFloat(columns - 1) * spacing + inset * 2
        }

        static func height(for count: Int) -> CGFloat {
            let rows = Int(ceil(Double(count) / Double(columns)))
            let full = CGFloat(rows) * itemHeight + CGFloat(max(rows - 1, 0)) * spacing + inset * 2
            return min(full, maxHeight)
        }
    }

    var onSelect: ((SCCompositionType) -> Void)?

    private let types = SCCompositionType.allCases
    private var selectedType: SCCompositionType

    private lazy var blurView: UIVisualEffectView = {
        let view = UIVisualEffectView(effect: UIBlurEffect(style: .dark))
        view.layer.cornerRadius = 12
        view.clipsToBounds = true
        return view
    }()

    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .vertical
        layout.itemSize = CGSize(width: Metrics.itemWidth, height: Metrics.itemHeight)
        layout.minimumInteritemSpacing = Metrics.spacing
        layout.minimumLineSpacing = Metrics.spacing
        layout.sectionInset = UIEdgeInsets(top: Metrics.inset, left: Metrics.inset,
                                           bottom: Metrics.inset, right: Metrics.inset)

        let collection = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collection.backgroundColor = .clear
        collection.showsVerticalScrollIndicator = false
        collection.dataSource = self
        collection.delegate = self
        collection.register(Cell.self, forCellWithReuseIdentifier: Cell.reuseIdentifier)
        return collection
    }()

    init(selected: SCCompositionType) {
        self.selectedType = selected
        super.init(frame: .zero)
        setupUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        addSubview(blurView)
        blurView.contentView.addSubview(collectionView)

        blurView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        collectionView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
    }

    /// 滚动到当前选中项，避免弹出时选中项在可视区之外
    func scrollToSelected() {
        guard let index = types.firstIndex(of: selectedType) else { return }
        collectionView.layoutIfNeeded()
        collectionView.scrollToItem(at: IndexPath(item: index, section: 0),
                                    at: .centeredVertically, animated: false)
    }

    /// 外部状态变化时同步高亮（例如短按按钮切换了显隐）
    func updateSelection(_ type: SCCompositionType) {
        guard type != selectedType else { return }
        selectedType = type
        collectionView.reloadData()
    }
}

// MARK: - UICollectionViewDataSource
extension SCCompositionPickerView: UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return types.count
    }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: Cell.reuseIdentifier, for: indexPath)
        guard let pickerCell = cell as? Cell, indexPath.item < types.count else { return cell }
        let type = types[indexPath.item]
        pickerCell.configure(with: type, isSelected: type == selectedType)
        return pickerCell
    }
}

// MARK: - UICollectionViewDelegate
extension SCCompositionPickerView: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard indexPath.item < types.count else { return }
        let type = types[indexPath.item]
        guard type != selectedType else { return }

        selectedType = type
        collectionView.reloadData()
        onSelect?(type)
    }
}

// MARK: - Cell
private extension SCCompositionPickerView {

    final class Cell: UICollectionViewCell {
        static let reuseIdentifier = "SCCompositionPickerCell"

        private lazy var container: UIView = {
            let view = UIView()
            view.layer.cornerRadius = 8
            view.layer.borderWidth = 1
            return view
        }()

        private lazy var imageView: UIImageView = {
            let view = UIImageView()
            view.contentMode = .scaleAspectFit
            return view
        }()

        private lazy var titleLabel: UILabel = {
            let label = UILabel()
            label.font = .systemFont(ofSize: 9)
            label.textAlignment = .center
            label.adjustsFontSizeToFitWidth = true
            label.minimumScaleFactor = 0.8
            return label
        }()

        override init(frame: CGRect) {
            super.init(frame: frame)

            contentView.addSubview(container)
            container.addSubview(imageView)
            contentView.addSubview(titleLabel)

            container.snp.makeConstraints { make in
                make.top.left.right.equalToSuperview()
                make.height.equalTo(46)
            }
            imageView.snp.makeConstraints { make in
                make.center.equalToSuperview()
                make.size.equalTo(CGSize(width: 40, height: 30))
            }
            titleLabel.snp.makeConstraints { make in
                make.top.equalTo(container.snp.bottom).offset(3)
                make.left.right.equalToSuperview()
            }
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) has not been implemented")
        }

        func configure(with type: SCCompositionType, isSelected: Bool) {
            // 加载器返回的是 template 图，切换选中态只需改 tintColor
            imageView.image = type.icon
            imageView.tintColor = isSelected ? SCConstants.themeColor : .white
            titleLabel.text = type.title
            titleLabel.textColor = isSelected ? SCConstants.themeColor : UIColor.white.withAlphaComponent(0.85)
            container.backgroundColor = isSelected
                ? SCConstants.themeColor.withAlphaComponent(0.18)
                : UIColor.white.withAlphaComponent(0.08)
            container.layer.borderColor = isSelected
                ? SCConstants.themeColor.cgColor
                : UIColor.clear.cgColor
        }
    }
}
