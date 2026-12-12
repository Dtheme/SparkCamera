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
    let contentType: UTType
    let isRawOnly: Bool
    let captureWarning: String?
    static let dng = UTType(filenameExtension: "dng") ?? .rawImage

    // A picker may deliver the DNG itself rather than a JPEG paired with a negative.
    var originalDNG: Data? { raw ?? (contentType == Self.dng ? data : nil) }

    var information: String {
        if originalSize == .zero {
            let bytes = ByteCountFormatter.string(fromByteCount: Int64(data.count), countStyle: .file)
            return "\(format) · \(bytes)\n原始尺寸未知"
        }
        let orientation = size.width == size.height ? "方形" : size.width > size.height ? "横向" : "竖向"
        let bytes = ByteCountFormatter.string(fromByteCount: Int64(data.count) + Int64(isRawOnly ? 0 : raw?.count ?? 0), countStyle: .file)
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

    init(data: Data, raw: Data? = nil, aspect: CGFloat? = nil, captureWarning: String? = nil) throws {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
              let width = info[kCGImagePropertyPixelWidth] as? Int, width > 0,
              let height = info[kCGImagePropertyPixelHeight] as? Int, height > 0,
              let identifier = CGImageSourceGetType(source) as String? else {
            throw SCError.error("无法读取这张照片，请选择其他照片。")
        }
        let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let pixels = rotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        contentType = UTType(identifier) ?? .image
        isRawOnly = false
        self.captureWarning = captureWarning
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

    /// A camera DNG can be saved even if ImageIO cannot develop it on this device.
    /// Keep the requested crop for edits; an original DNG always retains its sensor framing.
    init(recoveredDNG data: Data, rawSize: CGSize, aspect: CGFloat) {
        let image = CGImageSourceCreateWithData(data as CFData, nil)
        let info = image.flatMap { CGImageSourceCopyPropertiesAtIndex($0, 0, nil) as? [CFString: Any] } ?? [:]
        let width = (info[kCGImagePropertyPixelWidth] as? NSNumber)?.doubleValue ?? rawSize.width
        let height = (info[kCGImagePropertyPixelHeight] as? NSNumber)?.doubleValue ?? rawSize.height
        let rotated = (info[kCGImagePropertyOrientation] as? Int ?? 1) >= 5
        let pixels = rotated ? CGSize(width: height, height: width) : CGSize(width: width, height: height)
        self.data = data
        raw = data
        originalSize = pixels
        self.aspect = aspect
        size = Self.crop(in: pixels, aspect: aspect).size
        isCropped = size != pixels
        contentType = Self.dng
        format = "DNG"
        isJPEG = false
        isRawOnly = true
        shootingInfo = Self.shootingInfo(info)
        captureWarning = "未能生成 JPEG，已保留 DNG。保存原片时会保留完整画幅。"
    }

    /// Copy the JPEG bitstream without recompression. Explicitly retain only
    /// orientation: excluding GPS alone can also discard rotation on some OS versions.
    func jpegForSharing(_ jpeg: Data) throws -> Data {
        let failure = SCError.error("无法生成已移除位置信息的分享副本，请重试。")
        guard let input = CGImageSourceCreateWithData(jpeg as CFData, nil),
              CGImageSourceGetType(input) as String? == UTType.jpeg.identifier,
              let properties = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any] else {
            throw failure
        }
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let metadata = CGImageMetadataCreateMutable()
        guard CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyTIFFDictionary,
                                                           kCGImagePropertyTIFFOrientation, NSNumber(value: orientation)) else {
            throw failure
        }
        let result = NSMutableData()
        let options: [CFString: Any] = [
            kCGImageDestinationMetadata: metadata,
            kCGImageMetadataShouldExcludeGPS: true,
            kCGImageMetadataShouldExcludeXMP: true
        ]
        guard let output = CGImageDestinationCreateWithData(result, UTType.jpeg.identifier as CFString, 1, nil),
              CGImageDestinationCopyImageSource(output, input, options as CFDictionary, nil),
              let safe = CGImageSourceCreateWithData(result, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(safe, 0, nil) as? [CFString: Any],
              info[kCGImagePropertyGPSDictionary] == nil,
              (info[kCGImagePropertyOrientation] as? Int ?? 1) == orientation else {
            throw failure
        }
        return result as Data
    }

    /// Camera ratios follow EXIF orientation unless a portrait aspect is explicitly requested.
    static func crop(in size: CGSize, aspect: CGFloat?) -> CGRect {
        guard let aspect, aspect > 0, aspect.isFinite else { return CGRect(origin: .zero, size: size) }
        let ratio = aspect < 1 || size.width > size.height ? aspect : 1 / aspect
        let w = max(1, min(size.width, (size.height * ratio).rounded()))
        let h = max(1, min(size.height, (size.width / ratio).rounded()))
        return CGRect(x: floor((size.width - w) / 2), y: floor((size.height - h) / 2), width: w, height: h)
    }

    func preview(maxPixel: Int) throws -> CGImage {
        let options: [CFString: Any] = [
            isRawOnly ? kCGImageSourceCreateThumbnailFromImageIfAbsent : kCGImageSourceCreateThumbnailFromImageAlways: true,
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
}
