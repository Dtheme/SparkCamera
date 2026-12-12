import UIKit

/// Browsing a photograph changes its suggested composition, never the shooting preference.
final class SCStudioAlbum: UIView, UIScrollViewDelegate {
    struct Plate {
        let artwork: String
        let subject: String
        let guide: SCCompositionType
        let caption: String
        // Normalized source coordinates measured in each square print. Pin the subject
        // to the suggested guide even when the viewfinder changes aspect or display.
        let subjectPoint: CGPoint
        let guidePoint: CGPoint

        func imageFrame(in size: CGSize) -> CGRect {
            let x = guidePoint.x * size.width, y = guidePoint.y * size.height
            let side = max(x / subjectPoint.x, (size.width - x) / (1 - subjectPoint.x),
                           y / subjectPoint.y, (size.height - y) / (1 - subjectPoint.y))
            return CGRect(x: x - side * subjectPoint.x, y: y - side * subjectPoint.y,
                          width: side, height: side)
        }
    }

    static let collection = [
        Plate(artwork: "Highland", subject: "山湖与倒影", guide: .centerLineH, caption: "把岸线放在正中，让山与倒影相接。",
              subjectPoint: CGPoint(x: 0.50, y: 0.515), guidePoint: CGPoint(x: 0.5, y: 0.5)),
        Plate(artwork: "Arcade", subject: "拱廊里的行人", guide: .vanishingLines, caption: "沿着拱廊的线条，等人走到光里。",
              subjectPoint: CGPoint(x: 0.477, y: 0.546), guidePoint: CGPoint(x: 0.5, y: 1.0 / 3)),
        Plate(artwork: "Coast", subject: "海上的帆船", guide: .thirds, caption: "把帆放在右下交点，给海面留白。",
              subjectPoint: CGPoint(x: 0.666, y: 0.671), guidePoint: CGPoint(x: 2.0 / 3, y: 2.0 / 3))
    ]
    private var plates: [Plate] { Self.collection }
    private let scroll = UIScrollView()
    private let pager = UIPageControl()
    private let lines = SCCompositionGuideView()
    private var prints: [UIImageView] = []
    private var page = 0
    private var lastSize = CGSize.zero
    private var resizing = false
    var plate: Plate { plates[page] }
    var onTurn: (() -> Void)?
    var mode: SCCompositionType {
        get { lines.mode }
        set { lines.mode = newValue }
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerCurve = .continuous
        layer.cornerRadius = 10
        scroll.isPagingEnabled = true
        scroll.showsHorizontalScrollIndicator = false
        scroll.contentInsetAdjustmentBehavior = .never
        scroll.scrollsToTop = false
        scroll.delegate = self
        scroll.accessibilityIdentifier = "构图画册"
        scroll.accessibilityLabel = "构图画册"
        addSubview(scroll)
        for plate in plates {
            let photo = UIImageView()
            let viewport = UIView()
            viewport.isAccessibilityElement = true
            viewport.accessibilityTraits = .image
            viewport.accessibilityLabel = plate.subject
            viewport.accessibilityHint = "左右滑动浏览其他构图"
            viewport.clipsToBounds = true
            viewport.addSubview(photo)
            prints.append(photo)
            scroll.addSubview(viewport)
        }
        addSubview(lines)
        pager.numberOfPages = plates.count
        pager.hidesForSinglePage = true
        pager.allowsContinuousInteraction = false
        pager.pageIndicatorTintColor = UIColor.white.withAlphaComponent(0.55)
        pager.currentPageIndicatorTintColor = .white
        pager.layer.shadowColor = UIColor.black.cgColor
        pager.layer.shadowOffset = CGSize(width: 0, height: 1)
        pager.layer.shadowOpacity = 0.42
        pager.layer.shadowRadius = 3
        pager.addAction(UIAction { [weak self] _ in
            guard let self else { return }
            let x = CGFloat(self.pager.currentPage) * self.scroll.bounds.width
            self.scroll.setContentOffset(CGPoint(x: x, y: 0), animated: !UIAccessibility.isReduceMotionEnabled)
        }, for: .valueChanged)
        addSubview(pager)
        updatePage()
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty, bounds.size != lastSize else { return }
        resizing = true
        defer { resizing = false }
        lastSize = bounds.size
        scroll.frame = bounds
        scroll.contentSize = CGSize(width: bounds.width * CGFloat(plates.count), height: bounds.height)
        for (i, photo) in prints.enumerated() {
            photo.superview?.frame = bounds.offsetBy(dx: CGFloat(i) * bounds.width, dy: 0)
            photo.frame = plates[i].imageFrame(in: bounds.size)
        }
        scroll.contentOffset = CGPoint(x: CGFloat(page) * bounds.width, y: 0)
        lines.frame = bounds
        pager.frame = CGRect(x: bounds.midX - 53, y: bounds.height - 44, width: 106, height: 44)
        pager.isHidden = bounds.height < 110
    }

