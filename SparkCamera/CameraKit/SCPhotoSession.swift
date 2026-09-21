//
//  SCPhotoSession.swift
//  SparkCamera
//
//  Created by dzw on 2024/12/19.
//

import UIKit
import AVFoundation
import Photos
import AVFoundation.AVCapturePhotoOutput
import CoreMotion

// MARK: - Focus Enums
public enum SCFocusMode: Int {
    case auto = 0          // 单次自动对焦
    case continuous = 1    // 连续自动对焦
    case locked = 2        // 锁定对焦
    case manual = 3        // 手动对焦
}

public enum SCFocusState {
    case focusing       // 正在对焦
    case focused        // 对焦成功
    case failed        // 对焦失败
    case locked        // 对焦已锁定
}

extension SCSession.FlashMode {
    
    var captureFlashMode: AVCaptureDevice.FlashMode {
        switch self {
        case .off: return .off
        case .on: return .on
        case .auto: return .auto
        }
    }
}

@objc public class SCPhotoSession: SCSession, AVCapturePhotoCaptureDelegate, AVCaptureMetadataOutputObjectsDelegate {
    
    @objc public enum CameraDetection: UInt {
        case none, faces
    }
    
    @objc public var cameraPosition: CameraPosition = .back {
        didSet {
            if cameraPosition == oldValue {
                return
            }
            
            configureInputs()
        }
    }
    
    @objc public var cameraDetection = CameraDetection.none {
        didSet {
            if oldValue == self.cameraDetection { return }
            
            for output in self.session.outputs {
                if output is AVCaptureMetadataOutput {
                    self.session.removeOutput(output)
                }
            }
            
            self.faceDetectionBoxes.forEach({ $0.removeFromSuperview() })
            self.faceDetectionBoxes = []
            
            if self.cameraDetection == .faces {
                let metadataOutput = AVCaptureMetadataOutput()
                self.session.addOutput(metadataOutput)
                
                metadataOutput.setMetadataObjectsDelegate(self, queue: .main)
                if metadataOutput.availableMetadataObjectTypes.contains(.face) {
                    metadataOutput.metadataObjectTypes = [.face]
                }
            }
        }
    }
    
    @objc public var flashMode = SCSession.FlashMode.off
    
    var captureDeviceInput: AVCaptureDeviceInput? {
        didSet {
            if let device = captureDeviceInput?.device {
                try? device.lockForConfiguration()
                device.videoZoomFactor = CGFloat(zoom)
                device.unlockForConfiguration()
            }
        }
    }
    
    private var photoOutput: AVCapturePhotoOutput?
    
    var faceDetectionBoxes: [UIView] = []
    
    private var isPreviewLayerSetup = false
    private var isSessionRunning = false
    // MARK: - Pending capture buffers for DNG+JPEG pairing
    private var pendingProcessedImageData: Data?
    private var pendingRawDNGData: Data?

    // 在 DNG 模式下，强制为相机会话设置 DNG 友好的预设（.photo）
    @objc public func ensureRawCapableConfiguration() {
        session.beginConfiguration()
        if session.canSetSessionPreset(.photo) {
            session.sessionPreset = .photo
            print("  [Photo Session] ensureRawCapableConfiguration -> 使用 .photo 预设以支持 DNG/ProDNG")
        }
        session.commitConfiguration()
    }

    // 对外只读：当前可用 DNG 像素格式列表（便于诊断）
    @objc public var availableRawPixelFormats: [NSNumber] {
        guard let output = self.photoOutput else { return [] }
        let arr = output.availableRawPhotoPixelFormatTypes as NSArray
        return arr.compactMap { $0 as? NSNumber }
    }
    
    @objc public var resolution: CGSize = .zero {
        didSet {
            print("  [Photo Session] 设置分辨率: \(resolution.width) x \(resolution.height)")
            
            // 防止递归设置
            guard resolution != oldValue else { return }
            
            // 如果分辨率为零且有可用设备，使用设备最大分辨率
            if (resolution.width == 0 || resolution.height == 0),
               let device = videoInput?.device {
                let maxResolution = device.activeFormat.highResolutionStillImageDimensions
                let size = min(CGFloat(maxResolution.width), CGFloat(maxResolution.height))
                print("  [Photo Session] 使用设备最大分辨率: \(size) x \(size)")
                self.resolution = CGSize(width: size, height: size)
                return
            }
            
            let targetResolution = resolution
            // Realm 对象是线程受限的，必须在当前线程读完设置再进入会话队列
            let isRawMode = (SCCameraSettingsManager.shared.autoSaveMode == 2)
            sessionQueue.async { [weak self] in
                guard let self = self else { return }
                self.applySessionPreset(for: targetResolution, isRawMode: isRawMode)
            }
        }
    }
    
    /// 会话预设切换：必须在串行队列上执行，begin/commitConfiguration 会阻塞调用线程
    private func applySessionPreset(for resolution: CGSize, isRawMode: Bool) {
            session.beginConfiguration()
            defer { session.commitConfiguration() }
            
            // 计算目标比例
            let targetAspectRatio = resolution.width / resolution.height
            print("  [Photo Session] 目标比例: \(targetAspectRatio)")
            
            // 根据目标比例选择合适的预设；RAW 模式下强制使用 .photo 以启用 RAW/ProRAW 能力
            if isRawMode {
                session.sessionPreset = .photo
                print("  [Photo Session] DNG 模式，强制会话预设为: photo")
            } else {
                if abs(targetAspectRatio - 3.0/4.0) < 0.01 {
                    session.sessionPreset = .photo
                    print("  [Photo Session] 设置会话预设为: photo (3:4)")
                } else if abs(targetAspectRatio - 9.0/16.0) < 0.01 {
                    session.sessionPreset = .hd1920x1080
                    print("  [Photo Session] 设置会话预设为: 1920x1080 (16:9)")
                } else if abs(targetAspectRatio - 1.0) < 0.01 {
                    session.sessionPreset = .high
                    print("  [Photo Session] 设置会话预设为: high (1:1)")
                }
            }
            
            // 配置照片输出
            if let photoOutput = self.photoOutput,
               let connection = photoOutput.connection(with: .video) {
                if connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
            }
            
            print("  [Photo Session] 会话配置完成，预设: \(session.sessionPreset.rawValue)")
    }

    // 能力检测：是否支持 RAW（Bayer）
    public var isRawPhotoCaptureSupported: Bool {
        guard let output = photoOutput else { return false }
        return output.availableRawPhotoPixelFormatTypes.isEmpty == false
    }
    
    @objc public init(position: CameraPosition = .back, detection: CameraDetection = .none) {
        super.init()
        
        // 初始化照片输出
        let photoOutput = AVCapturePhotoOutput()
        self.photoOutput = photoOutput
        
        // 配置照片输出（实际挂载到会话由 configureInputs 在串行队列上完成，
        // 避免与基类 setupCamera 的配置事务并发执行）
        photoOutput.isHighResolutionCaptureEnabled = true
        
        // 开始监听设备方向变化
        startDeviceOrientationNotifier()
        
        // 配置相机位置和检测
            self.cameraPosition = position
            self.cameraDetection = detection
        
        // 配置输入设备并设置初始分辨率
        configureInputs()
    }
    
    // 添加设备方向监听
    private var deviceOrientationNotifier: Any?
    private var currentDeviceOrientation: UIDeviceOrientation = .portrait
    private let motionManager = CMMotionManager()
    
    private func startDeviceOrientationNotifier() {
        // 确保设备支持陀螺仪
        guard motionManager.isDeviceMotionAvailable else {
            print("⚠️ [Orientation] 设备不支持运动检测")
            return
        }
        
        // 设置更新频率
        motionManager.deviceMotionUpdateInterval = 0.5
        
        // 开始监听设备运动
        motionManager.startDeviceMotionUpdates(to: .main) { [weak self] (motion, error) in
            guard let self = self,
                  let motion = motion else {
                if let error = error {
                    print("⚠️ [Orientation] 运动更新错误: \(error.localizedDescription)")
                }
                return
            }
            
            // 获取重力向量
            let gravity = motion.gravity
            
            // 根据重力方向判断设备方向
            let orientation: UIDeviceOrientation
            if gravity.z < -0.75 {
                orientation = .faceUp
            } else if gravity.z > 0.75 {
                orientation = .faceDown
            } else {
                let x = gravity.x
                let y = gravity.y
                
                if abs(y) < 0.45 {
                    orientation = x < 0 ? .landscapeRight : .landscapeLeft
                } else {
                    orientation = y < 0 ? .portrait : .portraitUpsideDown
                }
            }
            
            // 如果方向发生变化，更新当前方向
            if orientation != self.currentDeviceOrientation {
                self.currentDeviceOrientation = orientation
                print("  [Orientation] 设备方向更新: \(orientation.rawValue)")
            }
        }
        
        print("  [Orientation] 开始监听设备方向")
    }
    
