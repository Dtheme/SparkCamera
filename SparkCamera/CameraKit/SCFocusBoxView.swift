import UIKit

/// Short, open corners leave the subject visible. A dark under-stroke keeps the
/// target legible when focusing on backlit subjects and pale backgrounds.
final class SCFocusBoxView: UIView {
    override class var layerClass: AnyClass { CAShapeLayer.self }
    private let brackets = CAShapeLayer()

    override init(frame: CGRect) {
        super.init(frame: frame)
        alpha = 0
        let outline = layer as! CAShapeLayer
        for stroke in [outline, brackets] {
            stroke.fillColor = nil
            stroke.lineCap = .round
            stroke.lineJoin = .round
        }
        outline.strokeColor = UIColor.black.withAlphaComponent(0.5).cgColor
        outline.lineWidth = 3.5
        brackets.strokeColor = SCConstants.themeColor.cgColor
        brackets.lineWidth = 1.8
        layer.addSublayer(brackets)
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        let rect = bounds.insetBy(dx: 2, dy: 2)
        guard !rect.isEmpty else { return }
        let path = UIBezierPath()
        let length = min(15, min(rect.width, rect.height) / 3)
        for x in [rect.minX, rect.maxX] {
            for y in [rect.minY, rect.maxY] {
                path.move(to: CGPoint(x: x + (x < rect.midX ? length : -length), y: y))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x, y: y + (y < rect.midY ? length : -length)))
            }
        }
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        (layer as! CAShapeLayer).path = path.cgPath
        brackets.frame = bounds
        brackets.path = path.cgPath
        CATransaction.commit()
    }

    func show(animated: Bool) {
        alpha = 1
        guard animated, !UIAccessibility.isReduceMotionEnabled else { return }
        transform = CGAffineTransform(scaleX: 1.24, y: 1.24)
        SCConstants.animate { self.transform = .identity }
    }

    func fade() {
        guard alpha != 0 else { return }
        SCConstants.animate { self.alpha = 0 }
    }
}
