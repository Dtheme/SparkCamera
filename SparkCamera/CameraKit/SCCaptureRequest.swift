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
        let pixels = resolvedSettings.rawPhotoDimensions
        let rawSize = CGSize(width: Int(pixels.width), height: Int(pixels.height))
        completion(Result {
            try Self.resolve(jpeg: jpeg, raw: raw, rawSize: rawSize, aspect: aspect,
                             expectsRaw: expectsRaw, error: error ?? processingError)
        })
    }

    /// A terminal AVError can describe just one member of the pair. Preserve the
    /// usable representation even when the other callback or overall request failed.
    static func resolve(jpeg: Data?, raw: Data?, rawSize: CGSize, aspect: CGFloat,
                        expectsRaw: Bool, error: Error?) throws -> SCPhotoSource {
        let dng = raw.flatMap { $0.isEmpty ? nil : $0 }
        if let jpeg {
            let warning: String?
            if expectsRaw && dng == nil { warning = "未能获取 DNG，本次仅保留 JPEG。" }
            else if error != nil { warning = "拍摄过程出现异常，已保留可用的照片，请检查画面。" }
            else { warning = nil }
            if let source = try? SCPhotoSource(data: jpeg, raw: dng, aspect: aspect, captureWarning: warning),
               source.isJPEG {
                return source
            }
        }
        if let dng {
            return SCPhotoSource(recoveredDNG: dng, rawSize: rawSize, aspect: aspect)
        }
        throw error ?? SCError.error("没有收到有效照片，请重新拍摄。")
    }
}