    deinit {
        // 停止运动更新
        motionManager.stopDeviceMotionUpdates()
        print("  [Orientation] 停止监听设备方向")
    }
    
    // 回调闭包
    public var captureCallback: ((UIImage, [String: Any]) -> Void)?
    public var errorCallback: ((Error) -> Void)?
    
    @objc public func capture(_ callback: @escaping (UIImage, [String: Any]) -> Void, _ error: @escaping (Error) -> Void) {
        self.captureCallback = callback
        self.errorCallback = error
        
        // 开始本次拍摄前清空上一轮缓存
        pendingProcessedImageData = nil
        pendingRawDNGData = nil

        guard let photoOutput = self.photoOutput else {
            error(SCError.error("Photo output not available"))
            return
        }
        
        // 没有可用视频连接时 capturePhoto 会抛出无法捕获的 ObjC 异常直接崩溃，
        // 例如相机不可用、会话被中断、或输入尚未装配完成
        guard let connection = photoOutput.connection(with: .video),
              connection.isActive, connection.isEnabled else {
            error(SCError.error("相机尚未就绪，请稍后重试"))
            return
        }
        
        // 配置照片设置（根据自动保存RAW/JPEG策略决定是否附带 RAW/ProRAW）
        let settingsManager = SCCameraSettingsManager.shared
        let wantRaw = (settingsManager.autoSaveMode == 2)
        let photoSettings: AVCapturePhotoSettings
        if wantRaw, let rawType = photoOutput.availableRawPhotoPixelFormatTypes.first {
            // Bayer RAW + JPEG
            let processedFormat: [String: Any] = [AVVideoCodecKey: AVVideoCodecType.jpeg]
            photoSettings = AVCapturePhotoSettings(rawPixelFormatType: OSType(rawType), processedFormat: processedFormat)
            print("  [Photo Session] 准备拍摄 DNG(Bayer)+JPEG, rawType=\(rawType)")
        } else {
            photoSettings = AVCapturePhotoSettings()
        }
        
        // 检查并设置闪光灯
        if let device = self.videoInput?.device,
           device.hasFlash {
            if device.isFlashAvailable {
                photoSettings.flashMode = AVCaptureDevice.FlashMode(rawValue: Int(self.flashMode.rawValue)) ?? .auto
            }
        }
        
        // 配置高质量捕获
        photoSettings.isHighResolutionPhotoEnabled = photoOutput.isHighResolutionCaptureEnabled
        
        // 开始拍照
        print("  [Photo Session] 开始拍照...")
        print("  [Photo Session] - 高分辨率拍摄: \(photoSettings.isHighResolutionPhotoEnabled)")
        print("  [Photo Session] - DNG像素格式列表: \(photoOutput.availableRawPhotoPixelFormatTypes)")
        photoOutput.capturePhoto(with: photoSettings, delegate: self)
    }
    
    @objc public func togglePosition() {
        self.cameraPosition = self.cameraPosition == .back ? .front : .back
    }
    
    @objc public override var zoom: Double {
        didSet {
            guard let device = self.captureDeviceInput?.device else {
                return
            }
            
            do {
                try device.lockForConfiguration()
                device.videoZoomFactor = CGFloat(self.zoom)
                device.unlockForConfiguration()
            } catch {
                //
            }
            
            if let delegate = self.delegate {
                delegate.didChangeValue(session: self, value: self.zoom, key: "zoom")
            }
        }
    }
    
    @objc public override func focus(at point: CGPoint) {
        guard let device = captureDeviceInput?.device else { return }
        
        do {
            try device.lockForConfiguration()
            
            // 更新对焦状态
            focusState = .focusing
            
            // 设置对焦点
            if device.isFocusPointOfInterestSupported {
                device.focusPointOfInterest = point
                print("  [Focus] 设置对焦点：\(point)")
                // 通知 UI 对焦点（便于显示动画）
                delegate?.didChangeValue(session: self, value: point, key: "focusPoint")
            }
            
            // 根据当前模式设置对焦
            switch focusMode {
            case .auto:
                if device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                }
            case .continuous:
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            case .locked:
                if device.isFocusModeSupported(.locked) {
                    device.focusMode = .locked
                }
            case .manual:
                // 手动对焦模式将在后续实现
                break
            }
            
            device.unlockForConfiguration()
            
            // 监听对焦状态变化或延迟回调 focused
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in
                self?.focusState = .focused
            }
            
