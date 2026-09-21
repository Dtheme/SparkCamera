//
//  SCCameraToolOptionsView.swift
//  SparkCamera
//
//  Created by dzw on 2024/12/19.
//

import UIKit
import SnapKit
import SwiftMessages
import AVFoundation

// MARK: - Cell
class SCCameraToolOptionCell: UICollectionViewCell {
    
    // MARK: - UI Components
    private lazy var titleLabel: UILabel = {
        let label = UILabel()
        label.textAlignment = .center
        label.font = .systemFont(ofSize: 14)
        label.textColor = .systemGray6
        return label
    }()
    
    private lazy var iconView: UIImageView = {
        let view = UIImageView()
        view.contentMode = .scaleAspectFit
        view.isHidden = true
        return view
    }()
    
    // MARK: - Initialization
    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Setup
    private func setupUI() {
        contentView.addSubview(iconView)
        contentView.addSubview(titleLabel)
        titleLabel.snp.makeConstraints { make in
           make.edges.equalToSuperview().inset(8)
        }
    }
    
    // MARK: - Configuration
    func configure(with title: String, isSelected: Bool) {
        configure(with: title, previewImage: nil, isSelected: isSelected)
    }
    
    func configure(with title: String, previewImage: UIImage?, isSelected: Bool) {
        titleLabel.text = title
        titleLabel.textColor = isSelected ? SCConstants.themeColor : .systemGray6
        
        let hasImage = previewImage != nil
        iconView.image = previewImage
        iconView.isHidden = !hasImage
        iconView.tintColor = isSelected ? SCConstants.themeColor : UIColor.white.withAlphaComponent(0.85)
        
        if hasImage {
            titleLabel.font = isSelected ? .systemFont(ofSize: 12, weight: .medium) : .systemFont(ofSize: 12)
            iconView.snp.remakeConstraints { make in
                make.top.equalToSuperview().offset(20)
                make.centerX.equalToSuperview()
                make.size.equalTo(CGSize(width: 56, height: 42))
            }
            titleLabel.snp.remakeConstraints { make in
                make.top.equalTo(iconView.snp.bottom).offset(6)
                make.left.right.equalToSuperview().inset(2)
            }
        } else {
            titleLabel.font = isSelected ? .systemFont(ofSize: 14, weight: .medium) : .systemFont(ofSize: 14)
            titleLabel.snp.remakeConstraints { make in
                make.edges.equalToSuperview().inset(8)
            }
        }
    }
}

// MARK: - 选项视图代理
protocol SCCameraToolOptionsViewDelegate: AnyObject {
    func optionsView(_ optionsView: SCCameraToolOptionsView, didSelect option: SCToolOption, for type: SCToolType)
    func optionsView(_ optionsView: SCCameraToolOptionsView, didChangeSliderValue value: Float, for type: SCToolType)
}

/// 工具栏选项视图类型
public enum SCCameraToolOptionsViewType {
    case normal
    case scale
    
    /// 选项呈现方式的唯一判定入口：只有连续可调的曝光使用滑杆，
    /// 其余工具（含 ISO 这类离散档位）都用普通选项列表
    static func type(for toolType: SCToolType) -> SCCameraToolOptionsViewType {
        return toolType == .exposure ? .scale : .normal
    }
}

class SCCameraToolOptionsView: UIView {
    
    // MARK: - Properties
    weak var delegate: SCCameraToolOptionsViewDelegate?
    public var type: SCCameraToolOptionsViewType = .normal
    private var options: [SCToolOption] = []
    private var selectedOption: SCToolOption?
    private var toolType: SCToolType?
    private var selectedIndex: Int = 0
    //标题label
    private lazy var titleLabel: UILabel = {
        let label = UILabel()
        label.textAlignment = .center
        label.font = UIFont.systemFont(ofSize: 14, weight: .medium)
        label.textColor = .systemGray6
        return label
    }()


    var didSelectOption: ((SCToolOption) -> Void)?
//    var didChangeValue: ((Float) -> Void)?
    
    // MARK: - UI Components
    private lazy var collectionView: UICollectionView = {
        let layout = UICollectionViewFlowLayout()
        layout.scrollDirection = .horizontal
        layout.minimumLineSpacing = 0
        layout.minimumInteritemSpacing = 0
        
        let collectionView = UICollectionView(frame: .zero, collectionViewLayout: layout)
        collectionView.backgroundColor = .clear
        collectionView.delegate = self
        collectionView.dataSource = self
        collectionView.showsHorizontalScrollIndicator = false
        collectionView.register(SCCameraToolOptionCell.self, forCellWithReuseIdentifier: "OptionCell")
        return collectionView
    }()
    
    private lazy var scaleSlider: SCScaleSlider = {
        // 使用固定的用户友好范围 -2 ~ 2
        let config = SCScaleSliderConfig(
            minValue: -2.0,
            maxValue: 2.0,
            step: 0.1,
            defaultValue: 0.0
        )
        
        print("📏 [ScaleSlider] 初始化配置：")
        print("📏 [ScaleSlider] 用户范围：[-2.0, 2.0]")
        print("📏 [ScaleSlider] 步长：\(config.step)")
        
        let slider = SCScaleSlider(config: config)
        var customStyle = SCScaleSliderStyle.Style.vertical.style
        customStyle.scaleWidth = 10
        slider.style = customStyle
        
        // 设置值变化回调
        slider.valueChangedHandler = { [weak self] value in
            guard let self = self,
                  let toolType = self.toolType else { return }
            
            print("📏 [ScaleSlider] 用户值：\(value)")
            
            // 通过代理传递值变化
            self.delegate?.optionsView(self, didChangeSliderValue: value, for: toolType)
        }
        
        return slider
    }()
    
