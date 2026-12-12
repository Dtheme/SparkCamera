import UIKit

/// Hysteresis keeps the guides stable when the phone is almost level or nearly flat.
struct SCLevelReading: Equatable {
    let overhead: Bool
    let aligned: Bool
    let roll: CGFloat
    let offset: CGPoint

    init(x: Double, y: Double, previous: SCLevelReading?) {
        let projection = hypot(x, y)
        overhead = projection < (previous?.overhead == true ? 0.32 : 0.22)
        let tolerance = previous?.aligned == true && previous?.overhead == overhead ? 1.35 : 0.75
        let angle = atan2(x, -y).remainder(dividingBy: .pi / 2)
        let deviation = overhead ? asin(min(1, projection)) : abs(angle)
        aligned = deviation < tolerance * .pi / 180
        roll = aligned ? 0 : CGFloat(angle)
        let gain = min(380, 32 / max(0.001, projection))
        offset = aligned ? .zero : CGPoint(x: x * gain, y: -y * gain)
    }
}

final class SCHorizontalIndicatorView: UIView {
    private var reading: SCLevelReading?
    private var lastFeedback: TimeInterval = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        contentMode = .redraw
        layer.shadowOpacity = 0.65
        layer.shadowOffset = CGSize(width: 0, height: 0.5)
        layer.shadowRadius = 1.2
    }

    required init?(coder: NSCoder) { fatalError() }

    func update(x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return }
        let next = SCLevelReading(x: x, y: y, previous: reading)
        let now = ProcessInfo.processInfo.systemUptime
        if next.aligned, reading?.aligned == false, now - lastFeedback >= 1.5 {
            UISelectionFeedbackGenerator().selectionChanged()
            lastFeedback = now
        }
        if let old = reading, old.overhead == next.overhead, old.aligned == next.aligned {
            if next.overhead {
                if hypot(old.offset.x - next.offset.x, old.offset.y - next.offset.y) < 0.4 { return }
            } else if abs(old.roll - next.roll) < 0.002 { return }
        }
        reading = next
        setNeedsDisplay()
    }

    func clear() {
        reading = nil
        setNeedsDisplay()
    }

    override func draw(_ rect: CGRect) {
        guard let reading, let context = UIGraphicsGetCurrentContext() else { return }
        context.translateBy(x: bounds.midX, y: bounds.midY)
        context.setLineCap(.round)
        let color = reading.aligned ? SCConstants.themeColor : UIColor.white
        context.setStrokeColor(color.cgColor)
        context.setLineWidth(2)
        func cross(at p: CGPoint) {
            context.move(to: CGPoint(x: p.x - 9, y: p.y))
            context.addLine(to: CGPoint(x: p.x + 9, y: p.y))
            context.move(to: CGPoint(x: p.x, y: p.y - 9))
            context.addLine(to: CGPoint(x: p.x, y: p.y + 9))
            context.strokePath()
        }
        if reading.overhead {
            context.strokeEllipse(in: CGRect(x: -15, y: -15, width: 30, height: 30))
            context.setStrokeColor(SCConstants.themeColor.cgColor)
            cross(at: reading.offset)
        } else {
            let radius = bounds.width * 0.32
            for sign: CGFloat in [-1, 1] {
                context.move(to: CGPoint(x: sign * radius, y: 0))
                context.addLine(to: CGPoint(x: sign * (radius + 15), y: 0))
            }
            context.strokePath()
            context.rotate(by: reading.roll)
            context.move(to: CGPoint(x: -radius + 4, y: 0))
            context.addLine(to: CGPoint(x: radius - 4, y: 0))
            context.strokePath()
        }
    }
}
