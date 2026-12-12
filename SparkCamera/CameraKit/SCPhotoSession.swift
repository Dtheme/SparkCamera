import AVFoundation
import UIKit

/// Read Realm once on the main thread. Neither the session queue nor a capture delegate touches it.
struct SCCameraConfiguration {
    var front = false
    var mirrorFront = true
    var maximizeResolution = false
    var zoom: CGFloat = 1
    var raw = false
    var exposure: Float = 0
    var iso: Float = 0
    var shutter: Float = 0
    var whiteBalance: SCWhiteBalanceState = .auto

    var manual: Bool { iso > 0 || shutter > 0 }

    /// Bayer RAW cannot be combined with digital zoom. Snap to the nearest optical stop
    /// in logarithmic space, so the midpoint between 1x and 4x is 2x.
    func opticalStop(in stops: [CGFloat]) -> CGFloat? {
        guard zoom > 0, zoom.isFinite else { return nil }
        let available = stops.filter { $0 > 0 && $0.isFinite }
        if raw { return available.min { abs(log($0 / zoom)) < abs(log($1 / zoom)) } }
        return available.last(where: { $0 <= zoom + 0.001 }) ?? available.first
    }
}

/// Direct JPEG capture only. Bayer RAW controls its own dimensions, and the
/// 5712 × 4284 mode requires a deferred Photos proxy that cannot be edited here.
struct SCPhotoResolution {
    let standard: CMVideoDimensions
    let maximum: CMVideoDimensions

    init?(supported: [CMVideoDimensions], raw: Bool) {
        guard !raw else { return nil }
        let direct = supported.filter {
            $0.width > 0 && $0.height > 0 &&
                !(max($0.width, $0.height) == 5712 && min($0.width, $0.height) == 4284)
        }
        func pixels(_ size: CMVideoDimensions) -> Int64 { Int64(size.width) * Int64(size.height) }
        guard let first = direct.min(by: { pixels($0) < pixels($1) }),
              let last = direct.max(by: { pixels($0) < pixels($1) }),
              pixels(last) > pixels(first), first.width <= last.width, first.height <= last.height else { return nil }
        standard = first
        maximum = last
    }

    func supportsMaximum(limit: CMVideoDimensions) -> Bool {
        maximum.width <= limit.width && maximum.height <= limit.height
    }

    func request(maximize: Bool, limit: CMVideoDimensions) -> CMVideoDimensions? {
        if maximize && supportsMaximum(limit: limit) { return maximum }
        guard standard.width <= limit.width, standard.height <= limit.height else { return nil }
        return standard
    }
}

struct SCCameraCapabilities {
    var activeDevice: AVCaptureDevice?
    var resolution: SCPhotoResolution?
    var stops: [CGFloat] = [1]
    var zoom: CGFloat = 1
    var flash = false
    var raw = false
    var manual = false
    var exposureAvailable = false
    var whiteBalance = false
    var hasAlternateCamera = false
    var exposure: ClosedRange<Float> = -2...2
    var iso: ClosedRange<Float> = 0...0
    var duration: ClosedRange<Float> = 0...0
}

final class SCPhotoSession {
    let session = AVCaptureSession()
    private let queue = DispatchQueue(label: "camera.capture", qos: .userInitiated)
    private let output = AVCapturePhotoOutput()
    private var input: AVCaptureDeviceInput?
    private var capture: SCCaptureRequest?
    private var wantsRunning = false
    private var pendingStart: SCCameraConfiguration?
    private var lastResetRecovery: TimeInterval?
    private var observers: [NSObjectProtocol] = []
    private var config = SCCameraConfiguration()
    private var zoomBase: CGFloat = 1
    private var stops: [CGFloat] = [1]
    private var hasAlternateCamera = false
    private var cameras: [Bool: LensGroup] = [:]
    var onReady: ((SCCameraCapabilities) -> Void)?
    var onError: ((Error) -> Void)?
    var onInterruption: (() -> Void)?

    /// The physical wide camera is 1×. A virtual camera's hardware 1× may be ultra-wide.
    private struct LensGroup {
        struct Lens {
            let device: AVCaptureDevice
            let nativeZoom: CGFloat
        }
        let preferred: Lens
        let physical: [Lens]