            print("  [Focus] 对焦模式：\(focusMode)")
            
        } catch {
            print("⚠️ [Focus] 设置对焦失败: \(error.localizedDescription)")
            focusState = .failed
        }
    }
    
    @objc private func subjectAreaDidChange(notification: NSNotification) {
        // 主体区域发生变化时，如果是连续对焦模式，更新对焦状态
        if focusMode == .continuous {
            focusState = .focusing
            
            // 延迟更新状态
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                self?.focusState = .focused
            }
        }
    }
    
    // 设置对焦模式
    public func setFocusMode(_ mode: SCFocusMode) {
        focusMode = mode
        print("  [Focus] 切换对焦模式：\(mode)")
    }
    
    // 锁定当前对焦
    public func lockFocus() {
        setFocusMode(.locked)
        focusState = .locked
        print("  [Focus] 锁定对焦")
    }
    
    // 解锁对焦
    public func unlockFocus() {
        setFocusMode(.continuous)
        print("  [Focus] 解锁对焦")
    }
    
    @available(iOS 11.0, *)
    public func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error = error {
            print("❌ [Photo Session] 处理照片时出错: \(error.localizedDescription)")
            self.errorCallback?(error)
            return
        }
        
        // iOS 会分别回调 processed 与 RAW。RAW 帧不要走 UIImage 解析。
        if photo.isRawPhoto {
            if SCCameraSettingsManager.shared.autoSaveMode == 2, let dngFileData = photo.fileDataRepresentation() {
                pendingRawDNGData = dngFileData
                print("  [Photo Session] DNG 数据大小: \(Double(dngFileData.count) / 1024.0 / 1024.0) MB")
            } else {
                print("  [Photo Session] DNG 帧未获取到数据或非 DNG 模式")
            }
            return
        } else {
            // processed (HEIC/JPEG) 数据
            if let imageData = photo.fileDataRepresentation() {
                if SCCameraSettingsManager.shared.autoSaveMode == 2 {
                    pendingProcessedImageData = imageData
                }
                print("  [Photo Session] Processed 照片数据大小: \(Double(imageData.count) / 1024.0 / 1024.0) MB")
                self.processPhotoData(imageData)
            } else {
                print("  [Photo Session] 未获取到 processed 照片数据")
            }
        }
    }
    
    public func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photoSampleBuffer: CMSampleBuffer?, previewPhoto previewPhotoSampleBuffer: CMSampleBuffer?, resolvedSettings: AVCaptureResolvedPhotoSettings, bracketSettings: AVCaptureBracketedStillImageSettings?, error: Error?) {
        if let error = error {
            self.errorCallback?(error)
            return
        }

        guard
            let photoSampleBuffer = photoSampleBuffer,
            let previewPhotoSampleBuffer = previewPhotoSampleBuffer,
            let data = AVCapturePhotoOutput.jpegPhotoDataRepresentation(forJPEGSampleBuffer: photoSampleBuffer, previewPhotoSampleBuffer: previewPhotoSampleBuffer) else
        {
            self.errorCallback?(SCError.error("Cannot get photo file data representation"))
            return
        }

        self.processPhotoData(data)
    }

    @available(iOS 11.0, *)
    public func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        if let error = error {
            print("❌ [Photo Session] 拍摄结束回调错误: \(error.localizedDescription)")
        }
        let autoMode = SCCameraSettingsManager.shared.autoSaveMode // 0 关闭，1 JPEG，2 RAW
        defer {
            // 清理缓存，准备下次拍摄
            pendingProcessedImageData = nil
            pendingRawDNGData = nil
        }
        guard autoMode == 2 else { return } // 仅在 RAW 自动保存模式下由会话落盘

        let jpegData = pendingProcessedImageData
        let dngData = pendingRawDNGData
        if jpegData == nil && dngData == nil {
            print("⚠️ [Photo Session] 未捕获到可保存的数据 (JPEG/DNG 均为空)")
            return
        }

        // 请求相册权限并写入
        PHPhotoLibrary.requestAuthorization { status in
            guard status == .authorized || status == .limited else {
                print("⚠️ [Photo Save] 相册访问被拒绝")
                return
            }
            var createdLocalId: String?
            PHPhotoLibrary.shared().performChanges({
                let req = PHAssetCreationRequest.forAsset()
                let placeholder = req.placeholderForCreatedAsset
                // 使用文件 URL 方式写入资源，提升兼容性，避免 3300
                let ts = Int(Date().timeIntervalSince1970)
                let tmpDir = FileManager.default.temporaryDirectory
                if let dng = dngData, let jpeg = jpegData {
                    let jpgURL = tmpDir.appendingPathComponent("IMG_\(ts)").appendingPathExtension("JPG")
                    let dngURL = tmpDir.appendingPathComponent("IMG_\(ts)").appendingPathExtension("DNG")
                    try? jpeg.write(to: jpgURL, options: .atomic)
                    try? dng.write(to: dngURL, options: .atomic)
                    let jpgOpt = PHAssetResourceCreationOptions()
                    jpgOpt.originalFilename = jpgURL.lastPathComponent
                    jpgOpt.shouldMoveFile = true
                    req.addResource(with: .photo, fileURL: jpgURL, options: jpgOpt)
                    let dngOpt = PHAssetResourceCreationOptions()
                    dngOpt.originalFilename = dngURL.lastPathComponent
                    dngOpt.shouldMoveFile = true
                    req.addResource(with: .alternatePhoto, fileURL: dngURL, options: dngOpt)
                } else if let dng = dngData { // 仅 RAW（DNG 作为主资源）
                    let dngURL = tmpDir.appendingPathComponent("IMG_\(ts)").appendingPathExtension("DNG")
                    try? dng.write(to: dngURL, options: .atomic)
                    let dngOpt = PHAssetResourceCreationOptions()
                    dngOpt.originalFilename = dngURL.lastPathComponent
                    dngOpt.shouldMoveFile = true
                    req.addResource(with: .photo, fileURL: dngURL, options: dngOpt)
                } else if let jpeg = jpegData { // 仅 JPEG
                    let jpgURL = tmpDir.appendingPathComponent("IMG_\(ts)").appendingPathExtension("JPG")
                    try? jpeg.write(to: jpgURL, options: .atomic)
                    let jpgOpt = PHAssetResourceCreationOptions()
                    jpgOpt.originalFilename = jpgURL.lastPathComponent
                    jpgOpt.shouldMoveFile = true
                    req.addResource(with: .photo, fileURL: jpgURL, options: jpgOpt)
                }
                req.creationDate = Date()
                createdLocalId = placeholder?.localIdentifier
            }, completionHandler: { success, err in
                DispatchQueue.main.async {
                    if success {
                        let savedDesc: String = {
                            if dngData != nil && jpegData != nil { return "DNG+JPEG" }
                            if dngData != nil { return "DNG" }
                            return "JPEG"
                        }()
                        print("✅ [Photo Save] \(savedDesc) 已保存到相册")
                        // 详细校验：枚举资源，确认是否包含 DNG（alternatePhoto）
                        if let id = createdLocalId {
                            let assets = PHAsset.fetchAssets(withLocalIdentifiers: [id], options: nil)
                            if let asset = assets.firstObject {
                                let resources = PHAssetResource.assetResources(for: asset)
                                print("  [Photo Save] 资源列表(\(resources.count))：")
                                var hasDNG = false
                                for res in resources {
                                    let uti = res.uniformTypeIdentifier
                                    print("    - type=\(res.type.rawValue) uti=\(uti) filename=\(res.originalFilename)")
                                    let utiLower = uti.lowercased()
                                    if res.type == .alternatePhoto || utiLower.contains("dng") || utiLower.contains("raw") {
                                        hasDNG = true
                                    }
                                }
                                if hasDNG == false && dngData != nil {
                                    print("⚠️ [Photo Save] 该资源未枚举到 DNG 附件，若需单独可见的 DNG，可使用'导出 DNG'功能或改为单独创建 DNG 资源。")
                                }
                            }
                        }
                        var info: [String: Any] = ["format": savedDesc]
                        if let id = createdLocalId { info["assetLocalId"] = id }
                        NotificationCenter.default.post(name: NSNotification.Name("PhotoSavedToAlbum"), object: nil, userInfo: info)
                        print("[Photo Session] 已发出 PhotoSavedToAlbum 通知 format=\(savedDesc) id=\(createdLocalId ?? "-")")
                    } else {
                        let nsErr = err as NSError?
                        print("❌ [Photo Save] 保存失败: \(err?.localizedDescription ?? "unknown") userInfo=\(nsErr?.userInfo ?? [:])")
                    }
                }
            })
        }
    }
    
    func processPhotoData(_ data: Data) {
        print("  [Photo Session] ===== 处理照片数据 =====")
        print("  [Photo Session] - 数据大小: \(Double(data.count) / 1024.0 / 1024.0) MB")
        
        guard let image = UIImage(data: data) else {
            print("❌ [Photo Session] 无法从数据创建图像")
            self.errorCallback?(SCError.error("Cannot create image from data"))
            return
        }
        
        print("  [Photo Session] 原始图片信息:")
        print("  [Photo Session] - 尺寸: \(image.size.width) x \(image.size.height)")
        print("  [Photo Session] - 方向: \(image.imageOrientation.rawValue)")
        
        // 异步处理图像
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }
            
            // 获取当前设备方向
            let deviceOrientation = self.currentDeviceOrientation
            print("  [Photo Process] 设备方向: \(deviceOrientation.rawValue)")
            
            // 确定图片方向
            let imageOrientation: UIImage.Orientation = {
                // 如果是横屏拍摄（宽大于高），需要特殊处理
                let isLandscape = image.size.width > image.size.height
                
                switch deviceOrientation {
                case .portrait:
                    if isLandscape {
                        return self.cameraPosition == .front ? .leftMirrored : .left
                    }
                    return self.cameraPosition == .front ? .rightMirrored : .right
                case .portraitUpsideDown:
                    if isLandscape {
                        return self.cameraPosition == .front ? .rightMirrored : .right
                    }
                    return self.cameraPosition == .front ? .leftMirrored : .left
                case .landscapeLeft:
                    return self.cameraPosition == .front ? .downMirrored : .down
                case .landscapeRight:
                    return self.cameraPosition == .front ? .upMirrored : .up
                case .faceUp, .faceDown:
                    // 如果设备平放，使用预览层的方向
                    if let connection = self.previewLayer?.connection,
                       connection.isVideoOrientationSupported {
                        switch connection.videoOrientation {
                        case .portrait:
                            if isLandscape {
                                return self.cameraPosition == .front ? .leftMirrored : .left
                            }
                            return self.cameraPosition == .front ? .rightMirrored : .right
                        case .portraitUpsideDown:
                            if isLandscape {
                                return self.cameraPosition == .front ? .rightMirrored : .right
                            }
                            return self.cameraPosition == .front ? .leftMirrored : .left
                        case .landscapeLeft:
                            return self.cameraPosition == .front ? .upMirrored : .up
                        case .landscapeRight:
                            return self.cameraPosition == .front ? .downMirrored : .down
                        @unknown default:
                            if isLandscape {
                                return self.cameraPosition == .front ? .leftMirrored : .left
                            }
                            return self.cameraPosition == .front ? .rightMirrored : .right
                        }
                    }
                    if isLandscape {
                        return self.cameraPosition == .front ? .leftMirrored : .left
                    }
                    return self.cameraPosition == .front ? .rightMirrored : .right
                default:
                    if isLandscape {
                        return self.cameraPosition == .front ? .leftMirrored : .left
                    }
                    return self.cameraPosition == .front ? .rightMirrored : .right
                }
            }()
            
            print("  [Photo Process] 目标图片方向: \(imageOrientation.rawValue)")
            
            // 1. 创建正确方向的图片
            let cgImage = image.cgImage!
            let orientedImage = UIImage(cgImage: cgImage, scale: image.scale, orientation: imageOrientation)
            
            print("  [Photo Process] 调整方向后的图片尺寸: \(orientedImage.size.width) x \(orientedImage.size.height)")
            
            // 2. 确定目标裁剪比例
            enum CropAspectRatio: CGFloat {
                case ratio3x4 = 0.75      // 3:4
                case ratio9x16 = 0.5625   // 9:16
                case ratio1x1 = 1.0       // 1:1
                
                var description: String {
                    switch self {
                    case .ratio3x4: return "3:4"
                    case .ratio9x16: return "9:16"
                    case .ratio1x1: return "1:1"
                    }
                }
                
                var inverse: CGFloat {
                    switch self {
                    case .ratio3x4: return 4.0/3.0  // 1.333...
                    case .ratio9x16: return 16.0/9.0  // 1.777...
                    case .ratio1x1: return 1.0
                    }
                }
            }
            
            // 使用预览视图的比例
            let previewRatio = self.resolution.width / self.resolution.height
            let targetRatio: CropAspectRatio = {
                // 根据预览比例确定目标裁剪比例
                if abs(previewRatio - 1.0) < 0.01 {
                    return .ratio1x1
                } else if abs(previewRatio - 0.75) < 0.01 {
                    return .ratio3x4
                } else if abs(previewRatio - 0.5625) < 0.01 {
                    return .ratio9x16
        } else {
                    // 默认使用 1:1
                    return .ratio1x1
                }
            }()
            
            print("  [Photo Process] 预览比例: \(previewRatio) [resolution]:\(self.resolution)")
            print("  [Photo Process] 目标裁剪比例: \(targetRatio.description) (\(targetRatio.rawValue))")
            
            // 3. 计算裁剪区域
            let cropRect: CGRect = {
                let imageWidth = orientedImage.size.width
                let imageHeight = orientedImage.size.height
                
                // 根据图片方向调整宽高比计算
                let isRotated = orientedImage.imageOrientation == .right || orientedImage.imageOrientation == .left
                let effectiveWidth = isRotated ? imageHeight : imageWidth
                let effectiveHeight = isRotated ? imageWidth : imageHeight
                let currentRatio = effectiveWidth / effectiveHeight
                
                print("  [Photo Process] 图片信息:")
                print("  [Photo Process] - 原始尺寸: \(imageWidth) x \(imageHeight)")
                print("  [Photo Process] - 有效尺寸: \(effectiveWidth) x \(effectiveHeight)")
                print("  [Photo Process] - 当前比例: \(currentRatio)")
                
                // 检查是否需要裁剪
                let needsCrop: Bool = {
                    switch targetRatio {
                    case .ratio1x1:
                        // 1:1模式总是需要裁剪成正方形
                        return true
                    case .ratio9x16:
                        // 16:9模式，如果是16:9或9:16不裁剪
                        let ratio16_9 = 16.0/9.0
                        let ratio9_16 = 9.0/16.0
                        return !(abs(currentRatio - ratio16_9) < 0.01 || abs(currentRatio - ratio9_16) < 0.01)
                    case .ratio3x4:
                        // 4:3模式，如果是4:3或3:4不裁剪
                        let ratio4_3 = 4.0/3.0
                        let ratio3_4 = 3.0/4.0
                        return !(abs(currentRatio - ratio4_3) < 0.01 || abs(currentRatio - ratio3_4) < 0.01)
                    }
                }()
                
                if !needsCrop {
                    print("  [Photo Process] 图片比例已匹配目标比例 \(targetRatio.description)，无需裁剪")
                    return CGRect(origin: .zero, size: orientedImage.size)
                }
                
                var rect: CGRect
                
                // 计算目标比例
                let targetAspectRatio: CGFloat = {
                    switch targetRatio {
                    case .ratio1x1:
                        return 1.0
                    case .ratio9x16:
                        return currentRatio > 1.0 ? 16.0/9.0 : 9.0/16.0
                    case .ratio3x4:
                        return currentRatio > 1.0 ? 4.0/3.0 : 3.0/4.0
                    }
                }()
                
                // 居中裁剪
                if currentRatio > targetAspectRatio {
                    // 图片太宽，从两边裁剪
                    let targetWidth = effectiveHeight * targetAspectRatio
                    let xOffset = (effectiveWidth - targetWidth) / 2
                    if isRotated {
                        rect = CGRect(x: 0, y: xOffset, width: imageWidth, height: targetWidth)
            } else {
                        rect = CGRect(x: xOffset, y: 0, width: targetWidth, height: imageHeight)
                    }
                    } else {
                    // 图片太高，从上下裁剪
                    let targetHeight = effectiveWidth / targetAspectRatio
                    let yOffset = (effectiveHeight - targetHeight) / 2
                    if isRotated {
                        rect = CGRect(x: yOffset, y: 0, width: targetHeight, height: imageHeight)
                    } else {
                        rect = CGRect(x: 0, y: yOffset, width: imageWidth, height: targetHeight)
                    }
                }
                
                print("  [Photo Process] 裁剪信息:")
                print("  [Photo Process] - 目标比例: \(targetAspectRatio)")
                print("  [Photo Process] - 裁剪区域: \(rect)")
                
                return rect
            }()
            
            print("  [Photo Process] 裁剪区域: \(cropRect)")
            print("  [Photo Process] 裁剪后宽高比: \(cropRect.width / cropRect.height)")
