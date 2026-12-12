import UIKit
import AVFoundation

public enum SCFocusMode: Int { case auto, continuous, locked, manual }

final class SCPreviewView: UIView {
    override class var layerClass: AnyClass { AVCaptureVideoPreviewLayer.self }
    var previewLayer: AVCaptureVideoPreviewLayer { layer as! AVCaptureVideoPreviewLayer }
    let sample = UIImageView()
    let guide = SCCompositionGuideView()
    let level = SCHorizontalIndicatorView()
    let focus = SCFocusBoxView(frame: CGRect(x: 0, y: 0, width: 70, height: 70))
    private var hideFocus: DispatchWorkItem?
    private let curtain = UIView()
    private var rotationObservation: NSKeyValueObservation?
    private var captureRotation: (() -> CGFloat)?
    var captureAngle: CGFloat? { captureRotation?() }
    var onRotation: (() -> Void)?

    /// Keep the preview aligned with its layer and the captured file aligned with gravity.
    /// These angles can differ when the UI is rotation-locked or the display changes.
    func trackRotation(of device: AVCaptureDevice?) {
        rotationObservation = nil
        captureRotation = nil
        guard #available(iOS 17, *), let device else { return }
        let rotation = AVCaptureDevice.RotationCoordinator(device: device, previewLayer: previewLayer)
        captureRotation = { rotation.videoRotationAngleForHorizonLevelCapture }
        rotationObservation = rotation.observe(\.videoRotationAngleForHorizonLevelPreview,
                                               options: [.initial, .new]) { [weak self] rotation, _ in
            let angle = rotation.videoRotationAngleForHorizonLevelPreview
            guard let connection = self?.previewLayer.connection,
                  connection.isVideoRotationAngleSupported(angle) else { return }
            connection.videoRotationAngle = angle
            self?.onRotation?()
        }
    }

    func updateOrientation(_ orientation: AVCaptureVideoOrientation) {
        guard rotationObservation == nil, let connection = previewLayer.connection,
              connection.isVideoOrientationSupported, connection.videoOrientation != orientation else { return }
        connection.videoOrientation = orientation
    }

    override init(frame: CGRect) {
        super.init(frame: frame)
        clipsToBounds = true
        layer.cornerRadius = 14
        layer.cornerCurve = .continuous
        backgroundColor = SCConstants.panel
        previewLayer.videoGravity = .resizeAspectFill
        sample.contentMode = .scaleAspectFill
        sample.clipsToBounds = true
        curtain.backgroundColor = .black
        curtain.alpha = 0
        level.isHidden = true
        [sample, guide, level, focus, curtain].forEach {
            $0.isUserInteractionEnabled = false
            addSubview($0)
        }
    }
    required init?(coder: NSCoder) { fatalError() }

    override func layoutSubviews() {
        super.layoutSubviews()
        sample.frame = bounds
        guide.frame = bounds
        curtain.frame = bounds
        level.bounds = CGRect(x: 0, y: 0, width: min(190, bounds.width * 0.66), height: 92)
        level.center = CGPoint(x: bounds.midX, y: bounds.midY)
    }

    func clearFocus() {
        hideFocus?.cancel()
        focus.fade()
    }

    func indicateFocus(at point: CGPoint, held: Bool = false, animated: Bool = true) {
        hideFocus?.cancel()
        let side = max(0, min(70, min(bounds.width, bounds.height) - 4))
        focus.bounds.size = CGSize(width: side, height: side)
        let inset = side / 2 + 2
        focus.center = CGPoint(x: min(bounds.width - inset, max(inset, point.x)),
                               y: min(bounds.height - inset, max(inset, point.y)))
        focus.show(animated: animated)
        guard !held else { return }
        let work = DispatchWorkItem { [weak self] in self?.focus.fade() }
        hideFocus = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.9, execute: work)
    }

    func shutterFeedback() {
        guard !UIAccessibility.isReduceMotionEnabled else { return }
        curtain.alpha = 0.72
        UIView.animate(withDuration: 0.14) { self.curtain.alpha = 0 }
    }
}
