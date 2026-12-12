import Photos
import UniformTypeIdentifiers
import UIKit

enum SCPhotoLibrary {
    typealias Completion = (Result<Void, Error>) -> Void

    /// Keep a paired RAW in the same asset. A recovered standalone DNG must
    /// never be submitted twice, or mislabeled as a JPEG.
    struct Resources {
        let primary: Data
        let type: UTType
        let alternateDNG: Data?

        init(source: SCPhotoSource, edit: SCEditHistory.Edit?) throws {
            if let edit, !source.isRawOnly || !edit.isOriginal {
                primary = try SCImageRenderer.jpeg(source, parameters: edit.parameters, framing: edit.framing)
                type = .jpeg
                alternateDNG = edit.isOriginal ? source.raw : nil
            } else {
                primary = source.data
                type = source.contentType
                alternateDNG = source.isRawOnly ? nil : source.raw
            }
        }

        func createAsset() {
            let request = PHAssetCreationRequest.forAsset()
            let name = "Spark-" + UUID().uuidString
            func options(_ contentType: UTType) -> PHAssetResourceCreationOptions {
                let options = PHAssetResourceCreationOptions()
                let ext = contentType == SCPhotoSource.dng ? "dng" : contentType.preferredFilenameExtension
                if let ext { options.originalFilename = name + "." + ext }
                if #available(iOS 26, *) { options.contentType = contentType }
                else { options.uniformTypeIdentifier = contentType.identifier }
                return options
            }
            request.addResource(with: .photo, data: primary, options: options(type))
            if let alternateDNG {
                request.addResource(with: .alternatePhoto, data: alternateDNG, options: options(SCPhotoSource.dng))
            }
        }
    }

    static func save(_ source: SCPhotoSource, edit: SCEditHistory.Edit, completion: @escaping Completion) {
        write(source, edit: edit, completion: completion)
    }

    /// Explicit recovery path: no preview, crop, filter or format conversion.
    static func saveOriginal(_ source: SCPhotoSource, completion: @escaping Completion) {
        write(source, edit: nil, completion: completion)
    }

    private static func write(_ source: SCPhotoSource, edit: SCEditHistory.Edit?, completion: @escaping Completion) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    completion(.failure(SCError.photoAccess))
                    return
                }
                let task = SaveTask()
                func finish(_ result: Result<Void, Error>) {
                    DispatchQueue.main.async {
                        task.end()
                        completion(result)
                    }
                }
                SCImageRenderer.exportQueue.async {
                    do {
                        let resources = try autoreleasepool { try Resources(source: source, edit: edit) }
                        PHPhotoLibrary.shared().performChanges {
                            resources.createAsset()
                        } completionHandler: { success, error in
                            if success { finish(.success(())) }
                            else { finish(.failure(error ?? SCError.error("相册写入失败，请重试。"))) }
                        }
                    } catch { finish(.failure(error)) }
                }
            }
        }
    }

    /// Give an in-progress export time to finish when the user locks the screen.
    /// Both expiration and normal completion end the assertion on the main thread.
    private final class SaveTask {
        private var id: UIBackgroundTaskIdentifier = .invalid

        init() {
            id = UIApplication.shared.beginBackgroundTask(withName: "保存照片") { [weak self] in
                self?.end()
            }
        }

        func end() {
            guard id != .invalid else { return }
            UIApplication.shared.endBackgroundTask(id)
            id = .invalid
        }
    }
}
