import UIKit

/// Geometry is local to the window, including during interactive resize and display changes.
struct SCStageLayout {
    let canvas: CGRect
    let controls: CGRect
    let sideBySide: Bool

    init(safeArea: CGRect, division: CGRect? = nil, occlusions: [CGRect] = [], controlsHeight: CGFloat) {
        var safe = safeArea
        // Keep tappable content clear of a side camera even when the normal safe area extends behind it.
        for obstacle in occlusions {
            let hit = safe.intersection(obstacle)
            guard !hit.isNull, !hit.isEmpty else { continue }
            let choices = [
                CGRect(x: safe.minX, y: safe.minY, width: hit.minX - safe.minX, height: safe.height),
                CGRect(x: hit.maxX, y: safe.minY, width: safe.maxX - hit.maxX, height: safe.height),
                CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: hit.minY - safe.minY),
                CGRect(x: safe.minX, y: hit.maxY, width: safe.width, height: safe.maxY - hit.maxY)
            ]
            if let best = choices.max(by: { $0.width * $0.height < $1.width * $1.height }) { safe = best }
        }

        if let fold = division?.intersection(safe), !fold.isNull {
            if fold.height > fold.width, fold.minX - safe.minX >= 200, safe.maxX - fold.maxX >= 218 {
                canvas = CGRect(x: safe.minX, y: safe.minY, width: fold.minX - safe.minX, height: safe.height)
                controls = CGRect(x: fold.maxX, y: safe.minY, width: safe.maxX - fold.maxX, height: safe.height)
                sideBySide = true
                return
            }
            if fold.width > fold.height, fold.minY - safe.minY >= 150, safe.maxY - fold.maxY >= controlsHeight {
                canvas = CGRect(x: safe.minX, y: safe.minY, width: safe.width, height: fold.minY - safe.minY)
                controls = CGRect(x: safe.minX, y: fold.maxY, width: safe.width, height: safe.maxY - fold.maxY)
                sideBySide = false
                return
            }
        }
        sideBySide = safe.width >= 550 && safe.width > safe.height * 1.12
        if sideBySide {
            let width = min(360, max(222, safe.width * 0.32))
            (controls, canvas) = safe.divided(atDistance: width, from: .maxXEdge)
        } else {
            (controls, canvas) = safe.divided(atDistance: min(controlsHeight, max(0, safe.height - 120)), from: .maxYEdge)
        }
    }

    static func fit(_ aspect: CGFloat, in rect: CGRect) -> CGRect {
        guard aspect > 0, !rect.isEmpty else { return .zero }
        let w = min(rect.width, rect.height * aspect)
        let h = w / aspect
        return CGRect(x: rect.midX - w / 2, y: rect.midY - h / 2, width: w, height: h)
    }
}

final class SCStageView: UIView {
    let canvas = UIView()
    let controls = UIView()
    var controlsHeight: CGFloat = 174
    private(set) var isWide = false
    var layoutContent: (() -> Void)?
    private var partiallyOpen = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        backgroundColor = SCConstants.background
        overrideUserInterfaceStyle = .dark
        addSubview(canvas)
        addSubview(controls)
        if #available(iOS 27.1, *) {
            addInteraction(UIHingeInteraction { [weak self] _, update in
                let partial = update.hinge?.status == .partiallyOpen
                guard let self, self.partiallyOpen != partial else { return }
                self.partiallyOpen = partial
                self.setNeedsLayout()
            })
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        var fold: CGRect?
        var obstacles: [CGRect] = []
        if #available(iOS 27.1, *) {
            // Prefer the system's actual division over an assumed center line.
            fold = reservedRegions(kind: .division, options: partiallyOpen ? [.includeInactive] : [])
                .first(where: { $0.frame.intersects(bounds) })?.frame
            obstacles = reservedRegions(kind: .occlusion).map(\.frame)
        }
        let layout = SCStageLayout(safeArea: safeAreaLayoutGuide.layoutFrame, division: fold,
                                   occlusions: obstacles, controlsHeight: controlsHeight)
        canvas.frame = layout.canvas
        controls.frame = layout.controls
        isWide = layout.sideBySide
        layoutContent?()
    }
}

extension UIButton {
    static func icon(_ symbol: String, _ title: String, size: CGFloat = 19) -> UIButton {
        let button = UIButton(type: .system)
        button.setImage(UIImage(systemName: symbol, withConfiguration: UIImage.SymbolConfiguration(pointSize: size, weight: .medium)), for: .normal)
        button.tintColor = .white
        button.accessibilityLabel = title
        button.accessibilityIdentifier = title
        return button
    }
}

extension UIControl {
    func onPress(_ handler: @escaping () -> Void) {
        addAction(UIAction { _ in handler() }, for: .touchUpInside)
    }
}

extension UIViewController {
    func showProblem(_ error: Error, title: String) {
        let alert = UIAlertController(title: title, message: error.localizedDescription, preferredStyle: .alert)
        if case SCError.photoAccess = error {
            alert.addAction(UIAlertAction(title: "前往设置", style: .default) { _ in
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            })
        }
        alert.addAction(UIAlertAction(title: "好", style: .cancel))
        present(alert, animated: true)
    }
}
