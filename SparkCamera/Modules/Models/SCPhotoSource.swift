import UIKit
import ImageIO
import UniformTypeIdentifiers

/// Keep the encoded original. Previewing even a 48 MP capture must not require a full decode.
struct SCPhotoSource {
    let data: Data
    let raw: Data?
    let size: CGSize
    let format: String
    let shootingInfo: [String]
    let originalSize: CGSize

    var information: String {
        let orientation = size.width == size.height ? "方形" : size.width > size.height ? "横向" : "竖向"
        let bytes = ByteCountFormatter.string(fromByteCount: Int64(data.count) + Int64(raw?.count ?? 0), countStyle: .file)
        var lines = ["\(format) · \(bytes)", "原始尺寸  \(Int(originalSize.width)) × \(Int(originalSize.height))"]
        if isCropped { lines.append("裁切尺寸  \(Int(size.width)) × \(Int(size.height))") }
        lines.append(orientation)
        return (lines + shootingInfo).joined(separator: "\n")
    }

    private static func shootingInfo(_ info: [CFString: Any]) -> [String] {
        let tiff = info[kCGImagePropertyTIFFDictionary] as? [CFString: Any]
        let exif = info[kCGImagePropertyExifDictionary] as? [CFString: Any]
        var lines = [String]()
        if let model = tiff?[kCGImagePropertyTIFFModel] as? String { lines.append(model) }
        var exposure = [String]()
        if let length = exif?[kCGImagePropertyExifFocalLength] as? Double, length > 0 {
            exposure.append(String(format: "%.1f mm", length))
        }
        if let f = exif?[kCGImagePropertyExifFNumber] as? Double, f > 0 {
            exposure.append(String(format: "ƒ/%.1f", f))
        }
        if let time = exif?[kCGImagePropertyExifExposureTime] as? Double, time > 0, time.isFinite {
            exposure.append(time < 0.5 ? String(format: "1/%.0f s", 1 / time) : String(format: "%.2g s", time))
        }
        if let iso = (exif?[kCGImagePropertyExifISOSpeedRatings] as? [Int])?.first { exposure.append("ISO \(iso)") }
        if !exposure.isEmpty { lines.append(exposure.joined(separator: "   ")) }
        return lines
    }

    let aspect: CGFloat?
    let isJPEG: Bool
    let isCropped: Bool

    init(data: Data, raw: Data? = nil, aspect: CGFloat? = nil) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0,
              let identifier = CGImageSourceGetType(source) as String? else {
            throw SCError.error("无法读取这张照片，请选择其他照片。")
        }
        let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let pixels = rotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        originalSize = pixels
        shootingInfo = Self.shootingInfo(info)
        self.data = data
        self.raw = raw
        self.aspect = aspect
        size = Self.crop(in: pixels, aspect: aspect).size
        isCropped = size != pixels
        isJPEG = identifier == UTType.jpeg.identifier
        format = raw != nil ? "DNG + JPEG" : isJPEG ? "JPEG" :
            (UTType(identifier)?.preferredFilenameExtension?.uppercased() ?? "照片")
    }

    /// Camera ratios follow EXIF orientation. An explicit portrait ratio also lets the
    /// landscape sample reproduce the exact crop of a portrait viewfinder.
    static func crop(in size: CGSize, aspect: CGFloat?) -> CGRect {
        guard let aspect, aspect > 0, aspect.isFinite else { return CGRect(origin: .zero, size: size) }
        let ratio = aspect < 1 || size.width > size.height ? aspect : 1 / aspect
        let w = max(1, min(size.width, (size.height * ratio).rounded()))
        let h = max(1, min(size.height, (size.width / ratio).rounded()))
        return CGRect(x: floor((size.width - w) / 2), y: floor((size.height - h) / 2), width: w, height: h)
    }

    func preview(maxPixel: Int) throws -> CGImage {
        let options: [CFString: Any] = [
            kCGImageSourceCreateThumbnailFromImageAlways: true,
            kCGImageSourceCreateThumbnailWithTransform: true,
            kCGImageSourceThumbnailMaxPixelSize: maxPixel,
            kCGImageSourceShouldCacheImmediately: true
        ]
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else {
            throw SCError.error("照片解码失败，请重新选择。")
        }
        let pixels = CGSize(width: image.width, height: image.height)
        return image.cropping(to: Self.crop(in: pixels, aspect: aspect)) ?? image
    }

    static func sample(aspect: CGFloat? = nil) throws -> SCPhotoSource {
        guard let data = NSDataAsset(name: "Studio")?.data else { throw SCError.error("无法载入示例照片。") }
        return try SCPhotoSource(data: data, aspect: aspect)
    }
}
