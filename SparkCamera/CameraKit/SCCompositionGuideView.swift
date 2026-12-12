import UIKit

/// Vector strokes are redrawn only for new geometry or style, never per camera frame.
public final class SCCompositionGuideView: UIView {
    var mode: SCCompositionType = .off {
        didSet { if mode != oldValue { refresh() } }
    }

    var isGuideVisible = true {
        didSet { if isGuideVisible != oldValue { refresh() } }
    }

    public override init(frame: CGRect) {
        super.init(frame: frame)
        setup()
    }

    public required init?(coder: NSCoder) {
        super.init(coder: coder)
        setup()
    }

    private func setup() {
        isOpaque = false
        backgroundColor = .clear
        isUserInteractionEnabled = false
        contentMode = .redraw
        refresh()
    }

    private func refresh() {
        isHidden = mode == .off || !isGuideVisible
        if !isHidden { setNeedsDisplay() }
    }

    public override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        if traitCollection.accessibilityContrast != previousTraitCollection?.accessibilityContrast {
            setNeedsDisplay()
        }
    }

    public override func draw(_ rect: CGRect) {
        guard !isHidden, !bounds.isEmpty else { return }
        let strong = traitCollection.accessibilityContrast == .high
        let width: CGFloat = strong ? 1.25 : max(0.7, 1.5 / max(1, traitCollection.displayScale))
        let path = UIBezierPath()
        for component in mode.paths(in: bounds) { path.append(component) }
        path.lineJoinStyle = .round
        path.lineCapStyle = .round
        let radius = min(4, max(2.5, min(bounds.width, bounds.height) * 0.009))
        let rings = UIBezierPath()
        for point in mode.anchors(in: bounds) {
            rings.append(UIBezierPath(ovalIn: CGRect(x: point.x - radius, y: point.y - radius,
                                                     width: 2 * radius, height: 2 * radius)))
        }

        // Contrast on both snow and shadows without a blurred full-screen layer shadow.
        UIColor.black.withAlphaComponent(strong ? 0.65 : 0.34).setStroke()
        path.lineWidth = width + 1
        path.stroke()
        UIColor.white.withAlphaComponent(strong ? 0.96 : 0.74).setStroke()
        path.lineWidth = width
        path.stroke()
        guard !rings.isEmpty else { return }
        // Leave a small opening for the subject underneath each alignment point.
        UIColor.clear.setFill()
        rings.fill(with: .clear, alpha: 1)
        UIColor.black.withAlphaComponent(0.6).setStroke()
        rings.lineWidth = width + 1.5
        rings.stroke()
        SCConstants.themeColor.setStroke()
        rings.lineWidth = width + 0.4
        rings.stroke()
    }
}
