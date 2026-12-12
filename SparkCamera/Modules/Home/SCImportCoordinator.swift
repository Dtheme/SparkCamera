import UIKit
import PhotosUI
import UniformTypeIdentifiers

/// The system picker owns access. Copy the selected asset while its temporary URL is valid.
final class SCImportCoordinator: NSObject, PHPickerViewControllerDelegate {
    private var token: UUID?
    private var progress: Progress?
    var loading: Bool { token != nil }
    var onLoading: ((Bool) -> Void)?
    var onResult: ((Result<SCPhotoSource, Error>) -> Void)?

    func present(from host: UIViewController) {
        guard !loading, host.presentedViewController == nil else { return }
        var options = PHPickerConfiguration()
        options.selectionLimit = 1
        options.filter = .images
        options.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: options)
        picker.delegate = self
        picker.modalPresentationStyle = .fullScreen
        host.present(picker, animated: !UIAccessibility.isReduceMotionEnabled)
    }

    func cancel() {
        guard loading else { return }
        token = nil
        progress?.cancel()
        progress = nil
        onLoading?(false)
    }

    func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
        guard let provider = results.first?.itemProvider else {
            picker.dismiss(animated: !UIAccessibility.isReduceMotionEnabled)
            return
        }
        let id = UUID()
        token = id
        onLoading?(true)
        picker.dismiss(animated: !UIAccessibility.isReduceMotionEnabled) { [weak self] in
            guard let self, self.token == id else { return }
            self.progress = provider.loadFileRepresentation(forTypeIdentifier: UTType.image.identifier) { [weak self] url, error in
                let result = Result { () throws -> SCPhotoSource in
                    guard let url else { throw error ?? SCError.error("无法读取所选的照片。") }
                    return try SCPhotoSource(data: Data(contentsOf: url, options: .mappedIfSafe))
                }
                DispatchQueue.main.async {
                    guard let self, self.token == id else { return }
                    self.token = nil
                    self.progress = nil
                    self.onLoading?(false)
                    self.onResult?(result)
                }
            }
        }
    }
}