        init(front: Bool) throws {
            let types: [AVCaptureDevice.DeviceType] = front
                ? [.builtInWideAngleCamera, .builtInTrueDepthCamera]
                : [.builtInTripleCamera, .builtInDualWideCamera, .builtInDualCamera, .builtInWideAngleCamera]
            guard let device = types.lazy.compactMap({
                AVCaptureDevice.default($0, for: .video, position: front ? .front : .back)
            }).first else { throw SCError.captureDeviceNotFound }
            let parts = device.constituentDevices
            let factors: [CGFloat] = [1] + device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
            if parts.count > 1, factors.count == parts.count,
               let wide = parts.firstIndex(where: { $0.deviceType == .builtInWideAngleCamera }) {
                let base = factors[wide]
                preferred = Lens(device: device, nativeZoom: 1 / base)
                physical = zip(parts, factors).map { Lens(device: $0.0, nativeZoom: $0.1 / base) }
            } else {
                preferred = Lens(device: device, nativeZoom: 1)
                let devices = AVCaptureDevice.DiscoverySession(
                    deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
                    mediaType: .video, position: device.position).devices
                let wide = tan(CGFloat(device.activeFormat.videoFieldOfView) * .pi / 360)
                let lenses = devices.map { lens -> Lens in
                    let tanHalf = tan(CGFloat(lens.activeFormat.videoFieldOfView) * .pi / 360)
                    let ratio = tanHalf > 0 ? (wide / tanHalf * 10).rounded() / 10 : 1
                    return Lens(device: lens, nativeZoom: max(0.1, ratio))
                }
                physical = lenses.isEmpty ? [preferred] : lenses.sorted { $0.nativeZoom < $1.nativeZoom }
            }
        }

        func lens(for settings: SCCameraConfiguration) -> Lens {
            if preferred.device.isVirtualDevice && !settings.raw && !settings.manual { return preferred }
            let valid = physical.filter { !settings.manual || $0.device.isExposureModeSupported(.custom) }
            let stop = settings.opticalStop(in: valid.map(\.nativeZoom))
            return valid.first(where: { $0.nativeZoom == stop }) ?? preferred
        }
    }

    init() {
        observe(.AVCaptureSessionWasInterrupted) { camera, _ in
            guard camera.wantsRunning else { return }
            camera.markInterrupted()
        }
        observe(.AVCaptureSessionInterruptionEnded) { camera, _ in camera.startIfPossible() }
        observe(.AVCaptureSessionRuntimeError) { camera, note in
            guard camera.wantsRunning, let error = note.userInfo?[AVCaptureSessionErrorKey] as? AVError else { return }
            guard error.code == .mediaServicesWereReset else { camera.fail(error); return }
            // A failed restart can emit another runtime error. Leave repeated failures to manual retry.
            let now = ProcessInfo.processInfo.systemUptime
            if let last = camera.lastResetRecovery, now - last < 5 { camera.fail(error); return }
            camera.lastResetRecovery = now
            camera.markInterrupted()
            camera.startIfPossible()
        }
    }

    private func observe(_ name: Notification.Name, handler: @escaping (SCPhotoSession, Notification) -> Void) {
        observers.append(NotificationCenter.default.addObserver(forName: name, object: session, queue: nil) { [weak self] note in
            self?.queue.async { [weak self] in
                if let self { handler(self, note) }
            }
        })
    }

    deinit {
        observers.forEach(NotificationCenter.default.removeObserver)
        queue.async { [session] in if session.isRunning { session.stopRunning() } }
    }

    func start(_ settings: SCCameraConfiguration) {
        queue.async { [weak self] in
            guard let self else { return }
            self.wantsRunning = true
            self.pendingStart = settings
            self.lastResetRecovery = nil
            if self.session.isInterrupted { self.markInterrupted() }
            else { self.startIfPossible() }
        }
    }

    func stop() {
        queue.async { [weak self] in self?.stopOnQueue() }
    }

    private func stopOnQueue() {
        wantsRunning = false
        pendingStart = nil
        if session.isRunning || session.isInterrupted { session.stopRunning() }
    }

    private func markInterrupted() {
        if pendingStart == nil { pendingStart = config }
        DispatchQueue.main.async { [weak self] in self?.onInterruption?() }
    }

    /// Reapply settings even when AVFoundation resumed the stream itself. The UI has
    /// cleared temporary focus and metering locks. Never reconfigure during a RAW capture.
    private func startIfPossible() {
        guard wantsRunning, let settings = pendingStart, capture == nil, !session.isInterrupted else { return }
        do {
            try configure(settings)
            if !session.isRunning { session.startRunning() }
            if session.isInterrupted { markInterrupted(); return }
            guard session.isRunning else { throw SCError.error("无法启动相机，请稍后再试。") }
            pendingStart = nil
            try publishCapabilities()
        } catch { fail(error) }
    }

    private func fail(_ error: Error) {
        stopOnQueue()
        DispatchQueue.main.async { [weak self] in self?.onError?(error) }
    }

