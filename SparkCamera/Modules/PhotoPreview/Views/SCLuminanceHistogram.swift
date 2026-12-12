import UIKit

/// Display-referred luma, including the original during comparison.
/// The warning overlay is analysis of a sampled preview, never part of the export.
final class SCLuminanceHistogram: UIControl {
    struct Reading {
        let bins: [Int]
        let mask: CGImage?

        func percent(_ range: Range<Int>) -> String {
            let amount = Double(bins[range].reduce(0, +)) * 100 / Double(max(1, bins.reduce(0, +)))
            if amount > 0 && amount < 0.1 { return "<0.1%" }
            return String(format: "%.1f%%", amount)
        }
    }

    private var reading: Reading?
    private let queue = OperationQueue()
    private var revision = 0
    var onMask: ((CGImage?) -> Void)?

    override init(frame: CGRect) {
        super.init(frame: frame)
        isOpaque = false
        isAccessibilityElement = true
        accessibilityLabel = "亮度直方图"
        accessibilityTraits = .button
        isHidden = true
        contentMode = .redraw
        queue.maxConcurrentOperationCount = 1
        queue.qualityOfService = .userInitiated
    }

    required init?(coder: NSCoder) { fatalError() }
    deinit { queue.cancelAllOperations() }

    static func distribution(_ image: CGImage) -> [Int] { sample(image, marking: false).bins }

    static func analyze(_ image: CGImage, marking: Bool) -> Reading {
        // The plot and its percentages must not change when enabling the finer overlay.
        Reading(bins: distribution(image), mask: marking ? sample(image, marking: true).mask : nil)
    }

    private static func sample(_ image: CGImage, marking: Bool) -> Reading {
        // Reuse the RGBA buffer in place. Neither pass allocates a full-size second image.
        let scale = min(1, (marking ? 512.0 : 192.0) / Double(max(image.width, image.height)))
        let w = max(1, Int(Double(image.width) * scale))
        let h = max(1, Int(Double(image.height) * scale))
        var bins = [Int](repeating: 0, count: 128)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8,
                bytesPerRow: w * 4, space: space,
                bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.premultipliedLast.rawValue),
              let data = context.data?.assumingMemoryBound(to: UInt8.self) else {
            return Reading(bins: bins, mask: nil)
        }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: w, height: h))
        for i in stride(from: 0, to: w * h * 4, by: 4) where data[i + 3] > 0 {
            let luma = 54 * Int(data[i]) + 183 * Int(data[i + 1]) + 19 * Int(data[i + 2])
            let bin = min(127, (luma * 255 / Int(data[i + 3])) >> 9)
            guard marking else { bins[bin] += 1; continue }
            if bin < 2 {
                data[i] = 22; data[i + 1] = 110; data[i + 2] = 212; data[i + 3] = 212
            } else if bin >= 126 {
                data[i] = 212; data[i + 1] = 38; data[i + 2] = 34; data[i + 3] = 212
            } else {
                data[i] = 0; data[i + 1] = 0; data[i + 2] = 0; data[i + 3] = 0
            }
        }
        return Reading(bins: bins, mask: marking ? context.makeImage() : nil)
    }

    func update(_ image: CGImage?) {
        queue.cancelAllOperations()
        revision += 1
        if isHidden { isSelected = false }
        if !isSelected || image == nil { onMask?(nil) }
        accessibilityTraits = isSelected ? [.button, .selected] : .button
        accessibilityHint = isSelected ? "轻点关闭明暗标记" : "轻点标记接近纯黑和纯白的区域"
        guard !isHidden, let image else { reading = nil; return }
        let token = revision
        let marking = isSelected
        queue.addOperation { [weak self] in
            let result = Self.analyze(image, marking: marking)
            DispatchQueue.main.async { [weak self] in
                guard let self, self.revision == token else { return }
                self.reading = result
                self.onMask?(result.mask)
                self.accessibilityValue = "接近纯黑 \(result.percent(0..<2))，接近纯白 \(result.percent(126..<128))"
                self.setNeedsDisplay()
            }
        }
    }

    override func draw(_ rect: CGRect) {
        guard let reading, let peak = reading.bins.max(), peak > 0 else { return }
        UIColor.black.withAlphaComponent(0.74).setFill()
        UIBezierPath(roundedRect: bounds, cornerRadius: 9).fill()
        let labels = bounds.width >= 102 && bounds.height >= 42
        let plot = bounds.insetBy(dx: 8, dy: 7).inset(by: UIEdgeInsets(top: labels ? 15 : 0, left: 0, bottom: 0, right: 0))
        guard !plot.isEmpty else { return }
        let path = UIBezierPath()
        path.move(to: CGPoint(x: plot.minX, y: plot.maxY))
        for (index, count) in reading.bins.enumerated() {
            let x = plot.minX + plot.width * CGFloat(index) / CGFloat(reading.bins.count - 1)
            let y = plot.maxY - plot.height * CGFloat(count) / CGFloat(peak)
            path.addLine(to: CGPoint(x: x, y: y))
        }
        path.addLine(to: CGPoint(x: plot.maxX, y: plot.maxY))
        path.close()
        UIColor.white.withAlphaComponent(0.9).setFill()
        path.fill()
        UIColor.white.withAlphaComponent(0.42).setFill()
        for tick in 1...3 {
            UIRectFill(CGRect(x: plot.minX + plot.width * CGFloat(tick) / 4, y: plot.minY,
                              width: 0.5, height: plot.height))
        }
        if labels {
            let font = UIFont.monospacedDigitSystemFont(ofSize: 10, weight: .semibold)
            for high in [false, true] {
                let color = high ? UIColor(red: 1, green: 0.49, blue: 0.47, alpha: 1) : .systemCyan
                let text = (high ? "▲ " : "▼ ") + reading.percent(high ? 126..<128 : 0..<2)
                let attributes: [NSAttributedString.Key: Any] = [.font: font, .foregroundColor: color]
                let x = high ? plot.maxX - text.size(withAttributes: attributes).width : plot.minX
                text.draw(at: CGPoint(x: x, y: 5), withAttributes: attributes)
            }
        }
        if isSelected {
            SCConstants.themeColor.setStroke()
            UIBezierPath(roundedRect: bounds.insetBy(dx: 0.5, dy: 0.5), cornerRadius: 9).stroke()
        }
    }
}
