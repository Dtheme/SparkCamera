import UIKit

/// Zoom applies to a single canvas so toggling the original never shifts the crop.
final class SCFilterView: UIScrollView, UIScrollViewDelegate {
    private let photo = UIImageView()
    private let renderer = SCPreviewRenderer()
    private var original: UIImage?
    private var filtered: UIImage?
    private var lastSize = CGSize.zero
    private var comparing = false
    var onCompare: ((Bool) -> Void)?
    var onDisplay: ((CGImage?) -> Void)?
    var displayedImage: CGImage? { photo.image?.cgImage }
    var onRenderError: (() -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        delegate = self
        maximumZoomScale = 5
        showsVerticalScrollIndicator = false
        showsHorizontalScrollIndicator = false
        contentInsetAdjustmentBehavior = .never
        photo.isAccessibilityElement = true
        photo.accessibilityLabel = "照片预览"
        photo.accessibilityHint = "双击放大，长按查看原图"
        photo.contentMode = .scaleAspectFit
        addSubview(photo)
        let doubleTap = UITapGestureRecognizer(target: self, action: #selector(zoomPhoto(_:)))
        doubleTap.numberOfTapsRequired = 2
        addGestureRecognizer(doubleTap)
        let compare = UILongPressGestureRecognizer(target: self, action: #selector(comparePhoto(_:)))
        compare.minimumPressDuration = 0.23
        addGestureRecognizer(compare)
    }

    required init?(coder: NSCoder) { fatalError() }

    func setImage(_ image: CGImage) {
        original = UIImage(cgImage: image)
        filtered = original
        photo.image = original
        lastSize = .zero
        setNeedsLayout()
    }

    func apply(_ edit: SCEditHistory.Edit) {
        guard let image = original?.cgImage else { return }
        renderer.submit(image, parameters: edit.parameters) { [weak self] output in
            guard let self else { return }
            guard let output else { self.onRenderError?(); return }
            self.filtered = UIImage(cgImage: output)
            if !self.comparing {
                self.photo.image = self.filtered
                self.onDisplay?(output)
            }
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        guard !bounds.isEmpty, lastSize != bounds.size, let image = original else { return }
        lastSize = bounds.size
        let zoom = zoomScale
        setZoomScale(1, animated: false)
        let rect = SCStageLayout.fit(image.size.width / image.size.height, in: CGRect(origin: .zero, size: bounds.size))
        photo.frame = CGRect(origin: .zero, size: rect.size)
        contentSize = rect.size
        setZoomScale(zoom, animated: false)
        centerPhoto()
    }

    func viewForZooming(in scrollView: UIScrollView) -> UIView? { photo }
    func scrollViewDidZoom(_ scrollView: UIScrollView) { centerPhoto() }

    private func centerPhoto() {
        photo.center = CGPoint(x: max(bounds.width, contentSize.width) * 0.5,
                               y: max(bounds.height, contentSize.height) * 0.5)
    }

    @objc private func zoomPhoto(_ tap: UITapGestureRecognizer) {
        let animate = !UIAccessibility.isReduceMotionEnabled
        if zoomScale > 1.01 {
            setZoomScale(1, animated: animate)
        } else {
            let center = tap.location(in: photo)
            let size = CGSize(width: bounds.width / 2.5, height: bounds.height / 2.5)
            zoom(to: CGRect(x: center.x - size.width / 2, y: center.y - size.height / 2,
                            width: size.width, height: size.height), animated: animate)
        }
    }

    @objc private func comparePhoto(_ gesture: UILongPressGestureRecognizer) {
        switch gesture.state {
        case .began: comparing = true
        case .ended, .cancelled, .failed: comparing = false
        default: return
        }
        photo.image = comparing ? original : filtered
        onDisplay?(displayedImage)
        onCompare?(comparing)
    }
}
