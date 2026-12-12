import UIKit
import AVFoundation
import PhotosUI
import UniformTypeIdentifiers
import SwiftMessages

extension SCCameraVC {
    func connectCamera() {
        camera.onReady = { [weak self] caps in
            guard let self, self.visible else { return }
            let fallback = self.configuration.raw && !caps.raw
            if fallback && !self.showingRawFallback {
                SwiftMessages.showWarningMessage("当前镜头不支持 DNG，将保存 JPEG")
            }
            self.showingRawFallback = fallback
            self.capabilities = caps
            self.previewView.trackRotation(of: caps.activeDevice)
            self.configuration.zoom = caps.zoom
            self.lensSelector.update(stops: caps.stops, zoom: caps.zoom)
            self.message.isHidden = true
            self.ready = true
            self.refreshTools()
            self.stage.setNeedsLayout()
        }
        camera.onInterruption = { [weak self] in
            self?.unavailable("相机暂时被占用，点按重试") { [weak self] in self?.resume() }
        }
        camera.onError = { [weak self] error in
            guard let self, self.visible else { return }
            self.unavailable("\(error.localizedDescription)\n点按重试") { [weak self] in
                self?.configuration.front = false
                self?.resume()
            }
        }
    }

    @objc func resume() {
        guard visible, UIApplication.shared.applicationState == .active else { return }
        updateMotion()
        #if targetEnvironment(simulator)
        // A labelled, local sample enables the entire editor on a simulator. Never auto-save it.
        demo = true
        message.isHidden = true
        if previewView.sample.image == nil {
            do {
                let sample = try SCPhotoSource.sample()
                previewView.sample.image = UIImage(cgImage: try sample.preview(maxPixel: 1200))
            } catch { showProblem(error, title: "无法载入示例") }
        }
        ready = true
        refreshTools()
        stage.setNeedsLayout()
        #else
        switch AVCaptureDevice.authorizationStatus(for: .video) {
        case .notDetermined:
            message.isHidden = true
            AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in DispatchQueue.main.async { self?.resume() } }
        case .authorized:
            if previewView.previewLayer.session == nil { previewView.previewLayer.session = camera.session }
            message.isHidden = true
            if !ready { camera.start(configuration) }
        case .denied, .restricted:
            unavailable("相机访问未开启\n前往设置，或从左下方导入照片") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        @unknown default:
            unavailable("无法使用相机，点按重试") { [weak self] in self?.resume() }
        }
        #endif
    }

    @objc func pause() {
        cancelCountdown()
        ready = false
        motion.stopDeviceMotionUpdates()
        previewView.trackRotation(of: nil)
        dismissCompositionPicker()
        camera.stop()
    }

    private func unavailable(_ reason: String, retry: @escaping () -> Void) {
        cancelCountdown()
        ready = false
        retryAction = retry
        message.setTitle(reason, for: .normal)
        message.isHidden = false
    }

    func flipCamera() {
        guard ready, !busy else { return }
        if !configuration.front { backZoom = configuration.zoom }
        configuration.front.toggle()
        configuration.zoom = configuration.front ? 1 : backZoom
        ready = false
        camera.start(configuration)
        if !UIAccessibility.isReduceMotionEnabled {
            flipButton.transform = CGAffineTransform(rotationAngle: .pi)
            SCConstants.animate { self.flipButton.transform = .identity }
        }
    }

    func openSample(aspect: CGFloat? = nil) {
        do { presentEditor(try SCPhotoSource.sample(aspect: aspect)) }
        catch { showProblem(error, title: "无法打开示例照片") }
    }

    func importPhoto() {
        var options = PHPickerConfiguration()
        options.selectionLimit = 1
        options.filter = .images
        options.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: options)
        picker.delegate = self
        picker.modalPresentationStyle = .fullScreen
        present(picker, animated: true)
    }
}

extension SCCameraVC: PHPickerViewControllerDelegate {
    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        picker.dismiss(animated: true) { [weak self] in
            guard let self, let provider = results.first?.itemProvider else { return }
            self.busy = true
            provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, error in
                let result = Result { () throws -> SCPhotoSource in
                    guard let url else { throw error ?? SCError.error("无法读取所选的照片。") }
                    return try SCPhotoSource(data: Data(contentsOf: url, options: .mappedIfSafe))
                }
                DispatchQueue.main.async {
                    guard let self else { return }
                    self.busy = false
                    switch result {
                    case .success(let photo): self.presentEditor(photo)
                    case .failure(let error): self.showProblem(error, title: "导入失败")
                    }
                }
            }
        }
    }
}
