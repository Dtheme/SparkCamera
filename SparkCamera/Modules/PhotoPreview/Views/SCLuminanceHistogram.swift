import UIKit

/// A display-referred luma histogram sampled from the visible edit, including original comparison.
final class SCLuminanceHistogram: UIView {
    private var bins = [Int]()
    private let queue = OperationQueue()
    private var revision = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isUserInteractionEnabled = false
        isAccessibilityElement = true
        accessibilityLabel = "亮度直方图"
        isHidden = true
        contentMode = .redraw
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
    }

    required init?(coder: NSCoder) { fatalError() }
    deinit { queue.cancelAllOperations() }

    static func distribution(_ image: CGImage) -> [Int] {
        let scale = min(1, 192.0 / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        var bins = [Int](repeating: 0, count: 128)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else { return bins }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: w * h * 4, by: 4) where data[i + 3] > 0 {
            let luma = 54 * Int(data[i]) + 183 * Int(data[i + 1]) + 19 * Int(data[i + 2])
            bins[luma >> 9] += 1
        }
        return bins
    }

    func update(_ image: CGImage?) {
        queue.cancelAllOperations()
        revision += 1
        guard !isHidden, let image else { return }
        let token = revision
        queue.addOperation { [weak self] in
            let values = Self.distribution(image)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == token else { return }
                self.bins = values
                let total = max(1, values.reduce(0, +))
                let dark = values.prefix(16).reduce(0, +) * 100 / total
                let light = values.suffix(16).reduce(0, +) * 100 / total
                self.accessibilityValue = "暗部 \(dark)%，高光 \(light)%"
                self.setNeedsDisplay()
            }
        }
    }

    override func draw(_ rect: CGRect) {
        guard let peak = bins.max(), peak > 0 else { return }
        UIColor.black.withAlphaComponent(0.65).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: 9).fill()
        let plot = bounds.insetBy(dx: 8, dy: 7)
        let path = UIBezierPath()
        path.move(to: CGPoint(x: plot.minX, y: plot.maxY))
        for (index, count) in bins.enumerated() {
            let x = plot.minX + plot.width * CGFloat(index) / CGFloat(bins.count - 1)
            let y = plot.maxY - plot.height * CGFloat(count) / CGFloat(peak)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        path.close()
        UIColor.white.withAlphaComponent(0.9).setFill()
        path.fill()
        SCConstants.themeColor.withAlphaComponent(0.5).setFill()
        for tick in 1...3 {
            UIRectFill(CGRect(x: plot.minX + plot.width * CGFloat(tick) / 4, y: plot.minY,
                              width: 0.5, height: plot.height))
        }
    }
}
