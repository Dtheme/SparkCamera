import UIKit
import CryptoKit
import Darwin

/// A draft owns its encoded originals, independent of Photos permissions and preset storage.
/// Only save creates files. Each directory is a complete, atomically published revision.
final class SCDraftStore {
    static let shared = SCDraftStore(directory: FileManager.default
        .urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
        .appendingPathComponent("Drafts", isDirectory: true))

    struct Item {
        let id: UUID
        let date: Date
        let thumbnail: URL
        let title: String
        let size: CGSize
    }

    private static let queue = DispatchQueue(label: "camera.drafts", qos: .userInitiated)
    private let directory: URL
    private let preview: (SCPhotoSource) -> CGImage?
    private let files = FileManager.default

    init(directory: URL, preview: @escaping (SCPhotoSource) -> CGImage? = { try? $0.preview(maxPixel: 512) }) {
        self.directory = directory
        self.preview = preview
    }

    func loadList(completion: @escaping (Result<[Item], Error>) -> Void) {
        perform("无法加载草稿，请稍后重试。", completion) { [self] in
            guard files.fileExists(atPath: directory.path) else { return [] }
            let folders = try files.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)
            return folders.compactMap { folder -> Item? in
                let name = folder.lastPathComponent
                // Interrupted updates and deletions leave only an unpublished transaction.
                if name.hasPrefix(".pending-"), UUID(uuidString: String(name.dropFirst(".pending-".count))) != nil {
                    try? files.removeItem(at: folder)
                    return nil
                }
                // A corrupt or newer draft must not hide the others, nor be erased.
                guard let id = UUID(uuidString: name), let manifest = try? Manifest.load(folder),
                      let edit = try? manifest.edit.restored() else { return nil }
                return Item(id: id, date: manifest.date, thumbnail: manifest.thumbnail(in: folder),
                            title: edit.title, size: edit.framing.rect(in: manifest.captureSize).size)
            }.sorted { $0.date > $1.date }
        }
    }

    func read(id: UUID, completion: @escaping (Result<(SCPhotoSource, SCEditHistory.Edit), Error>) -> Void) {
        perform("无法打开这份草稿，请确认文件完整后重试。", completion) { [self] in
            let folder = directory.appendingPathComponent(id.uuidString, isDirectory: true)
            let manifest = try Manifest.load(folder)
            let edit = try manifest.edit.restored()
            func load(_ name: String, digest: Data) throws -> Data {
                let data = try Data(contentsOf: folder.appendingPathComponent(name), options: .mappedIfSafe)
                guard Data(SHA256.hash(data: data)) == digest else { throw Self.invalidDraft }
                return data
            }
            let data = try load("original", digest: manifest.originalDigest)
            let source: SCPhotoSource
            if manifest.rawOnly {
                guard let aspect = manifest.aspect else { throw Self.invalidDraft }
                source = SCPhotoSource(recoveredDNG: data, rawSize: manifest.originalSize, aspect: aspect)
            } else {
                let raw = try manifest.rawDigest.map { try load("raw", digest: $0) }
                source = try SCPhotoSource(data: data, raw: raw, aspect: manifest.aspect,
                                           captureWarning: manifest.warning)
            }
            // A later OS may be able to decode dimensions that were unavailable at capture.
            guard !manifest.hasDimensions || source.originalSize == manifest.originalSize else {
                throw Self.invalidDraft
            }
            return (source, edit)
        }
    }

    func save(id: UUID?, source: SCPhotoSource, edit: SCEditHistory.Edit,
              completion: @escaping (Result<UUID, Error>) -> Void) {
        perform("无法保存草稿，请检查可用空间后重试。", completion) { [self] in
            let id = id ?? UUID()
            let target = directory.appendingPathComponent(id.uuidString, isDirectory: true)
            let updating = files.fileExists(atPath: target.path)
            if updating { _ = try Manifest.load(target) }

            guard !source.data.isEmpty else { throw Self.invalidDraft }
            let manifest = Manifest(source: source, edit: edit)
            try manifest.validate()
            _ = try manifest.edit.restored()
            let metadata = try JSONEncoder().encode(manifest)
            let thumbnail = try cover(source, edit)
            try prepare(directory)
            let pending = transaction()
            defer { try? files.removeItem(at: pending) }
            try prepare(pending)
            try metadata.write(to: pending.appendingPathComponent("manifest.json"), options: .completeFileProtection)
            try thumbnail.write(to: manifest.thumbnail(in: pending), options: .completeFileProtection)

            // Immutable originals can be large. Reuse their inode when only the edit changed.
            func store(_ data: Data, as name: String) throws {
                let old = target.appendingPathComponent(name)
                let new = pending.appendingPathComponent(name)
                if updating, (try? Data(contentsOf: old, options: .mappedIfSafe)) == data,
                   (try? files.linkItem(at: old, to: new)) != nil { return }
                try data.write(to: new, options: .completeFileProtection)
            }
            try store(source.data, as: "original")
            if !source.isRawOnly, let raw = source.raw { try store(raw, as: "raw") }

            // Both directories are on the same volume. A crash can leave the old or the
            // new directory at target, never a mixture of an old photo and a new recipe.
            let mode = UInt32(updating ? RENAME_SWAP : RENAME_EXCL)
            guard renamex_np(pending.path, target.path, mode) == 0 else {
                throw POSIXError(POSIXErrorCode(rawValue: errno) ?? .EIO)
            }
            return id
        }
    }

    func delete(id: UUID, completion: @escaping (Result<Void, Error>) -> Void) {
        perform("无法删除草稿，请稍后重试。", completion) { [self] in
            let folder = directory.appendingPathComponent(id.uuidString, isDirectory: true)
            let pending = transaction()
            try files.moveItem(at: folder, to: pending)
            // A locked device may delay cleanup. The next list refresh retries it.
            try? files.removeItem(at: pending)
        }
    }

    private func transaction() -> URL {
        directory.appendingPathComponent(".pending-" + UUID().uuidString, isDirectory: true)
    }

    private func prepare(_ folder: URL) throws {
        try files.createDirectory(at: folder, withIntermediateDirectories: true,
                                  attributes: [.protectionKey: FileProtectionType.complete])
        var url = folder
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try url.setResourceValues(values)
    }

    private func perform<T>(_ message: String, _ completion: @escaping (Result<T, Error>) -> Void,
                            work: @escaping () throws -> T) {
        Self.queue.async {
            let result: Result<T, Error> = autoreleasepool {
                do { return .success(try work()) }
                catch { return .failure(error as? SCError ?? SCError.error(message)) }
            }
            DispatchQueue.main.async { completion(result) }
        }
    }

    private func cover(_ source: SCPhotoSource, _ edit: SCEditHistory.Edit) throws -> Data {
        if let input = preview(source),
           let rendered = SCImageRenderer.preview(edit.framing.preview(input), parameters: edit.parameters),
           let jpeg = UIImage(cgImage: rendered).jpegData(compressionQuality: 0.84) {
            return jpeg
        }

        // An unavailable decoder or renderer must not strand the encoded originals.
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.opaque = true
        let image = UIGraphicsImageRenderer(size: CGSize(width: 256, height: 256), format: format).image { context in
            UIColor(white: 0.1, alpha: 1).setFill()
            context.fill(context.format.bounds)
            let text = NSAttributedString(string: source.format, attributes: [
                .font: UIFont.systemFont(ofSize: 28, weight: .semibold), .foregroundColor: UIColor.lightGray
            ])
            text.draw(at: CGPoint(x: 128 - text.size().width / 2, y: 128 - text.size().height / 2))
        }
        guard let jpeg = image.jpegData(compressionQuality: 0.84) else { throw Self.invalidDraft }
        return jpeg
    }

    private static let invalidDraft = SCError.error("草稿数据不完整或版本不兼容。")

    private struct Manifest: Codable {
        let version: Int
        let date: Date
        let revision: UUID
        let originalSize: CGSize
        let aspect: CGFloat?
        let warning: String?
        let rawOnly: Bool
        let originalDigest: Data
        let rawDigest: Data?
        let edit: Recipe

        init(source: SCPhotoSource, edit: SCEditHistory.Edit) {
            version = 1
            date = Date()
            revision = UUID()
            originalSize = source.originalSize
            aspect = source.aspect
            warning = source.captureWarning
            rawOnly = source.isRawOnly
            originalDigest = Data(SHA256.hash(data: source.data))
            rawDigest = source.isRawOnly ? nil : source.raw.map { Data(SHA256.hash(data: $0)) }
            self.edit = Recipe(edit)
        }

        static func load(_ folder: URL) throws -> Manifest {
            let metadata = try Data(contentsOf: folder.appendingPathComponent("manifest.json"))
            let value = try JSONDecoder().decode(Self.self, from: metadata)
            try value.validate()
            return value
        }

        // AVFoundation can return RAW bytes after a partial capture without reporting
        // sensor dimensions. Keep the unknown size distinct from a one-pixel crop.
        var hasDimensions: Bool { originalSize.width > 0 && originalSize.height > 0 }

        func validate() throws {
            guard version == 1, originalSize.width >= 0, originalSize.height >= 0,
                  originalSize.width < CGFloat(Int.max), originalSize.height < CGFloat(Int.max),
                  rawOnly ? (aspect != nil && rawDigest == nil) : hasDimensions
            else { throw invalidDraft }
        }

        var captureSize: CGSize {
            hasDimensions ? SCPhotoSource.crop(in: originalSize, aspect: aspect).size : .zero
        }

        func thumbnail(in folder: URL) -> URL {
            folder.appendingPathComponent(revision.uuidString + ".jpg")
        }
    }

    /// Persist actual parameter values. Removing or changing a preset must not change a draft.
    private struct Recipe: Codable {
        let name: String
        let recipe: [String: Float]
        let strength: Int
        let baseline: [String: Float]
        let values: [String: Float]
        let overrides: [String]
        let aspect: CGFloat?
        let anchor: CGPoint

        init(_ edit: SCEditHistory.Edit) {
            name = edit.name
            recipe = edit.recipe
            strength = edit.strength
            baseline = edit.baseline
            values = edit.values
            overrides = edit.overrides.compactMap(\.key)
            aspect = edit.framing.aspect
            anchor = edit.framing.anchor
        }

        func restored() throws -> SCEditHistory.Edit {
            let manual = SCFilterParameter.allCases.filter { parameter in
                parameter.key.map(overrides.contains) ?? false
            }
            guard (0...100).contains(strength), manual.count == overrides.count,
                  (0...1).contains(anchor.x), (0...1).contains(anchor.y),
                  aspect.map({ $0 > 0 && $0.isFinite }) ?? true else { throw invalidDraft }
            for parameter in SCFilterParameter.allCases {
                guard let key = parameter.key else { continue }
                let range = parameter.uiToEngine(parameter.minValue)...parameter.uiToEngine(parameter.maxValue)
                for dictionary in [recipe, baseline, values] {
                    guard let value = dictionary[key], range.contains(value) else { throw invalidDraft }
                }
            }
            return SCEditHistory.Edit(name: name, recipe: recipe, strength: strength, baseline: baseline,
                                      values: values, overrides: Set(manual), framing: SCFraming(aspect: aspect, anchor: anchor))
        }
    }
}
