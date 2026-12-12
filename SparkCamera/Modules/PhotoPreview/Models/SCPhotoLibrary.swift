import Photos
import UniformTypeIdentifiers

enum SCPhotoLibrary {
    /// A capture and its RAW companion belong to one asset. An edit is always a new JPEG.
    static func save(_ source: SCPhotoSource, edit: SCEditHistory.Edit, completion: @escaping (Result<Void, Error>) -> Void) {
        func finish(_ result: Result<Void, Error>) {
            DispatchQueue.main.async { completion(result) }
        }
        PHPhotoLibrary.requestAuthorization(for: .addOnly) { status in
            guard status == .authorized || status == .limited else {
                finish(.failure(SCError.photoAccess))
                return
            }
            SCImageRenderer.exportQueue.async {
                do {
                    let jpeg = try autoreleasepool { try SCImageRenderer.jpeg(source, parameters: edit.parameters) }
                    let name = "Spark-" + UUID().uuidString
                    PHPhotoLibrary.shared().performChanges {
                        let request = PHAssetCreationRequest.forAsset()
                        let jpgOptions = PHAssetResourceCreationOptions()
                        jpgOptions.originalFilename = name + ".jpg"
                        jpgOptions.uniformTypeIdentifier = UTType.jpeg.identifier
                        request.addResource(with: .photo, data: jpeg, options: jpgOptions)
                        if let raw = source.raw, edit.isOriginal {
                            let rawOptions = PHAssetResourceCreationOptions()
                            rawOptions.originalFilename = name + ".dng"
                            rawOptions.uniformTypeIdentifier = UTType(filenameExtension: "dng")?.identifier
                            request.addResource(with: .alternatePhoto, data: raw, options: rawOptions)
                        }
                    } completionHandler: { success, error in
                        if success { finish(.success(())) }
                        else { finish(.failure(error ?? SCError.error("相册写入失败，请重试。"))) }
                    }
                } catch { finish(.failure(error)) }
            }
        }
    }
}