    /// 选项示例图缓存：previewImage 是带缩放绘制的计算属性，
    /// 布局与出列都会高频访问，必须只解析一次
    private var previewImages: [UIImage?] = []
    
    // MARK: - Initialization
    init(toolType: SCToolType, options: [SCToolOption], selectedIndex: Int, itemTitle: String) {
        super.init(frame: .zero)
        self.toolType = toolType
        self.options = options
        self.selectedIndex = selectedIndex
        self.previewImages = options.map { $0.previewImage }
        
        self.type = SCCameraToolOptionsViewType.type(for: toolType)
        self.titleLabel.text = itemTitle
        // 图形化选项（带示例图）自释义，右上角悬浮标题会与缩略图重叠，隐藏
        self.titleLabel.isHidden = previewImages.contains { $0 != nil }
        setupUI()
        configure(with: options)
    }
    
    override init(frame: CGRect) {
        super.init(frame: frame)
        setupUI()
    }
    
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }
    
    // MARK: - Setup
    private func setupUI() {
        backgroundColor = .clear
        
        addSubview(collectionView)
        addSubview(scaleSlider)
        addSubview(titleLabel)

        titleLabel.snp.makeConstraints { make in
            make.top.equalToSuperview().offset(16)
            make.right.equalToSuperview().offset(-16)
        }

        collectionView.snp.makeConstraints { make in
            make.edges.equalToSuperview()
        }
        
        scaleSlider.snp.makeConstraints { make in
//            make.left.right.equalToSuperview()
//            make.centerY.equalToSuperview()
//            make.height.equalTo(80)
            make.edges.equalToSuperview()
        }
        
        // 默认隐藏 scaleSlider
        scaleSlider.isHidden = true


        // 设置 scaleSlider 的值变化回调
        scaleSlider.valueChangedHandler = { [weak self] value in
            guard let self = self,
                  let toolType = self.toolType else { return }

            print("📏 [ScaleSlider] 原始值：\(value)")
            if toolType == .exposure {
                let range = SCCameraSettingsManager.shared.exposureRange
                print("📏 [ScaleSlider] 设备支持范围：[\(range.min), \(range.max)]")
            }

            // 通过代理传递值变化
            self.delegate?.optionsView(self, didChangeSliderValue: value, for: toolType)
        }
    }
    
    // MARK: - Public Methods
    func configure(with options: [SCToolOption]) {
        self.options = options
        
        // 根据类型显示不同的视图
        switch type {
        case .normal:
            collectionView.isHidden = false
            scaleSlider.isHidden = true
            collectionView.reloadData()
        case .scale:
            collectionView.isHidden = true
            scaleSlider.isHidden = false
            
            // 如果是曝光调节，设置当前值
            if toolType == .exposure {
                let currentValue = SCCameraSettingsManager.shared.exposureValue
                scaleSlider.setValue(currentValue, animated: false)
            }
        }
    }
    
    func updateSelectedOption(_ option: SCToolOption) {
        self.selectedOption = option
        collectionView.reloadData()
    }
    
    /// 隐藏选项视图
    func hide() {
        // 重置状态
        selectedOption = nil
        selectedIndex = 0
        
        // 隐藏视图
        isHidden = true
        
        // 重置所有子视图状态
        collectionView.isHidden = true
        scaleSlider.isHidden = true
    }
    
    /// 显示选项视图
    func show() {
        isHidden = false
        
        // 根据类型显示对应的视图
        switch type {
        case .normal:
            collectionView.isHidden = false
            scaleSlider.isHidden = true
        case .scale:
            collectionView.isHidden = true
            scaleSlider.isHidden = false
        }
    }
}

// MARK: - UICollectionViewDataSource
extension SCCameraToolOptionsView: UICollectionViewDataSource {
    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int {
        return options.count
    }
    
    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "OptionCell", for: indexPath)
        guard let optionCell = cell as? SCCameraToolOptionCell,
              indexPath.item < options.count else { return cell }
        optionCell.configure(with: options[indexPath.item].title,
                             previewImage: previewImages[indexPath.item],
                             isSelected: indexPath.item == selectedIndex)
        return optionCell
    }
}

// MARK: - UICollectionViewDelegate
extension SCCameraToolOptionsView: UICollectionViewDelegate {
    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        guard indexPath.item < options.count else { return }
        
        selectedIndex = indexPath.item
        collectionView.reloadData()
        
        let selectedOption = options[indexPath.item]
        if let toolType = toolType {
            delegate?.optionsView(self, didSelect: selectedOption, for: toolType)
        }
    }
}

// MARK: - UICollectionViewDelegateFlowLayout
extension SCCameraToolOptionsView: UICollectionViewDelegateFlowLayout {
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, sizeForItemAt indexPath: IndexPath) -> CGSize {
        guard indexPath.item < options.count else { return .zero }
        if previewImages[indexPath.item] != nil {
            return CGSize(width: 76, height: collectionView.bounds.height)
        }
        let width = (options[indexPath.item].title as NSString)
            .size(withAttributes: [.font: UIFont.systemFont(ofSize: 14)]).width + 32
        return CGSize(width: width, height: collectionView.bounds.height)
    }
    
    func collectionView(_ collectionView: UICollectionView, layout collectionViewLayout: UICollectionViewLayout, insetForSectionAt section: Int) -> UIEdgeInsets {
        return UIEdgeInsets(top: 0, left: 16, bottom: 0, right: 16)
    }
}
