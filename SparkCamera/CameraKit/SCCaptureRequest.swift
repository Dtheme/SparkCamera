import AVFoundation

/// A delegate owns exactly one shutter release. AVFoundation may deliver RAW and JPEG in either order.
final class SCCaptureRequest: NSObject, AVCapturePhotoCaptureDelegate {
    private var jpeg: Data?
    private var raw: Data?
    private var processingError: Error?
    private let aspect: CGFloat
    private let expectsRaw: Bool
    private let completion: (Result<SCPhotoSource, Error>) -> Void

    init(aspect: CGFloat, expectsRaw: Bool, completion: @escaping (Result<SCPhotoSource, Error>) -> Void) {
        self.aspect = aspect
        self.expectsRaw = expectsRaw
        self.completion = completion
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishProcessingPhoto photo: AVCapturePhoto, error: Error?) {
        if let error { processingError = error; return }
        if photo.isRawPhoto { raw = photo.fileDataRepresentation() }
        else { jpeg = photo.fileDataRepresentation() }
    }

    func photoOutput(_ output: AVCapturePhotoOutput, didFinishCaptureFor resolvedSettings: AVCaptureResolvedPhotoSettings, error: Error?) {
        completion(Result {
            if let error { throw error }
            guard let jpeg else { throw processingError ?? SCError.error("没有收到照片，请重新拍摄。") }
            if expectsRaw && raw == nil { throw processingError ?? SCError.error("未能获取 DNG，请切换镜头或改用 JPEG。") }
            return try SCPhotoSource(data: jpeg, raw: raw, aspect: aspect)
        })
    }
}
