import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Export settings are local to one editor. Automatic capture always uses the defaults.
struct SCExportOptions: Equatable {
    enum Format: Int {
        case jpeg, heif

        var title: String { self == .jpeg ? "JPEG" : "HEIF" }
        var fileExtension: String { self == .jpeg ? "jpg" : "heic" }
        var contentType: UTType { self == .jpeg ? .jpeg : .heic }
        static let supportsHEIF = (CGImageDestinationCopyTypeIdentifiers() as? [String])?.contains(UTType.heic.identifier) == true
    }

    enum Dimension: Int { case full, compact }
    enum Quality: Int { case high, balanced }

    var format = Format.jpeg
    var dimension = Dimension.full
    var quality = Quality.high

    var compression: Double {
        switch (format, quality) {
        case (.jpeg, .high): return 0.96
        case (.jpeg, .balanced): return 0.84
        case (.heif, .high): return 0.92
        case (.heif, .balanced): return 0.78
        }
    }

    var qualityTitle: String { quality == .high ? "高画质" : "均衡" }

    func size(for crop: CGSize) -> CGSize {
        let longest = max(crop.width, crop.height)
        guard dimension == .compact, longest > 2048 else { return crop }
        let scale = 2048 / longest
        return CGSize(width: max(1, (crop.width * scale).rounded()),
                      height: max(1, (crop.height * scale).rounded()))
    }

    /// The effective dimensions, not the requested limit, determine duplicate saves.
    struct Key: Equatable {
        let output: SCEditHistory.Edit.Output
        let size: CGSize
        let format: Format
        let quality: Quality

        var resolution: String {
            size.width > 0 && size.height > 0 ? "\(Int(size.width)) × \(Int(size.height))" : "尺寸未知"
        }
    }

    func key(_ source: SCPhotoSource, _ edit: SCEditHistory.Edit) -> Key {
        let crop = edit.framing.rect(in: source.size).size
        return Key(output: edit.output, size: size(for: crop), format: format, quality: quality)
    }

    func canReuseOriginal(_ source: SCPhotoSource, parameters: SCImageRenderer.Parameters, framing: SCFraming) -> Bool {
        quality == .high && source.contentType == format.contentType &&
            !source.isCropped && framing.aspect == nil && parameters == .init() && size(for: source.size) == source.size
    }

    func preservesCapture(_ source: SCPhotoSource, _ edit: SCEditHistory.Edit) -> Bool {
        edit.isOriginal && format == .jpeg && quality == .high && size(for: source.size) == source.size
    }
}

/// An exported image can match the current pixels without preserving the original
/// or the recipe. Keep the three decisions separate when leaving the editor.
struct SCExitState {
    let capture: Bool
    let backedUp: Bool
    let draft: SCEditHistory.Edit?
    let current: SCEditHistory.Edit
    let saved: [SCExportOptions.Key]
    let original: SCExportOptions.Key

    var needsDraftUpdate: Bool { draft != nil && draft != current }
    var exported: Bool { saved.contains { $0.output == current.output } }

    func needsOriginal(including pending: SCExportOptions.Key? = nil) -> Bool {
        capture && !backedUp && draft == nil && pending != original && !saved.contains(original)
    }
}

/// Reuse a measured file for saving and sharing. Only a single compressed rendition
/// is kept, scoped to the current photo and evictable under memory pressure.
final class SCExportSession {
    let source: SCPhotoSource
    private final class Entry {
        let key: SCExportOptions.Key
        let data: Data
        init(_ key: SCExportOptions.Key, _ data: Data) {
            self.key = key
            self.data = data
        }
    }
    private let cache = NSCache<NSString, Entry>()

    init(_ source: SCPhotoSource) {
        self.source = source
        cache.countLimit = 1
    }

    func clear() { cache.removeAllObjects() }

    func cached(_ edit: SCEditHistory.Edit, _ options: SCExportOptions) -> Data? {
        if options.canReuseOriginal(source, parameters: edit.parameters, framing: edit.framing) { return source.data }
        guard let entry = cache.object(forKey: "render"), entry.key == options.key(source, edit) else { return nil }
        return entry.data
    }

    func encode(_ edit: SCEditHistory.Edit, _ options: SCExportOptions) throws -> Data {
        if let data = cached(edit, options) { return data }
        let data = try SCImageRenderer.encode(source, parameters: edit.parameters, framing: edit.framing, options: options)
        if data.count <= 32 * 1024 * 1024 {
            cache.setObject(Entry(options.key(source, edit), data), forKey: "render")
        }
        return data
    }

    func shareData(_ edit: SCEditHistory.Edit, _ options: SCExportOptions) throws -> Data {
        let data = try encode(edit, options)
        if options.format == .jpeg { return try source.jpegForSharing(data) }

        // A re-encoded file has already been flattened upright with no source metadata.
        // For an untouched HEIC, ask ImageIO to copy the bitstream and remove location.
        let failure = SCError.error("无法移除照片中的位置信息，请尝试使用 JPEG 分享。")
        guard let input = CGImageSourceCreateWithData(data as CFData, nil),
              let properties = CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any] else { throw failure }
        if !options.canReuseOriginal(source, parameters: edit.parameters, framing: edit.framing),
           properties[kCGImagePropertyGPSDictionary] == nil { return data }
        // HEIC can keep its Exif location even with the exclusion flags alone.
        // Replace the metadata with one explicit orientation tag and verify the result.
        let orientation = properties[kCGImagePropertyOrientation] as? Int ?? 1
        let metadata = CGImageMetadataCreateMutable()
        guard CGImageMetadataSetValueMatchingImageProperty(metadata, kCGImagePropertyTIFFDictionary,
                                                           kCGImagePropertyTIFFOrientation, NSNumber(value: orientation)) else {
            throw failure
        }
        let result = NSMutableData()
        let copyOptions: [CFString: Any] = [
            kCGImageDestinationMetadata: metadata,
            kCGImageMetadataShouldExcludeGPS: true,
            kCGImageMetadataShouldExcludeXMP: true
        ]
        guard let output = CGImageDestinationCreateWithData(result, UTType.heic.identifier as CFString, 1, nil),
              CGImageDestinationCopyImageSource(output, input, copyOptions as CFDictionary, nil),
              let safe = CGImageSourceCreateWithData(result, nil),
              let info = CGImageSourceCopyPropertiesAtIndex(safe, 0, nil) as? [CFString: Any],
              info[kCGImagePropertyGPSDictionary] == nil,
              (info[kCGImagePropertyOrientation] as? Int ?? 1) == orientation
        else { throw failure }
        return result as Data
    }
}