    func scrollViewDidScroll(_ scrollView: UIScrollView) {
        let width = scrollView.bounds.width
        guard !resizing, width > 0 else { return }
        let offset = scrollView.contentOffset.x / width
        let next = min(plates.count - 1, max(0, Int(offset.rounded())))
        // Prepare a neighbouring print only when a swipe is actually underway.
        for i in [Int(floor(offset)), Int(ceil(offset))] where prints.indices.contains(i) {
            loadPrint(i)
        }
        guard next != page else { return }
        page = next
        updatePage()
        onTurn?()
    }

    private func loadPrint(_ index: Int) {
        guard prints[index].image == nil else { return }
        prints[index].image = UIImage(named: plates[index].artwork)
    }

    private func updatePage() {
        loadPrint(page)
        pager.currentPage = page
        pager.accessibilityLabel = "选择构图照片"
        pager.accessibilityValue = "\(plate.subject)，第 \(page + 1) 张，共 \(plates.count) 张"
        scroll.accessibilityValue = "\(page + 1) / \(plates.count)"
        for (i, photo) in prints.enumerated() { photo.superview?.accessibilityElementsHidden = i != page }
    }
}

/// A single large target for each illustrated tool, including its text and whitespace.
final class SCStudioAction: UIButton {
    private let artwork = UIImageView()
    private let caption = UILabel()
    private let badge = UILabel()
    private let activity = UIActivityIndicatorView(style: .medium)
    var horizontal = false { didSet { if horizontal != oldValue { setNeedsLayout() } } }

    init(_ text: String, artwork name: String, ink: UIColor) {
        super.init(frame: .zero)
        accessibilityIdentifier = text
        accessibilityLabel = text
        isAccessibilityElement = true
        artwork.image = UIImage(named: name)
        artwork.contentMode = .scaleAspectFit
        caption.font = UIFontMetrics(forTextStyle: .callout).scaledFont(for: .systemFont(ofSize: 16, weight: .medium), maximumPointSize: 21)
        caption.adjustsFontForContentSizeCategory = true
        caption.adjustsFontSizeToFitWidth = true
        caption.minimumScaleFactor = 0.68
        caption.text = text
        caption.textColor = ink
        badge.font = .monospacedDigitSystemFont(ofSize: 11, weight: .semibold)
        badge.backgroundColor = UIColor(red: 0.68, green: 0.25, blue: 0.13, alpha: 1)
        badge.textColor = .white
        badge.layer.cornerRadius = 10
        badge.clipsToBounds = true
        badge.textAlignment = .center
        badge.isHidden = true
        activity.color = ink
        for item in [artwork, caption, badge, activity] {
            item.isUserInteractionEnabled = false
            item.isAccessibilityElement = false
            addSubview(item)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func displayCount(_ count: Int) {
        badge.isHidden = count == 0
        badge.text = count > 99 ? "99+" : "\(count)"
        accessibilityValue = "\(count) 份"
        setNeedsLayout()
    }

    func setLoading(_ loading: Bool, title: String) {
        caption.text = title
        accessibilityLabel = title
        artwork.isHidden = loading
        if loading { activity.startAnimating() } else { activity.stopAnimating() }
    }

    override var isEnabled: Bool {
        didSet { alpha = isEnabled ? 1 : 0.48 }
    }

    override var isHighlighted: Bool {
        didSet {
            guard oldValue != isHighlighted else { return }
            if UIAccessibility.isReduceMotionEnabled {
                artwork.alpha = isHighlighted ? 0.65 : 1
                return
            }
            UIView.animate(withDuration: isHighlighted ? 0.1 : 0.24, delay: 0, usingSpringWithDamping: 0.76,
                           initialSpringVelocity: 0, options: [.allowUserInteraction, .beginFromCurrentState]) {
                self.artwork.transform = self.isHighlighted ? CGAffineTransform(scaleX: 0.92, y: 0.92) : .identity
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let w = bounds.width, h = bounds.height
        let side = horizontal ? max(0, min(80, w * 0.34, h - 4)) : max(0, min(90, w * 0.8, h - 35))
        let center = horizontal ? CGPoint(x: w * 0.12 + side / 2, y: h / 2) : CGPoint(x: w / 2, y: (h - 28) / 2)
        artwork.bounds.size = CGSize(width: side, height: side)
        artwork.center = center
        activity.center = center
        caption.textAlignment = horizontal ? .left : .center
        let start = center.x + side / 2 + 15
        caption.frame = horizontal ? CGRect(x: start, y: 0, width: max(0, w - start), height: h) :
            CGRect(x: 1, y: center.y + side / 2 + 4, width: max(0,w - 2), height: 26)
        let badgeWidth = max(20, badge.intrinsicContentSize.width + 9)
        badge.frame = CGRect(x: min(w - badgeWidth, center.x + side * 0.29), y: max(0, center.y - side / 2),
                             width: badgeWidth, height: 20)
    }
}