//#warning("测试代码")
//#if DEBUG//debug代码
//            let debugImageInfo: [String: Any] = [
//                "aspectRatio": image.size.width / image.size.height,
//                "isLandscape": image.size.width > image.size.height,
//                "width": image.size.width,
//                "height": image.size.height,
//                "orientation": image.imageOrientation.rawValue
//            ]
//            DispatchQueue.main.async {
//                if let callback = self.captureCallback {
//                    callback(image, debugImageInfo)
//                }
//            }
//            return
//#endif
            // 4. 执行裁剪
            if cropRect == CGRect(origin: .zero, size: orientedImage.size) {
                print("  [Photo Process] 无需裁剪，使用原始图片")
                let photoInfo = SCPhotoInfo(image: orientedImage)
                print(photoInfo.description)
                DispatchQueue.main.async {
                    self.captureCallback?(orientedImage, photoInfo.dictionary)
                }
                return
            }
            
            // 根据图片方向调整裁剪区域
            let adjustedCropRect: CGRect
            if orientedImage.imageOrientation == .right || orientedImage.imageOrientation == .left {
                // 对于旋转的图片，交换裁剪区域的宽高，并保持居中
                let xOffset = cropRect.minY
                let yOffset = cropRect.minX
                let width = cropRect.height
                let height = cropRect.width
                adjustedCropRect = CGRect(
                    x: xOffset,
                    y: yOffset,
                    width: width,
                    height: height
                )
                print("  [Photo Process] 调整后的裁剪区域: \(adjustedCropRect)")
                print("  [Photo Process] - x偏移: \(xOffset), y偏移: \(yOffset)")
                print("  [Photo Process] - 宽度: \(width), 高度: \(height)")
            } else {
                adjustedCropRect = cropRect
                print("  [Photo Process] 保持原始裁剪区域: \(adjustedCropRect)")
                print("  [Photo Process] - x偏移: \(cropRect.minX), y偏移: \(cropRect.minY)")
                print("  [Photo Process] - 宽度: \(cropRect.width), 高度: \(cropRect.height)")
            }
            
            guard let croppedCGImage = orientedImage.cgImage?.cropping(to: adjustedCropRect) else {
                print("⚠️ [Photo Process] 裁剪失败，使用原始图片")
                let photoInfo = SCPhotoInfo(image: orientedImage)
                print(photoInfo.description)
                DispatchQueue.main.async {
                    self.captureCallback?(orientedImage, photoInfo.dictionary)
                }
                return
            }
            
            // 5. 创建最终图片，保持原始方向
            let finalImage = UIImage(cgImage: croppedCGImage, scale: orientedImage.scale, orientation: orientedImage.imageOrientation)
            
            // 创建照片信息
            let photoInfo = SCPhotoInfo(image: finalImage)
            print(photoInfo.description)
            
            DispatchQueue.main.async {
                self.captureCallback?(finalImage, photoInfo.dictionary)
                print("  [Photo Session] ===== 照片处理完成 =====")
            }
        }
    }
    
    public func metadataOutput(_ output: AVCaptureMetadataOutput, didOutput metadataObjects: [AVMetadataObject], from connection: AVCaptureConnection) {
        let faceMetadataObjects = metadataObjects.filter({ $0.type == .face })
        
        if faceMetadataObjects.count > self.faceDetectionBoxes.count {
            for _ in 0..<faceMetadataObjects.count - self.faceDetectionBoxes.count {
                let view = UIView()
                view.layer.borderColor = UIColor.green.cgColor
                view.layer.borderWidth = 1
                self.overlayView?.addSubview(view)
                self.faceDetectionBoxes.append(view)
            }
        } else if faceMetadataObjects.count < self.faceDetectionBoxes.count {
            for _ in 0..<self.faceDetectionBoxes.count - faceMetadataObjects.count {
                self.faceDetectionBoxes.popLast()?.removeFromSuperview()
            }
        }
        
        for i in 0..<faceMetadataObjects.count {
            if let transformedMetadataObject = self.previewLayer?.transformedMetadataObject(for: faceMetadataObjects[i]) {
                self.faceDetectionBoxes[i].frame = transformedMetadataObject.bounds
            } else {
                self.faceDetectionBoxes[i].frame = CGRect.zero
            }
        }
    }
    
    private func configureInputs() {
        // Realm 对象线程受限：先在调用线程取出比例设置，再进入会话队列
        let ratioState = SCRatioState(rawValue: SCCameraSettingsManager.shared.ratioMode) ?? .ratio4_3
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            self.session.beginConfiguration()
            defer { self.session.commitConfiguration() }
            
            // 只替换输入；输出保持复用，避免每次切换镜头都重建 photoOutput
            for input in self.session.inputs {
                self.session.removeInput(input)
            }
            
            if let photoOutput = self.photoOutput,
               !self.session.outputs.contains(where: { $0 === photoOutput }) {
                if self.session.canAddOutput(photoOutput) {
                    self.session.addOutput(photoOutput)
                } else {
                    print("⚠️ [Photo Session] 无法添加照片输出到会话")
                }
            }
            
            do {
                let deviceInput = try SCSession.captureDeviceInput(type: self.cameraPosition.deviceType)
                guard self.session.canAddInput(deviceInput) else {
                    print("⚠️ [Photo Session] 无法添加相机输入到会话")
                    return
                }
                self.session.addInput(deviceInput)
                self.captureDeviceInput = deviceInput
                // 基类 setupCamera 赋的 videoInput 对应输入已被移除，
                // 不同步会导致依赖 videoInput 的代码去配置一个不在会话里的设备
                self.videoInput = deviceInput
                self.enableSubjectAreaMonitoring(for: deviceInput.device)
                self.discoverLensTopology(from: deviceInput.device)
                if let lens = self.activeLens {
                    self.updateZoomCapabilities(for: lens)
                }
                self.setDisplayZoom(1.0)
                // 输入装配与能力探测都在会话队列上完成，回到主线程通知上层
                DispatchQueue.main.async { [weak self] in
                    guard let self = self else { return }
                    self.delegate?.didChangeValue(session: self, value: self.displayZoomStops, key: "captureDeviceReady")
                }
                
                // 输入变化后连接会重建，重新固定输出方向
                if let connection = self.photoOutput?.connection(with: .video),
                   connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
                
                // 首次配置时按当前比例推导分辨率；resolution 由主线程持有（其 didSet 需要读取设置）
                if self.resolution.width == 0 || self.resolution.height == 0 {
                    let maxResolution = deviceInput.device.activeFormat.highResolutionStillImageDimensions
                    let maxSize = min(CGFloat(maxResolution.width), CGFloat(maxResolution.height))
                    let targetSize = CGSize(width: maxSize / ratioState.aspectRatio, height: maxSize)
                    DispatchQueue.main.async { [weak self] in
                        self?.resolution = targetSize
                    }
                }
            } catch {
                print("Error configuring camera input: \(error.localizedDescription)")
            }
        }
    }
    
    /// 主体区域变化监听：注册一次并绑定当前设备，避免每次对焦重复注册观察者
    private func enableSubjectAreaMonitoring(for device: AVCaptureDevice) {
        NotificationCenter.default.removeObserver(self,
                                                  name: .AVCaptureDeviceSubjectAreaDidChange,
                                                  object: nil)
        NotificationCenter.default.addObserver(self,
                                               selector: #selector(subjectAreaDidChange),
                                               name: .AVCaptureDeviceSubjectAreaDidChange,
                                               object: device)
        do {
            try device.lockForConfiguration()
            device.isSubjectAreaChangeMonitoringEnabled = true
            device.unlockForConfiguration()
        } catch {
            print("⚠️ [Focus] 开启主体区域监听失败: \(error.localizedDescription)")
        }
    }

    override func setupPreviewLayer(in view: UIView, completion: (() -> Void)? = nil) {
        guard !isPreviewLayerSetup else { return }
        
        let startTime = Date()
        print("⏱️ [Preview Setup] Started at: \(startTime)")
        
        // 1. 创建预览层
        let previewLayer = AVCaptureVideoPreviewLayer(session: self.session)
        print("⏱️ [Preview Setup] Preview layer created: +\(Date().timeIntervalSince(startTime))s")
        
        // 2. 在主线程设置UI
        DispatchQueue.main.async { [weak self] in
            guard let self = self else { return }
            
            previewLayer.videoGravity = .resizeAspectFill
            previewLayer.frame = view.bounds
            view.layer.insertSublayer(previewLayer, at: 0)
            self.previewLayer = previewLayer
            self.isPreviewLayerSetup = true
            print("⏱️ [Preview Setup] Preview layer configured: +\(Date().timeIntervalSince(startTime))s")
            
            // 3. 在串行会话队列上启动会话
            self.sessionQueue.async { [weak self] in
                guard let self = self else { return }
                if !self.isSessionRunning {
                    print("⏱️ [Preview Setup] Starting session: +\(Date().timeIntervalSince(startTime))s")
                    self.session.startRunning()
                    self.isSessionRunning = true
                    print("⏱️ [Preview Setup] Session started: +\(Date().timeIntervalSince(startTime))s")
                    
                    // 确保会话启动后再次检查分辨率
                    DispatchQueue.main.async { [weak self] in
                        guard let self = self else { return }
                        if self.resolution.width == 0 || self.resolution.height == 0,
                           let device = self.videoInput?.device {
                            let maxResolution = device.activeFormat.highResolutionStillImageDimensions
                            let maxSize = min(CGFloat(maxResolution.width), CGFloat(maxResolution.height))
                            
                            // 根据当前比例模式设置分辨率
                            let ratioMode = SCCameraSettingsManager.shared.ratioMode
                            let targetSize: CGSize
                            
                            switch ratioMode {
                            case 0: // 4:3
                                targetSize = CGSize(width: maxSize * 0.75, height: maxSize)
                            case 1: // 1:1
                                targetSize = CGSize(width: maxSize, height: maxSize)
                            case 2: // 16:9
                                targetSize = CGSize(width: maxSize * 0.5625, height: maxSize)
                            default:
                                targetSize = CGSize(width: maxSize * 0.75, height: maxSize)
                            }
                            
                            print("  [Preview Setup] 根据比例模式[\(ratioMode)]设置分辨率: \(targetSize.width) x \(targetSize.height)")
                            self.resolution = targetSize
                        }
                        print("⏱️ [Preview Setup] Setup completed: +\(Date().timeIntervalSince(startTime))s")
                        completion?()
                    }
                }
            }
        }
    }

    // MARK: - Focus Methods
    private func loadFocusSettings() {
        let settings = SCCameraSettingsManager.shared
        focusMode = settings.focusMode
        
        if settings.isFocusLocked {
            lockFocus()
        }
    }

    // MARK: - Session Setup
    // MARK: - Session Control
    func startSession() {
        start()
    }
    
    func stopSession() {
        stop()
    }

    // MARK: - 变焦
    
    /// 最长光学焦段之外允许的数码变焦倍数。
    /// 设备本身能给到很夸张的倍率（三摄 maxAvailable 达 123），
    /// 全部放开画质不可用，这里给一个有意义的裁切余量
    private static let digitalZoomHeadroom: CGFloat = 4.0
    
    /// UI 倍率与设备 videoZoomFactor 的换算基准。
    /// 含超广角的虚拟设备上 videoZoomFactor = 1.0 就是超广角（UI 记作 0.5x），
    /// 切到广角的那个档位即为基准，因此 UI 倍率 = videoZoomFactor / zoomBaseFactor。
    private(set) var zoomBaseFactor: CGFloat = 1.0
    private(set) var minDisplayZoom: CGFloat = 1.0
    private(set) var maxDisplayZoom: CGFloat = 1.0
    /// 可用的标准倍率档位，对应镜头选择按钮
    private(set) var displayZoomStops: [CGFloat] = [1.0]
    
    /// 当前 UI 倍率
    var displayZoom: CGFloat {
        guard let device = captureDeviceInput?.device else { return 1.0 }
        return device.videoZoomFactor / zoomBaseFactor
    }
    
    /// 设置 UI 倍率，返回钳制后的实际值
    /// - Parameter ramp: 是否平滑过渡（点击档位按钮时使用，捏合时应直接跟手）
    @discardableResult
    func setDisplayZoom(_ zoom: CGFloat, ramp: Bool = false) -> CGFloat {
        guard let device = captureDeviceInput?.device else { return 1.0 }
        let clamped = min(max(zoom, minDisplayZoom), maxDisplayZoom)
        let target = clamped * zoomBaseFactor
        
        do {
            try device.lockForConfiguration()
            if ramp {
                device.ramp(toVideoZoomFactor: target, withRate: 12.0)
            } else {
                if device.isRampingVideoZoom { device.cancelVideoZoomRamp() }
                device.videoZoomFactor = target
            }
            device.unlockForConfiguration()
            print("  [Zoom] 请求 \(zoom)x -> 钳制 \(clamped)x -> factor \(target) | 设备 \(device.localizedName) 实际 factor=\(device.videoZoomFactor) 基准=\(zoomBaseFactor) 范围=[\(device.minAvailableVideoZoomFactor), \(device.maxAvailableVideoZoomFactor)]")
        } catch {
            print("⚠️ [Zoom] 设置倍率失败: \(error.localizedDescription)")
        }
        return clamped
    }
    
    /// 输入设备变化后重新计算可用倍率范围与档位
    /// 一种可激活的后置镜头形态。
    /// 虚拟多摄支持 0.5~3x 连续变焦但不支持自定义曝光；
    /// 物理单摄反之。手动快门时在两者间调度，兼顾两种能力。
    struct LensOption {
        let device: AVCaptureDevice
        /// 该设备 videoZoomFactor == 1.0 时对应的 UI 倍率
        let nativeDisplayZoom: CGFloat
        let isVirtual: Bool
        var supportsManualExposure: Bool { device.isExposureModeSupported(.custom) }
    }
    
    private(set) var virtualLens: LensOption?
    private(set) var physicalLenses: [LensOption] = []
    private(set) var activeLens: LensOption?
    /// 是否为了手动快门而切到了物理镜头
    private(set) var isManualExposureActive = false
    /// 手动模式下当前生效的快门速度（秒），供换镜头后重新应用
    private var manualShutterValue: Float = 0
    
    /// 探测当前摄像头的镜头拓扑，倍率一律以广角镜头为 1x 基准推导，
    /// 不对任何机型做硬编码假设：
    /// - 有虚拟多摄时，用它的 switchOver 档位精确换算各组成镜头的原生倍率
    /// - 没有虚拟多摄时，退回逐颗发现物理镜头，用视场角推导倍率
    /// - 只有一颗镜头时退化为 [1x]
    private func discoverLensTopology(from device: AVCaptureDevice) {
        let constituents = device.constituentDevices
        
        if constituents.count >= 2 {
            let switchOvers = device.virtualDeviceSwitchOverVideoZoomFactors.map { CGFloat(truncating: $0) }
            // 各组成镜头在虚拟设备 factor 空间中的原生位置：第一颗为 1.0，其余为对应切换点
            var nativeFactors: [CGFloat] = [1.0]
            nativeFactors.append(contentsOf: switchOvers)
            
            if nativeFactors.count >= constituents.count {
                // 以广角为 1x 基准——iOS 上所有机型的「1x」都定义为广角镜头
                let wideIndex = constituents.firstIndex { $0.deviceType == .builtInWideAngleCamera } ?? 0
                let wideFactor = nativeFactors[wideIndex]
                let virtualNative = 1.0 / wideFactor
                
                virtualLens = LensOption(device: device, nativeDisplayZoom: virtualNative, isVirtual: true)
                physicalLenses = constituents.enumerated().map { index, dev in
                    LensOption(device: dev,
                               nativeDisplayZoom: nativeFactors[index] / wideFactor,
                               isVirtual: false)
                }
                activeLens = virtualLens
                displayZoomStops = physicalLenses.map { $0.nativeDisplayZoom }.sorted()
                logTopology(device)
                return
            }
        }
        
        // 单颗镜头：尝试逐颗发现同侧的其他物理镜头，仍可用换镜头覆盖多个焦段
        let position = device.position
        let discovered = AVCaptureDevice.DiscoverySession(
            deviceTypes: [.builtInUltraWideCamera, .builtInWideAngleCamera, .builtInTelephotoCamera],
            mediaType: .video,
            position: position).devices
        
        virtualLens = nil
        if discovered.count >= 2,
           let wide = discovered.first(where: { $0.deviceType == .builtInWideAngleCamera }) {
            // 无虚拟设备可参照，用视场角相对广角推导原生倍率
            let wideHalfTan = tan(CGFloat(wide.activeFormat.videoFieldOfView) * .pi / 360)
            physicalLenses = discovered.map { dev in
                let halfTan = tan(CGFloat(dev.activeFormat.videoFieldOfView) * .pi / 360)
                let native = halfTan > 0 ? wideHalfTan / halfTan : 1.0
                return LensOption(device: dev,
                                  nativeDisplayZoom: (native * 10).rounded() / 10,
                                  isVirtual: false)
            }.sorted { $0.nativeDisplayZoom < $1.nativeDisplayZoom }
        } else {
            physicalLenses = [LensOption(device: device, nativeDisplayZoom: 1.0, isVirtual: false)]
        }
        
        activeLens = physicalLenses.first(where: { $0.device === device })
            ?? physicalLenses.first(where: { $0.nativeDisplayZoom == 1.0 })
            ?? physicalLenses.first
        displayZoomStops = physicalLenses.map { $0.nativeDisplayZoom }.sorted()
        logTopology(device)
    }
    
    private func logTopology(_ device: AVCaptureDevice) {
        let desc = physicalLenses
            .map { "\($0.device.localizedName)@\($0.nativeDisplayZoom)x(manual=\($0.supportsManualExposure))" }
            .joined(separator: ", ")
        print("  [Lens] 虚拟=\(virtualLens?.device.localizedName ?? "无")；物理镜头=\(desc)")
    }
    
    /// 切到某个标准档位。虚拟设备覆盖得到就平滑变焦，
    /// 否则（手动快门形态、或机型本就没有虚拟多摄）换到对应的物理镜头
    func selectZoomStop(_ stop: CGFloat, completion: ((CGFloat) -> Void)? = nil) {
        let canZoomDirectly = (activeLens?.isVirtual ?? false)
            && stop >= minDisplayZoom - 0.001 && stop <= maxDisplayZoom + 0.001
        
        if canZoomDirectly {
            let applied = setDisplayZoom(stop, ramp: true)
            completion?(applied)
            return
        }
        
        let candidates = isManualExposureActive
            ? physicalLenses.filter { $0.supportsManualExposure }
            : physicalLenses
        guard let lens = candidates.last(where: { $0.nativeDisplayZoom <= stop + 0.001 }) ?? candidates.first else {
            let applied = setDisplayZoom(stop, ramp: true)
            completion?(applied)
            return
        }
        activateLens(lens, targetDisplayZoom: stop) { [weak self] in
            completion?(self?.displayZoom ?? stop)
        }
    }
    
    /// 按当前激活镜头刷新可用倍率范围。displayZoom = videoZoomFactor × nativeDisplayZoom
    private func updateZoomCapabilities(for lens: LensOption) {
        zoomBaseFactor = 1.0 / lens.nativeDisplayZoom
        minDisplayZoom = lens.device.minAvailableVideoZoomFactor * lens.nativeDisplayZoom
        
        // 上限 = 设备硬上限 与「最长光学焦段 × 数码余量」取小，二者都由机型决定
        let longestOptical = displayZoomStops.last ?? 1.0
        let deviceMax = lens.device.maxAvailableVideoZoomFactor * lens.nativeDisplayZoom
        maxDisplayZoom = min(deviceMax, longestOptical * Self.digitalZoomHeadroom)
        print("  [Zoom] 激活 \(lens.device.localizedName) 原生\(lens.nativeDisplayZoom)x 基准\(zoomBaseFactor) 范围 \(minDisplayZoom)~\(maxDisplayZoom) 档位 \(displayZoomStops)")
    }
    
    /// 选出支持手动曝光、且原生倍率不超过目标倍率的最大者——优先用光学而非缩小裁切
    func preferredPhysicalLens(for displayZoom: CGFloat) -> LensOption? {
        let usable = physicalLenses.filter { $0.supportsManualExposure }
        guard !usable.isEmpty else { return nil }
        return usable.last(where: { $0.nativeDisplayZoom <= displayZoom + 0.001 }) ?? usable.first
    }
    
    /// 切换实际捕获设备并尽量保持取景倍率；手动模式下会重新下发快门速度
    func activateLens(_ lens: LensOption, targetDisplayZoom: CGFloat, completion: (() -> Void)? = nil) {
        sessionQueue.async { [weak self] in
            guard let self = self else { return }
            
            if self.activeLens?.device === lens.device {
                self.setDisplayZoom(targetDisplayZoom)
                DispatchQueue.main.async { completion?() }
                return
            }
            
            self.session.beginConfiguration()
            do {
                let input = try AVCaptureDeviceInput(device: lens.device)
                for existing in self.session.inputs { self.session.removeInput(existing) }
                guard self.session.canAddInput(input) else {
                    self.session.commitConfiguration()
                    print("⚠️ [Lens] 无法激活 \(lens.device.localizedName)")
                    DispatchQueue.main.async { completion?() }
                    return
                }
                self.session.addInput(input)
                self.captureDeviceInput = input
                self.videoInput = input
                self.activeLens = lens
                if let connection = self.photoOutput?.connection(with: .video),
                   connection.isVideoOrientationSupported {
                    connection.videoOrientation = .portrait
                }
            } catch {
                self.session.commitConfiguration()
                print("⚠️ [Lens] 激活失败: \(error.localizedDescription)")
                DispatchQueue.main.async { completion?() }
                return
            }
            self.session.commitConfiguration()
            
            self.enableSubjectAreaMonitoring(for: lens.device)
            self.updateZoomCapabilities(for: lens)
            self.setDisplayZoom(targetDisplayZoom)
            DispatchQueue.main.async { completion?() }
        }
    }

    // MARK: - Flash Control
    func setFlashMode(_ mode: AVCaptureDevice.FlashMode) -> Bool {
        guard let device = captureDeviceInput?.device else { return false }
        
        do {
            try device.lockForConfiguration()
            if device.hasFlash && device.isFlashAvailable {
                device.flashMode = mode
                device.unlockForConfiguration()
                return true
            } else {
                device.unlockForConfiguration()
                return false
            }
        } catch {
            print("设置闪光灯失败: \(error)")
            return false
        }
    }
    
    var isFlashAvailable: Bool {
        guard let device = captureDeviceInput?.device else { return false }
        return device.hasFlash && device.isFlashAvailable
    }
    
    var currentFlashMode: AVCaptureDevice.FlashMode? {
        return captureDeviceInput?.device.flashMode
    }

    public func setWhiteBalanceMode(_ state: SCWhiteBalanceState) -> Bool {
        guard let device = captureDeviceInput?.device else { return false }
        
        do {
            try device.lockForConfiguration()
            
            switch state {
            case .auto:
                if device.isWhiteBalanceModeSupported(.continuousAutoWhiteBalance) {
                    device.whiteBalanceMode = .continuousAutoWhiteBalance
                    print("设置自动白平衡模式成功")
                } else {
                    print("设备不支持自动白平衡模式")
                    device.unlockForConfiguration()
                    return false
                }
                
            case .sunny, .cloudy, .fluorescent, .incandescent:
                if device.isWhiteBalanceModeSupported(.locked) {
                    device.whiteBalanceMode = .locked
                    let temperatureAndTint = AVCaptureDevice.WhiteBalanceTemperatureAndTintValues(
                        temperature: state.temperature,
                        tint: state.tint
                    )
                    let gains = device.deviceWhiteBalanceGains(for: temperatureAndTint)
                    let normalizedGains = self.normalizeWhiteBalanceGains(gains, for: device)
                    device.setWhiteBalanceModeLocked(with: normalizedGains)
                    print("设置白平衡模式成功：\(state.title)")
                } else {
                    print("设备不支持锁定白平衡模式")
                    device.unlockForConfiguration()
                    return false
                }
            }
            
            device.unlockForConfiguration()
            return true
        } catch {
            print("设置白平衡模式失败: \(error.localizedDescription)")
            return false
        }
    }
    
    // 辅助方法：确保白平衡增益值在设备支持的范围内
    private func normalizeWhiteBalanceGains(_ gains: AVCaptureDevice.WhiteBalanceGains, for device: AVCaptureDevice) -> AVCaptureDevice.WhiteBalanceGains {
        var normalizedGains = gains
        
        // 确保每个增益值都在设备支持的范围内
        let minGain: Float = 1.0  // 最小增益值通常为 1.0
        let maxGain: Float = device.maxWhiteBalanceGain
        
        normalizedGains.redGain = min(max(gains.redGain, minGain), maxGain)
        normalizedGains.greenGain = min(max(gains.greenGain, minGain), maxGain)
        normalizedGains.blueGain = min(max(gains.blueGain, minGain), maxGain)
        
        return normalizedGains
    }

    // MARK: - Camera Settings
    public func setExposure(_ value: Float) -> Bool {
        guard let device = captureDeviceInput?.device else { return false }

        do {
            try device.lockForConfiguration()
            
            // 首先切换到自动曝光模式
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
                
                // 获取设备支持的曝光范围
                let minExposure = device.minExposureTargetBias
                let maxExposure = device.maxExposureTargetBias
                
                // 将输入值 (-2.0 到 +2.0) 映射到设备支持的范围
                let normalizedValue = (value + 2.0) / 4.0  // 将 -2.0~2.0 映射到 0~1
                let exposureValue = minExposure + (maxExposure - minExposure) * normalizedValue
                
                // 确保值在设备支持的范围内
                let clampedValue = min(max(exposureValue, minExposure), maxExposure)
                
                // 应用曝光值
                device.setExposureTargetBias(clampedValue)
                print("  [Exposure] 设置曝光值：\(clampedValue) (原始值：\(value))")
                print("  [Exposure] 设备支持范围：[\(minExposure), \(maxExposure)]")
                
                // 等待曝光调整生效
                device.exposurePointOfInterest = CGPoint(x: 0.5, y: 0.5)
            } else {
                print("⚠️ [Exposure] 设备不支持自动曝光模式")
                device.unlockForConfiguration()
                return false
            }
            
            device.unlockForConfiguration()
            return true
        } catch {
            print("⚠️ [Exposure] 设置曝光值失败: \(error.localizedDescription)")
            return false
        }
    }
    
    public func setISO(_ value: Float) -> Bool {
        guard let device = captureDeviceInput?.device else { return false }
        
        do {
            try device.lockForConfiguration()
            
            if value == 0 {
                // Auto ISO
                if device.isExposureModeSupported(.continuousAutoExposure) {
                    device.exposureMode = .continuousAutoExposure
                    print("设置 ISO 为自动模式")
                } else {
                    print("设备不支持自动 ISO 模式")
                    device.unlockForConfiguration()
                    return false
                }
            } else {
                // Manual ISO
                if device.isExposureModeSupported(.custom) {
                    device.exposureMode = .custom
                    let isoValue = min(max(value, device.activeFormat.minISO), device.activeFormat.maxISO)
                    device.setExposureModeCustom(duration: device.exposureDuration, iso: isoValue)
                    print("设置 ISO 值为：\(isoValue)")
                } else {
                    print("设备不支持自定义 ISO 模式")
                    device.unlockForConfiguration()
                    return false
                }
            }
            
            device.unlockForConfiguration()
            return true
        } catch {
            print("设置 ISO 失败: \(error.localizedDescription)")
            return false
        }
    }

    // MARK: - Focus Mode
    public private(set) var focusMode: SCFocusMode = .continuous {
        didSet {
            updateFocusMode()
            // 保存设置
            SCCameraSettingsManager.shared.focusMode = focusMode
        }
    }
    
    public private(set) var focusState: SCFocusState = .focused {
        didSet {
            // 通知代理焦点状态变化
            if let delegate = self.delegate {
                delegate.didChangeValue(session: self, value: focusState, key: "focusState")
            }
            
            // 更新对焦锁定状态
            if focusState == .locked {
                SCCameraSettingsManager.shared.isFocusLocked = true
            } else if focusState == .focused && focusMode != .locked {
                SCCameraSettingsManager.shared.isFocusLocked = false
            }
        }
    }
    
    private func updateFocusMode() {
        guard let device = captureDeviceInput?.device else { return }
        
        do {
            try device.lockForConfiguration()
            
            switch focusMode {
            case .auto:
                if device.isFocusModeSupported(.autoFocus) {
                    device.focusMode = .autoFocus
                }
            case .continuous:
                if device.isFocusModeSupported(.continuousAutoFocus) {
                    device.focusMode = .continuousAutoFocus
                }
            case .locked:
                if device.isFocusModeSupported(.locked) {
                    device.focusMode = .locked
                }
            case .manual:
                // 手动对焦模式将在后续实现
                break
            }
            
            device.unlockForConfiguration()
        } catch {
            print("⚠️ [Focus] 更新对焦模式失败: \(error.localizedDescription)")
        }
    }

    // MARK: - Shutter Speed Control
    /// 诊断：打印当前设备及其组成镜头的曝光能力，用于确认虚拟多摄是否支持手动快门
    public func logExposureCapabilities(_ tag: String) {
        guard let device = captureDeviceInput?.device else {
            print("  [ExposureCap][\(tag)] 无设备")
            return
        }
        let fmt = device.activeFormat
        print("  [ExposureCap][\(tag)] \(device.localizedName) type=\(device.deviceType.rawValue) 会话运行中=\(session.isRunning)")
        print("  [ExposureCap][\(tag)] custom=\(device.isExposureModeSupported(.custom)) " +
              "locked=\(device.isExposureModeSupported(.locked)) " +
              "contAuto=\(device.isExposureModeSupported(.continuousAutoExposure)) " +
              "当前模式=\(device.exposureMode.rawValue)")
        print("  [ExposureCap][\(tag)] 曝光时长 [\(CMTimeGetSeconds(fmt.minExposureDuration)), \(CMTimeGetSeconds(fmt.maxExposureDuration))] " +
              "ISO [\(fmt.minISO), \(fmt.maxISO)] 当前 dur=\(CMTimeGetSeconds(device.exposureDuration)) iso=\(device.iso)")
        let customFormats = device.formats.filter { $0.isVideoBinned == false }.count
        print("  [ExposureCap][\(tag)] 共 \(device.formats.count) 个格式，当前格式 \(fmt.formatDescription.dimensions.width)x\(fmt.formatDescription.dimensions.height)，非binned \(customFormats)")
        for c in device.constituentDevices {
            print("  [ExposureCap][\(tag)] 组成镜头 \(c.localizedName) type=\(c.deviceType.rawValue) custom=\(c.isExposureModeSupported(.custom))")
        }
    }
    
    /// 设备支持的曝光时长范围（秒）。不支持自定义曝光时返回 nil
    public var supportedExposureDurationRange: ClosedRange<Float>? {
        guard let device = captureDeviceInput?.device,
              device.isExposureModeSupported(.custom) else { return nil }
        let minSeconds = Float(CMTimeGetSeconds(device.activeFormat.minExposureDuration))
        let maxSeconds = Float(CMTimeGetSeconds(device.activeFormat.maxExposureDuration))
        return minSeconds...maxSeconds
    }
    
    /// 设置快门速度（曝光时长）。value 为秒，0 表示回到自动曝光。
    ///
    /// 虚拟多摄不支持自定义曝光（真机实测：三摄 custom=false，三颗物理镜头各自 custom=true），
    /// 因此手动档会自动切到与当前倍率匹配的物理镜头，回到自动档再切回虚拟设备恢复连续变焦。
    /// - Parameter completion: 主线程回调 (是否生效, 设备实际生效的曝光时长秒数；自动档为 0)
    public func setShutterSpeed(_ value: Float, completion: ((Bool, Float) -> Void)? = nil) {
        let finish: (Bool, Float) -> Void = { success, applied in
            if Thread.isMainThread {
                completion?(success, applied)
            } else {
                DispatchQueue.main.async { completion?(success, applied) }
            }
        }
        
        // 自动档：回到虚拟设备，恢复 0.5~3x 连续变焦
        guard value > 0 else {
            manualShutterValue = 0
            let wasManual = isManualExposureActive
            isManualExposureActive = false
            
            if wasManual, let virtual = virtualLens, activeLens?.device !== virtual.device {
                let zoom = displayZoom
                activateLens(virtual, targetDisplayZoom: zoom) { [weak self] in
                    self?.applyContinuousAutoExposure()
                    finish(true, 0)
                }
            } else {
                applyContinuousAutoExposure()
                finish(true, 0)
            }
            return
        }
        
        manualShutterValue = value
        
        // 当前设备已支持自定义曝光，直接下发
        if let device = captureDeviceInput?.device, device.isExposureModeSupported(.custom) {
            isManualExposureActive = !(activeLens?.isVirtual ?? true)
            applyCustomExposure(value, on: device, completion: finish)
            return
        }
        
        // 否则切到支持手动曝光的物理镜头，并尽量保持当前取景倍率
        let zoom = displayZoom
        guard let target = preferredPhysicalLens(for: zoom) else {
            print("⚠️ [Shutter Speed] 无可用于手动曝光的镜头")
            finish(false, 0)
            return
        }
        print("  [Shutter Speed] 当前设备不支持手动曝光，切换到 \(target.device.localizedName)")
        isManualExposureActive = true
        activateLens(target, targetDisplayZoom: zoom) { [weak self] in
            guard let self = self, let device = self.captureDeviceInput?.device else {
                finish(false, 0)
                return
            }
            self.applyCustomExposure(value, on: device, completion: finish)
        }
    }
    
    private func applyContinuousAutoExposure() {
        guard let device = captureDeviceInput?.device else { return }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            if device.isExposureModeSupported(.continuousAutoExposure) {
                device.exposureMode = .continuousAutoExposure
            }
            print("  [Shutter Speed] 已切换到自动曝光")
        } catch {
            print("  [Shutter Speed] 恢复自动曝光失败: \(error.localizedDescription)")
        }
    }
    
    private func applyCustomExposure(_ value: Float, on device: AVCaptureDevice,
                                     completion: @escaping (Bool, Float) -> Void) {
        guard device.isExposureModeSupported(.custom) else {
            completion(false, 0)
            return
        }
        do {
            try device.lockForConfiguration()
            defer { device.unlockForConfiguration() }
            
            let minDuration = device.activeFormat.minExposureDuration
            let maxDuration = device.activeFormat.maxExposureDuration
            let requested = CMTimeMakeWithSeconds(Float64(value), preferredTimescale: 1_000_000)
            let duration = min(max(requested, minDuration), maxDuration)
            
            // 保留当前 ISO：快门与 ISO 是两个独立的工具，
            // 强制取 minISO 会冲掉用户的 ISO 设置，高速快门下画面还会几乎全黑
            let iso = min(max(device.iso, device.activeFormat.minISO), device.activeFormat.maxISO)
            
            // 以显式钳制后的值为准：格式的 min/maxExposureDuration 才是权威能力边界。
            // 回调瞬间读 device.exposureDuration 拿到的往往是过渡中的中间值，
            // 据此判断会误报「设备不支持」
            let effective = Float(CMTimeGetSeconds(duration))
            device.exposureMode = .custom
            device.setExposureModeCustom(duration: duration, iso: iso) { _ in
                print("  [Shutter Speed] \(device.localizedName) 请求 \(value)s -> 采用 \(effective)s " +
                      "(瞬时读回 \(CMTimeGetSeconds(device.exposureDuration))s, ISO \(device.iso))")
                completion(true, effective)
            }
        } catch {
            print("  [Shutter Speed] 设置失败: \(error.localizedDescription)")
            completion(false, 0)
        }
    }

}
