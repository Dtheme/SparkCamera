import CoreGraphics
import Foundation

/// A crop inside the captured frame. The anchor is the fraction of available
/// travel from the left and top edges, independent of preview resolution.
struct SCFraming: Equatable {
    var aspect: CGFloat?
    var anchor = CGPoint(x: 0.5, y: 0.5)

    func rect(in size: CGSize) -> CGRect {
        guard size.width.isFinite, size.height.isFinite, size.width >= 1, size.height >= 1 else { return .zero }
        guard let aspect, aspect.isFinite, aspect > 0 else { return CGRect(origin: .zero, size: size) }
        let width = max(1, min(size.width, (size.height * aspect).rounded()))
        let height = max(1, min(size.height, (size.width / aspect).rounded()))
        func offset(_ position: CGFloat, _ span: CGFloat) -> CGFloat {
            let unit = position.isFinite ? min(1, max(0, position)) : 0.5
            return (span * unit).rounded()
        }
        return CGRect(x: offset(anchor.x, size.width - width), y: offset(anchor.y, size.height - height),
                      width: width, height: height)
    }

    func preview(_ image: CGImage) -> CGImage {
        guard aspect != nil else { return image }
        return image.cropping(to: rect(in: CGSize(width: image.width, height: image.height))) ?? image
    }
}
