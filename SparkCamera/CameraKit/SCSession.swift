//
//  SCSession.swift
//  SparkCamera
//
//  Created by dzw on 2024/12/19.
//

import AVFoundation
import UIKit

public extension UIDeviceOrientation {
    
    var videoOrientation: AVCaptureVideoOrientation {
        switch UIDevice.current.orientation {
        case .portraitUpsideDown:
            return .portraitUpsideDown
        case .landscapeLeft:
            return .landscapeRight
        case .landscapeRight:
            return .landscapeLeft
        default:
            return .portrait
        }
    }
}

private extension SCSession.DeviceType {
    
    /// 按优先级排列的候选设备类型。
    /// 后置优先使用虚拟多摄设备：系统会随 videoZoomFactor 自动切换物理镜头，
    /// 这是实现 0.5x~3x 连续变焦的前提；取不到时逐级回退到单摄。
    var captureDeviceTypes: [AVCaptureDevice.DeviceType] {
        switch self {
        case .backCamera:
            return [.builtInTripleCamera,
                    .builtInDualWideCamera,
                    .builtInDualCamera,
                    .builtInWideAngleCamera]
        case .frontCamera:
            return [.builtInWideAngleCamera, .builtInTrueDepthCamera]
        case .microphone:
            return [.builtInMicrophone]
        }
    }
    
    var captureMediaType: AVMediaType {
        switch self {
        case .frontCamera, .backCamera:
            return .video
        case .microphone:
            return .audio
        }
    }
    
    var capturePosition: AVCaptureDevice.Position {
        switch self {
        case .frontCamera:
            return .front
        case .backCamera:
            return .back
        case .microphone:
            return .unspecified
        }
    }
}

extension SCSession.CameraPosition {
    var deviceType: SCSession.DeviceType {
        switch self {
        case .back:
            return .backCamera
        case .front:
            return .frontCamera
        }
    }
}

@objc public protocol SCSessionDelegate: AnyObject {
    @objc func didChangeValue(session: SCSession, value: Any, key: String)
}

@objc public class SCSession: NSObject {
    
    @objc public enum DeviceType: UInt {
        case frontCamera, backCamera, microphone
    }
    
    @objc public enum CameraPosition: UInt {
        case front, back
    }
    
    @objc public enum FlashMode: UInt {
        case off, on, auto
    }
    
    @objc public let session: AVCaptureSession
    
    /// AVCaptureSession 的所有配置与启停必须在此串行队列上执行：
    /// 配置调用会阻塞调用线程，且与 start/stopRunning 并发执行属未定义行为
    internal let sessionQueue = DispatchQueue(label: "com.sparkcamera.session", qos: .userInitiated)
    
    /// 中断前是否处于运行状态，用于中断结束后恢复
    private var shouldResumeAfterInterruption = false
    
    @objc public var previewLayer: AVCaptureVideoPreviewLayer?
    @objc public weak var overlayView: UIView?
    
    @objc public weak var delegate: SCSessionDelegate?
    
    @objc public private(set) var isWideAngleAvailable: Bool = false
    
    @objc public var videoInput: AVCaptureDeviceInput?
    internal var currentLens: SCLensModel? {
        didSet {
            // 这里可以添加一些逻辑来处理镜头切换后的操作
        }
    }
    
    @objc override init() {
        self.session = AVCaptureSession()
        super.init()
        registerSessionObservers()
        sessionQueue.async { [weak self] in
            self?.setupCamera()
        }
        
        // 初始化时设置 currentLens
        if let defaultLens = getAvailableLensOptions().first(where: { $0.name == "1x" }) {
            self.currentLens = defaultLens
            print("Initial lens set to \(defaultLens.name)")
        }
    }
    
    @objc deinit {
        NotificationCenter.default.removeObserver(self)
        // 只捕获局部量，避免在 deinit 中捕获 self；stopRunning 是阻塞调用，不能同步执行
        let session = self.session
        sessionQueue.async {
            if session.isRunning {
                session.stopRunning()
            }
        }
    }
    
