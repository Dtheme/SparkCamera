import Photos
import UniformTypeIdentifiers
import UIKit

enum SCPhotoLibrary {
    typealias Completion = (Result<Int64, Error>) -> Void

    /// Keep a paired RAW in the same asset. A recovered standalone DNG must
    /// never be submitted twice, or mislabeled as a JPEG.
    struct Resources {
        let primary: Data
        let type: UTType
        let alternateDNG: Data?

        init(source: SCPhotoSource, edit: SCEditHistory.Edit?, options: SCExportOptions = .init()) throws {
            try self.init(session: SCExportSession(source), edit: edit, options: options)
        }

        init(session: SCExportSession, edit: SCEditHistory.Edit?, options: SCExportOptions) throws {
            let source = session.source
            if let edit, !source.isRawOnly || !options.preservesCapture(source, edit) {
                primary = try session.encode(edit, options)
                type = options.format.contentType
                alternateDNG = options.preservesCapture(source, edit) ? source.raw : nil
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

    /// A nil edit requests the untouched original, even if the preview could not be decoded.
    static func save(_ session: SCExportSession, edit: SCEditHistory.Edit?, options: SCExportOptions,
                     completion: @escaping Completion) {
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            DispatchQueue.main.async {
                guard status == .authorized || status == .limited else {
                    completion(.failure(SCError.photoAccess))
                    return
                }
                let task = SaveTask()
                func finish(_ result: Result<Int64, Error>) {
                    DispatchQueue.main.async {
                        task.end()
                        completion(result)
                    }
                }
                SCImageRenderer.exportQueue.async {
                    do {
                        let resources = try autoreleasepool {
                            try Resources(session: session, edit: edit, options: options)
                        }
                        let bytes = Int64(resources.primary.count) + Int64(resources.alternateDNG?.count ?? 0)
                        PHPhotoLibrary.shared().performChanges {
                            resources.createAsset()
                        } completionHandler: { success, error in
                            if success { finish(.success(bytes)) }
                            else { finish(.failure(error ?? SCError.error("相册写入失败，请重试。"))) }
                        }
                    } catch { finish(.failure(error)) }
                }
            }
        }
    }

    /// Give an in-progress export time to finish when the user locks the screen.
    /// Both expiration and normal completion end the assertion on the main thread.
    final class SaveTask {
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
