import UIKit

/// Only visible thumbnails are requested. Reused cells never display a late result.
final class SCFilterOptionView: UIView, UICollectionViewDataSource, UICollectionViewDelegate {
    var onSelect: ((SCFilterTemplate) -> Void)?
    private let queue: OperationQueue = {
        let q = OperationQueue()
        q.qualityOfService = .utility
        q.maxConcurrentOperationCount = 1
        return q
    }()
    private let cache = NSCache<NSNumber, UIImage>()
    private var sample: CGImage?
    private var templates = SCFilterTemplate.templates
    private let strip: UICollectionView
    private var selected = 0

    override init(frame: CGRect) {
        let flow = UICollectionViewFlowLayout()
        flow.scrollDirection = .horizontal
        flow.itemSize = CGSize(width: 68, height: 86)
        flow.minimumLineSpacing = 8
        flow.sectionInset = UIEdgeInsets(top: 0, left: 12, bottom: 0, right: 12)
        strip = UICollectionView(frame: .zero, collectionViewLayout: flow)
        super.init(frame: frame)
        strip.backgroundColor = .clear
        strip.showsHorizontalScrollIndicator = false
        strip.contentInsetAdjustmentBehavior = .never
        strip.dataSource = self
        strip.delegate = self
        strip.register(Cell.self, forCellWithReuseIdentifier: "filter")
        cache.countLimit = 32
        addSubview(strip)
    }

    required init?(coder: NSCoder) { fatalError() }
    deinit { queue.cancelAllOperations() }

    override func layoutSubviews() {
        super.layoutSubviews()
        strip.frame = bounds
    }

    func load(sample: CGImage, customs: [SCFilterTemplate]) {
        queue.cancelAllOperations()
        cache.removeAllObjects()
        self.sample = sample
        templates = SCFilterTemplate.templates + customs
        strip.reloadData()
    }

    func select(name: String, scroll: Bool) {
        guard let index = templates.firstIndex(where: { $0.name == name }) else { return }
        selected = index
        let path = IndexPath(item: index, section: 0)
        strip.selectItem(at: path, animated: scroll && !UIAccessibility.isReduceMotionEnabled,
                         scrollPosition: scroll ? .centeredHorizontally : [])
    }

    func collectionView(_ collectionView: UICollectionView, numberOfItemsInSection section: Int) -> Int { templates.count }

    func collectionView(_ collectionView: UICollectionView, cellForItemAt indexPath: IndexPath) -> UICollectionViewCell {
        let cell = collectionView.dequeueReusableCell(withReuseIdentifier: "filter", for: indexPath) as! Cell
        let index = indexPath.item
        let key = NSNumber(value: index)
        let template = templates[index]
        cell.title.text = template.name
        cell.accessibilityLabel = template.name
        cell.isSelected = selected == index
        cell.image.image = cache.object(forKey: key)
        cell.task?.cancel()
        cell.image.alpha = 1
        guard cell.image.image == nil, let sample else { return cell }
        cell.image.image = UIImage(cgImage: sample)
        cell.image.alpha = 0.55
        let task = BlockOperation()
        task.addExecutionBlock { [weak self, weak cell, weak task] in
            guard task?.isCancelled == false,
                  let result = SCImageRenderer.preview(sample, parameters: template.parameters) else { return }
            DispatchQueue.main.async {
                guard let task, !task.isCancelled, cell?.task === task else { return }
                let thumbnail = UIImage(cgImage: result)
                self?.cache.setObject(thumbnail, forKey: key)
                cell?.image.image = thumbnail
                SCConstants.animate { cell?.image.alpha = 1 }
            }
        }
        cell.task = task
        queue.addOperation(task)
        return cell
    }

    func collectionView(_ collectionView: UICollectionView, didSelectItemAt indexPath: IndexPath) {
        UISelectionFeedbackGenerator().selectionChanged()
        onSelect?(templates[indexPath.item])
    }

    private final class Cell: UICollectionViewCell {
        var task: Operation?
        let image = UIImageView()
        let title = UILabel()
        override init(frame: CGRect) {
            super.init(frame: frame)
            isAccessibilityElement = true
            image.frame = CGRect(x: 2, y: 2, width: 64, height: 62)
            image.contentMode = .scaleAspectFill
            image.clipsToBounds = true
            image.backgroundColor = SCConstants.panel
            image.layer.cornerRadius = 11
            image.layer.cornerCurve = .continuous
            image.layer.borderColor = SCConstants.themeColor.cgColor
            title.frame = CGRect(x: 0, y: 67, width: 68, height: 18)
            title.font = .systemFont(ofSize: 12, weight: .medium)
            title.textAlignment = .center
            contentView.addSubview(image)
            contentView.addSubview(title)
        }
        required init?(coder: NSCoder) { fatalError() }
        override var isSelected: Bool {
            didSet {
                image.layer.borderWidth = isSelected ? 2 : 0
                title.textColor = isSelected ? SCConstants.themeColor : SCConstants.secondary
                accessibilityTraits = isSelected ? [.button, .selected] : .button
            }
        }
        override var isHighlighted: Bool { didSet { contentView.alpha = isHighlighted ? 0.65 : 1 } }
        override func prepareForReuse() {
            super.prepareForReuse()
            task?.cancel()
            task = nil
        }
    }
}
