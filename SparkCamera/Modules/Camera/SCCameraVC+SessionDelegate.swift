import UIKit
import AVFoundation

extension SCCameraVC {
    func connectCamera() {
        importer.onLoading = { [weak self] loading in
            guard let self else { return }
            self.busy = loading
            self.message.isHidden = !loading
            self.retryAction = nil
            if loading {
                self.message.setTitle("正在载入照片\n轻点取消", for: .normal)
                self.retryAction = { [weak self] in self?.importer.cancel(); self?.resume() }
            }
            self.stage.setNeedsLayout()
        }
        importer.onResult = { [weak self] result in
            switch result {
            case .success(let photo): self?.presentEditor(photo)
            case .failure(let error):
                self?.resume()
                self?.deliverProblem(error, title: "导入失败")
            }
        }
        camera.onReady = { [weak self] caps in
            guard let self, self.visible, UIApplication.shared.applicationState == .active, !self.importer.loading else { return }
            let fallback = self.configuration.raw && !caps.raw
            if fallback && !self.showingRawFallback {
                self.notify("当前镜头不支持 DNG，将保存 JPEG")
            }
            self.showingRawFallback = fallback
            self.capabilities = caps
            self.previewView.trackRotation(of: caps.activeDevice)
            self.configuration.zoom = caps.zoom
            self.lensSelector.update(stops: caps.stops, zoom: caps.zoom)
            self.message.isHidden = true
            self.retryAction = nil
            self.ready = true
            self.updateMotion()
            self.refreshTools()
            self.stage.setNeedsLayout()
        }
        camera.onInterruption = { [weak self] in
            guard let self, self.visible, !self.importer.loading else { return }
            self.unavailable("相机暂时被占用，点按重试") { [weak self] in self?.resume() }
        }
        camera.onError = { [weak self] error in
            guard let self, self.visible, !self.importer.loading else { return }
            self.unavailable("\(error.localizedDescription)\n点按重试") { [weak self] in
                self?.configuration.front = false
                self?.resume()
            }
        }
    }

    @objc func resume() {
        guard visible, UIApplication.shared.applicationState == .active else { return }
        guard !deliverPending(), !importer.loading, !busy, !requestingCamera else { return }
        let access = AVCaptureDevice.authorizationStatus(for: .video)
        if (access == .notDetermined || access == .authorized) && AVCaptureDevice.default(for: .video) == nil {
            unavailable("此设备暂时无法使用相机\n点按重试，或使用相册按钮导入照片") { [weak self] in self?.resume() }
            return
        }
        switch access {
        case .notDetermined:
            message.isHidden = true
            requestingCamera = true
            AVCaptureDevice.requestAccess(for: .video) { [weak self] _ in
                DispatchQueue.main.async {
                    self?.requestingCamera = false
                    self?.resume()
                }
            }
        case .authorized:
            if previewView.previewLayer.session == nil { previewView.previewLayer.session = camera.session }
            message.isHidden = true
            if !ready { camera.start(configuration) }
        case .restricted:
            unavailable("此设备限制了相机访问\n点按导入照片") { [weak self] in self?.importPhoto() }
        case .denied:
            unavailable("相机访问未开启\n点按前往设置，或使用相册按钮导入照片") {
                if let url = URL(string: UIApplication.openSettingsURLString) { UIApplication.shared.open(url) }
            }
        @unknown default:
            unavailable("无法使用相机，点按重试") { [weak self] in self?.resume() }
        }
    }

    @objc func pause() {
        suspendPreview()
        camera.stop()
    }

    private func suspendPreview() {
        cancelCountdown()
        ready = false
        updateMotion()
        toolBar.showSlider(false)
        previewView.trackRotation(of: nil)
        dismissCompositionPicker()
    }

    private func unavailable(_ reason: String, retry: @escaping () -> Void) {
        // Release sensors and overlays without cancelling AVFoundation's pending recovery.
        suspendPreview()
        retryAction = retry
        message.setTitle(reason, for: .normal)
        message.isHidden = false
        stage.setNeedsLayout()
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

    func importPhoto() {
        guard !busy else { return }
        cancelCountdown()
        importer.present(from: self)
    }
}