    @objc public func start() {
        sessionQueue.async { [weak self] in
            guard let self = self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }
    
    @objc public func stop() {
        sessionQueue.async { [weak self] in
            guard let self = self, self.session.isRunning else { return }
            self.session.stopRunning()
        }
    }
    
    // MARK: - 会话中断与错误恢复
    
    private func registerSessionObservers() {
        let center = NotificationCenter.default
        center.addObserver(self, selector: #selector(sessionRuntimeError(_:)),
                           name: .AVCaptureSessionRuntimeError, object: session)
        center.addObserver(self, selector: #selector(sessionWasInterrupted(_:)),
                           name: .AVCaptureSessionWasInterrupted, object: session)
        center.addObserver(self, selector: #selector(sessionInterruptionEnded(_:)),
                           name: .AVCaptureSessionInterruptionEnded, object: session)
    }
    
    @objc private func sessionRuntimeError(_ notification: Notification) {
        guard let error = notification.userInfo?[AVCaptureSessionErrorKey] as? AVError else { return }
        print("⚠️ [Session] 运行时错误: \(error.localizedDescription)")
        // 媒体服务重置后会话可自行恢复，其余错误交由上层处理
        guard error.code == .mediaServicesWereReset else { return }
        sessionQueue.async { [weak self] in
            guard let self = self, !self.session.isRunning else { return }
            self.session.startRunning()
        }
    }
    
    @objc private func sessionWasInterrupted(_ notification: Notification) {
        shouldResumeAfterInterruption = session.isRunning
        if let value = notification.userInfo?[AVCaptureSessionInterruptionReasonKey] as? Int,
           let reason = AVCaptureSession.InterruptionReason(rawValue: value) {
            print("⚠️ [Session] 会话被中断，原因: \(reason.rawValue)")
        }
    }
    
    @objc private func sessionInterruptionEnded(_ notification: Notification) {
        guard shouldResumeAfterInterruption else { return }
        shouldResumeAfterInterruption = false
        start()
    }
    
    @objc public func focus(at point: CGPoint) {
        guard let device = videoInput?.device else {
            print("Error: No video input device available.")
            return
        }
        
        do {
            try device.lockForConfiguration()
            print("Device locked for configuration.")
            
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                device.focusMode = .autoFocus
                print("Focus point set to: \(point)")
            } else {
                print("Focus point of interest not supported.")
            }
            
            if device.isExposurePointOfInterestSupported {
                device.exposurePointOfInterest = point
                device.exposureMode = .autoExpose
                print("Exposure point set to: \(point)")
            } else {
                print("Exposure point of interest not supported.")
            }
            
            device.unlockForConfiguration()
            print("Device unlocked after configuration.")
        } catch {
            // lockForConfiguration 抛出时设备并未加锁，此处不能再解锁
            print("Error setting focus: \(error.localizedDescription)")
        }
    }
    
    @objc public static func captureDeviceInput(type: DeviceType) throws -> AVCaptureDeviceInput {
        try AVCaptureDeviceInput(device: captureDevice(type: type))
    }

    static func captureDevice(type: DeviceType) throws -> AVCaptureDevice {
        for deviceType in type.captureDeviceTypes {
            let discoverySession = AVCaptureDevice.DiscoverySession(
                deviceTypes: [deviceType],
                mediaType: type.captureMediaType,
                position: type.capturePosition)
            if let device = discoverySession.devices.first {
                return device
            }
        }
        throw SCError.captureDeviceNotFound
    }
    
    @objc public static func deviceInputFormat(input: AVCaptureDeviceInput, width: Int, height: Int, frameRate: Int = 30) -> AVCaptureDevice.Format? {
        for format in input.device.formats {
            let dimension = CMVideoFormatDescriptionGetDimensions(format.formatDescription)
            if dimension.width >= width && dimension.height >= height {
                for range in format.videoSupportedFrameRateRanges {
                    if Int(range.maxFrameRate) >= frameRate && Int(range.minFrameRate) <= frameRate {
                        return format
                    }
                }
            }
        }
        
        return nil
    }
    
    private func setupCamera() {
        // 开始配置前先移除所有现有输入
        session.beginConfiguration()
        for input in session.inputs {
            session.removeInput(input)
        }
        
        if let device = AVCaptureDevice.default(.builtInWideAngleCamera, for: .video, position: .back) {
            do {
                videoInput = try AVCaptureDeviceInput(device: device)
                if let videoInput = videoInput {
                    if session.canAddInput(videoInput) {
                        session.addInput(videoInput)
                    }
                }
                
                try device.lockForConfiguration()
                device.videoZoomFactor = 1.0
                device.unlockForConfiguration()
                
            } catch {
                print("Error setting up camera: \(error.localizedDescription)")
            }
        }
        
        session.commitConfiguration()
    }
    
    @objc public var zoom: Double = 1.0 {
        didSet {
            guard let device = videoInput?.device else { return }
            
            do {
                try device.lockForConfiguration()
                
                if currentLens?.name == "0.5x" {
                    device.videoZoomFactor = CGFloat(max(1.0, min(2.0, zoom)))
                    print("0.5x lens zoom factor set to \(device.videoZoomFactor)")
                } else if currentLens?.name == "1x" {
                    device.videoZoomFactor = CGFloat(max(1.0, min(2.96, zoom)))
                    print("1x lens zoom factor set to \(device.videoZoomFactor)")
                } else if currentLens?.name == "3x" {
                    device.videoZoomFactor = CGFloat(max(1.0, min(15.0, zoom)))
                    print("3x lens zoom factor set to \(device.videoZoomFactor)")
                } else {
                    device.videoZoomFactor = CGFloat(max(1.0, min(15.0, zoom)))
                }

                device.unlockForConfiguration()
            } catch {
                print("Error setting zoom: \(error.localizedDescription)")
            }
        }
    }
    
    func getAvailableLensOptions() -> [SCLensModel] {
        return [
            SCLensModel(name: "0.5x", type: .builtInUltraWideCamera),
            SCLensModel(name: "1x", type: .builtInWideAngleCamera),
            SCLensModel(name: "3x", type: .builtInTelephotoCamera)
        ]
    }
    
    func setupPreviewLayer(in view: UIView, completion: (() -> Void)? = nil) {
        // 基类的默认实现为空
    }
}