    private func configure(_ settings: SCCameraConfiguration) throws {
        let group: LensGroup
        if let cached = cameras[settings.front] { group = cached }
        else {
            group = try LensGroup(front: settings.front)
            cameras[settings.front] = group
            hasAlternateCamera = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video,
                                                          position: settings.front ? .back : .front) != nil
        }
        let lens = group.lens(for: settings)
        let device = lens.device
        let previous = input.flatMap { session.inputs.contains($0) ? $0 : nil }
        if previous?.device.uniqueID != device.uniqueID || output.connection(with: .video) == nil {
            let next = try AVCaptureDeviceInput(device: device)
            session.beginConfiguration()
            defer {
                // If rollback also fails, keep input nil so retry reinstalls the device.
                if input == nil, let previous, session.canAddInput(previous) {
                    session.addInput(previous)
                    input = previous
                }
                session.commitConfiguration()
            }
            input = nil
            if let previous { session.removeInput(previous) }
            guard session.canAddInput(next) else { throw SCError.captureDeviceNotFound }
            session.addInput(next)
            if !session.outputs.contains(output) {
                guard session.canAddOutput(output) else {
                    session.removeInput(next)
                    throw SCError.error("相机无法输出照片。")
                }
                session.addOutput(output)
            }
            if session.canSetSessionPreset(.photo) { session.sessionPreset = .photo }
            output.maxPhotoQualityPrioritization = .quality
            if #unavailable(iOS 16) { output.isHighResolutionCaptureEnabled = true }
            input = next
        }
        // Raising the output ceiling rebuilds the capture pipeline. Do this only on
        // demand, then serve subsequent standard captures with a per-shot limit.
        if #available(iOS 16, *), settings.maximizeResolution,
           let sizes = photoResolution(for: device, raw: settings.raw),
           !sizes.supportsMaximum(limit: output.maxPhotoDimensions) {
            output.maxPhotoDimensions = sizes.maximum
        }
        let compatible = group.physical.filter { !settings.manual || $0.device.isExposureModeSupported(.custom) }
        stops = (compatible.isEmpty ? group.physical : compatible).map(\.nativeZoom)
        zoomBase = lens.nativeZoom
        config = settings
        try applyDeviceSettings(device)
    }

    private func applyDeviceSettings(_ device: AVCaptureDevice) throws {
        try device.lockForConfiguration()
        defer { device.unlockForConfiguration() }
        config.zoom = applyZoom(config.zoom, device: device, ramp: false)
        if device.isFocusModeSupported(.continuousAutoFocus) {
            if device.isFocusPointOfInterestSupported { device.focusPointOfInterest = CGPoint(x: 0.5, y: 0.5) }
            device.focusMode = .continuousAutoFocus
        }
        if config.whiteBalance == .auto {
            if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                device.whiteBalanceMode = .continuousAutoWhiteBalance
            }
        } else if device.isWhiteBalanceModeSupported(.locked) {
            let values = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                temperature: config.whiteBalance.temperature, tint: config.whiteBalance.tint)
            var gains = device.deviceWhiteBalanceGains(for: values)
            func clamp(_ n: Float) -> Float { min(device.maxWhiteBalanceGain, max(1, n)) }
            gains.redGain = clamp(gains.redGain)
            gains.greenGain = clamp(gains.greenGain)
            gains.blueGain = clamp(gains.blueGain)
            device.setWhiteBalanceModeLocked(with: gains)
        }
        if config.manual && device.isExposureModeSupported(.custom) {
            let format = device.activeFormat
            // Lock the unspecified parameter at the instant the device applies the command.
            // The current-value sentinels must never be clamped to the format's minimum.
            let duration: CMTime
            if config.shutter > 0 {
                let requested = CMTimeMakeWithSeconds(Double(config.shutter), preferredTimescale: 1_000_000)
                duration = min(max(requested, format.minExposureDuration), format.maxExposureDuration)
            } else { duration = AVCaptureDevice.currentExposureDuration }
            let iso = config.iso > 0 ? min(max(config.iso, format.minISO), format.maxISO) : AVCaptureDevice.currentISO
            if #available(iOS 27, *),
               !format.supportsExposureModeCustom(lensAperture: AVCaptureDevice.currentLensAperture,
                                                 duration: duration, iso: iso) {
                throw SCError.error("镜头不支持这组曝光参数，请在拍摄选项中恢复自动测光。")
            }
            device.setExposureModeCustom(duration: duration, iso: iso)
        } else if device.isExposureModeSupported(.continuousAutoExposure) {
            if device.isExposurePointOfInterestSupported { device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5) }
            device.exposureMode = .continuousAutoExposure
            device.setExposureTargetBias(min(max(config.exposure, device.minExposureTargetBias), device.maxExposureTargetBias))
        }
    }

    @available(iOS 16, *)
    private func photoResolution(for device: AVCaptureDevice, raw: Bool) -> SCPhotoResolution? {
        guard output.availablePhotoCodecTypes.contains(.jpeg) else { return nil }
        return SCPhotoResolution(supported: device.activeFormat.supportedMaxPhotoDimensions, raw: raw)
    }

    private func publishCapabilities() throws {
        guard let input, session.inputs.contains(input), output.connection(with: .video) != nil else {
            throw SCError.error("相机连接不可用，请重试。")
        }
        let device = input.device
        let format = device.activeFormat
        var caps = SCCameraCapabilities()
        caps.activeDevice = device
        if #available(iOS 16, *) { caps.resolution = photoResolution(for: device, raw: config.raw) }
        caps.stops = stops
        caps.zoom = config.zoom
        caps.flash = device.hasFlash && device.isFlashAvailable && output.supportedFlashModes.contains(.on)
        caps.raw = !output.availableRawPhotoPixelFormatTypes.isEmpty && device.minAvailableVideoZoomFactor <= 1
        caps.manual = device.isExposureModeSupported(.custom) ||
            cameras[config.front]?.physical.contains(where: { $0.device.isExposureModeSupported(.custom) }) == true
        caps.exposureAvailable = device.isExposureModeSupported(.continuousAutoExposure) && !(config.manual && caps.manual)
        caps.whiteBalance = device.isWhiteBalanceModeSupported(.locked)
        caps.hasAlternateCamera = hasAlternateCamera
        caps.exposure = device.minExposureTargetBias...device.maxExposureTargetBias
        if format.minISO.isFinite, format.maxISO.isFinite, format.minISO < format.maxISO {
            caps.iso = format.minISO...format.maxISO
        }
        let shortest = Float(format.minExposureDuration.seconds)
        let longest = Float(format.maxExposureDuration.seconds)
        if shortest.isFinite, longest.isFinite, shortest < longest {
            caps.duration = shortest...longest
        }
        let snapshot = caps
        DispatchQueue.main.async { [weak self] in self?.onReady?(snapshot) }
    }

    /// Called with the device lock held. Limit digital zoom to a useful range.
    private func applyZoom(_ value: CGFloat, device: AVCaptureDevice, ramp: Bool) -> CGFloat {
        let maximum = min(device.maxAvailableVideoZoomFactor, (stops.last ?? 1) * 4 / zoomBase)
        let nativeOnly = config.raw && !output.availableRawPhotoPixelFormatTypes.isEmpty
        let hardware = max(device.minAvailableVideoZoomFactor, min(maximum, nativeOnly ? 1 : value / zoomBase))
        if ramp && !nativeOnly { device.ramp(toVideoZoomFactor: hardware, withRate: 10) }
        else {
            if device.isRampingVideoZoom { device.cancelVideoZoomRamp() }
            device.videoZoomFactor = hardware
        }
        return hardware * zoomBase
    }

    private var canOperate: Bool {
        wantsRunning && pendingStart == nil && !session.isInterrupted && capture == nil
    }

    func zoom(_ value: CGFloat, final: Bool, completion: @escaping (CGFloat) -> Void) {
        queue.async { [weak self] in
            guard let self, self.canOperate, let device = self.input?.device else { return }
            if self.config.raw && !final && !self.output.availableRawPhotoPixelFormatTypes.isEmpty { return }
            do {
                var next = self.config
                next.zoom = value
                if final, self.cameras[next.front]?.lens(for: next).device.uniqueID != device.uniqueID {
                    try self.configure(next)
                    try self.publishCapabilities()
                } else {
                    try device.lockForConfiguration()
                    self.config.zoom = self.applyZoom(value, device: device, ramp: final)
                    device.unlockForConfiguration()
                }
                let applied = self.config.zoom
                DispatchQueue.main.async { completion(applied) }
            } catch { self.fail(error) }
        }
    }

    func setExposure(_ value: Float) {
        queue.async { [weak self] in
            guard let self, self.canOperate, let device = self.input?.device, device.exposureMode != .custom else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                self.config.exposure = min(max(value, device.minExposureTargetBias), device.maxExposureTargetBias)
                device.setExposureTargetBias(self.config.exposure)
            } catch { self.fail(error) }
        }
    }

    /// One-shot modes meter at the tapped point before locking. Locking immediately would
    /// freeze the previous subject's focus and exposure. Never override manual exposure.
    func focus(at point: CGPoint, hold: Bool = false, completion: ((String?) -> Void)? = nil) {
        queue.async { [weak self] in
            guard let self, self.canOperate, let device = self.input?.device else { return }
            do {
                try device.lockForConfiguration()
                defer { device.unlockForConfiguration() }
                let focusMode: AVCaptureDevice.FocusMode = hold ? .autoFocus : .continuousAutoFocus
                let exposureMode: AVCaptureDevice.ExposureMode = hold ? .autoExpose : .continuousAutoExposure
                let canFocus = device.isFocusPointOfInterestSupported && device.isFocusModeSupported(focusMode)
                let canMeter = device.exposureMode != .custom && device.isExposurePointOfInterestSupported &&
                    device.isExposureModeSupported(exposureMode)
                if canFocus {
                    device.focusPointOfInterest = point
                    device.focusMode = focusMode
                }
                if canMeter {
                    device.exposurePointOfInterest = point
                    device.exposureMode = exposureMode
                }
                let status = canFocus ? (canMeter ? "AE / AF" : "AF") : (canMeter ? "AE" : nil)
                DispatchQueue.main.async { completion?(status) }
            } catch { self.fail(error) }
        }
    }

    func takePhoto(aspect: CGFloat, orientation: AVCaptureVideoOrientation, captureAngle: CGFloat?,
                   flash: AVCaptureDevice.FlashMode,
                   completion: @escaping (Result<SCPhotoSource, Error>) -> Void) {
        queue.async { [weak self] in
            guard let self, self.canOperate, self.session.isRunning,
                  let connection = self.output.connection(with: .video), connection.isActive else {
                DispatchQueue.main.async { completion(.failure(SCError.error("相机尚未准备好，请重试。"))) }
                return
            }
            if #available(iOS 17, *), let captureAngle, connection.isVideoRotationAngleSupported(captureAngle) {
                connection.videoRotationAngle = captureAngle
            } else if connection.isVideoOrientationSupported {
                connection.videoOrientation = orientation
            }
            if connection.isVideoMirroringSupported {
                connection.automaticallyAdjustsVideoMirroring = false
                connection.isVideoMirrored = self.config.front && self.config.mirrorFront
            }
            guard self.output.availablePhotoCodecTypes.contains(.jpeg) else {
                DispatchQueue.main.async { completion(.failure(SCError.error("当前镜头无法输出 JPEG，请切换镜头。"))) }
                return
            }
            let jpeg = [AVVideoCodecKey: AVVideoCodecType.jpeg]
            let settings: AVCapturePhotoSettings
            if self.config.raw, let type = self.output.availableRawPhotoPixelFormatTypes.first,
               let device = self.input?.device, device.minAvailableVideoZoomFactor <= 1 {
                guard !device.isRampingVideoZoom, device.videoZoomFactor == 1,
                      connection.videoScaleAndCropFactor == 1 else {
                    DispatchQueue.main.async { completion(.failure(SCError.error("请切换到原生焦段后重试 RAW 拍摄。"))) }
                    return
                }
                settings = AVCapturePhotoSettings(rawPixelFormatType: type, processedFormat: jpeg)
                settings.photoQualityPrioritization = .speed
            } else {
                settings = AVCapturePhotoSettings(format: jpeg)
                // Fusion can override exposure in low light. One-shot AE becomes locked after metering.
                let mode = self.input?.device.exposureMode
                let preserveExposure = self.config.manual || mode == .custom || mode == .locked || mode == .autoExpose
                settings.photoQualityPrioritization = preserveExposure ? .speed : .quality
            }
            if self.output.supportedFlashModes.contains(flash) { settings.flashMode = flash }
            if #available(iOS 16, *) {
                // Recheck the active format at shutter time. A lens change can invalidate the old menu.
                if let device = self.input?.device,
                   let sizes = self.photoResolution(for: device, raw: self.config.raw),
                   let dimensions = sizes.request(maximize: self.config.maximizeResolution,
                                                  limit: self.output.maxPhotoDimensions) {
                    settings.maxPhotoDimensions = dimensions
                }
            } else { settings.isHighResolutionPhotoEnabled = true }
            let request = SCCaptureRequest(aspect: aspect, expectsRaw: settings.rawPhotoPixelFormatType != 0) { [weak self] result in
                self?.queue.async { [weak self] in
                    self?.capture = nil
                    DispatchQueue.main.async { completion(result) }
                    self?.startIfPossible()
                }
            }
            self.capture = request
            self.output.capturePhoto(with: settings, delegate: request)
        }
    }
}
