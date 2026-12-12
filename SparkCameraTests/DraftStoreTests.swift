import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import SparkCamera

final class DraftStoreTests: XCTestCase {
    private func isolatedDirectory() -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString, isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder
    }

    /// Exercise the public asynchronous API, including the queue used for both success and failure.
    private func resolve<T>(_ operation: (@escaping (Result<T, Error>) -> Void) -> Void) throws -> T {
        let finished = expectation(description: "Draft callback")
        var received: Result<T, Error>?
        operation { result in
            XCTAssertTrue(Thread.isMainThread)
            received = result
            finished.fulfill()
        }
        wait(for: [finished], timeout: 10)
        return try XCTUnwrap(received).get()
    }

    func testNoLocalFilesUntilExplicitSave() throws {
        let folder = isolatedDirectory()
        let store = SCDraftStore(directory: folder)
        XCTAssertTrue(try resolve(store.loadList).isEmpty)
        XCTAssertThrowsError(try resolve { store.read(id: UUID(), completion: $0) })
        XCTAssertFalse(FileManager.default.fileExists(atPath: folder.path))
    }

    func testReloadPreservesOriginalExifRawAndEditableRecipe() throws {
        let folder = isolatedDirectory()
        let store = SCDraftStore(directory: folder)
        let image = try SCPhotoSource.sample().preview(maxPixel: 900)
        let jpeg = NSMutableData()
        let output = try XCTUnwrap(CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil))
        let exif: [CFString: Any] = [kCGImagePropertyExifFNumber: 1.8, kCGImagePropertyExifISOSpeedRatings: [320]]
        let fields: [CFString: Any] = [kCGImagePropertyExifDictionary: exif, kCGImagePropertyOrientation: 6]
        CGImageDestinationAddImage(output, image, fields as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(output))
        let source = try SCPhotoSource(data: jpeg as Data, raw: Data([10, 20, 30]), aspect: 4 / 3,
                                       captureWarning: "检查原片")
        var history = SCEditHistory()
        history.select(SCFilterTemplate.templates[1])
        history.setStrength(62)
        history.change(.brightness, uiValue: 18)
        history.change(.contrast, uiValue: -21)
        history.reframe(SCFraming(aspect: 3 / 2, anchor: CGPoint(x: 0.5, y: 0.23)))
        let id = try resolve { store.save(id: nil, source: source, edit: history.current, completion: $0) }

        let reopened = SCDraftStore(directory: folder)
        let item = try XCTUnwrap(resolve(reopened.loadList).first)
        XCTAssertEqual(item.id, id)
        XCTAssertEqual(item.title, history.current.title)
        XCTAssertEqual(item.size, history.current.framing.rect(in: source.size).size)
        let thumbnail = try XCTUnwrap(UIImage(contentsOfFile: item.thumbnail.path))
        XCTAssertEqual(thumbnail.size.width / thumbnail.size.height, 1.5, accuracy: 0.01)
        XCTAssertLessThanOrEqual(max(thumbnail.size.width, thumbnail.size.height), 512)
        XCTAssertTrue(try folder.resourceValues(forKeys: [.isExcludedFromBackupKey]).isExcludedFromBackup == true)

        let (photo, edit) = try resolve { reopened.read(id: id, completion: $0) }
        XCTAssertTrue(photo.data == source.data)
        XCTAssertTrue(photo.raw == source.raw)
        XCTAssertEqual(photo.aspect, source.aspect)
        XCTAssertEqual(photo.size, source.size)
        XCTAssertEqual(photo.captureWarning, source.captureWarning)
        XCTAssertEqual(photo.shootingInfo, source.shootingInfo)
        XCTAssertEqual(edit, history.current)
        var edited = edit
        edited.blend(to: 0)
        XCTAssertEqual(edited.values["亮度"], edit.values["亮度"])
        XCTAssertEqual(edited.values["对比度"], edit.values["对比度"])
        XCTAssertEqual(edited.values["饱和度"], SCEditHistory.Edit.neutral["饱和度"])
    }

    func testUpdateUsesSameIDAndDeleteOnlyTouchesRequestedPhoto() throws {
        let folder = isolatedDirectory()
        let store = SCDraftStore(directory: folder)
        let source = try SCPhotoSource.sample()
        let first = try resolve { store.save(id: nil, source: source, edit: .init(), completion: $0) }
        let oldCover = try XCTUnwrap(resolve(store.loadList).first?.thumbnail)
        let second = try resolve { store.save(id: nil, source: source, edit: .init(), completion: $0) }
        var history = SCEditHistory()
        history.reframe(SCFraming(aspect: 1))
        let updated = try resolve { store.save(id: first, source: source, edit: history.current, completion: $0) }
        XCTAssertEqual(first, updated)
        let list = try resolve(store.loadList)
        XCTAssertEqual(list.map(\.id), [first, second])
        XCTAssertNotEqual(oldCover, list.first?.thumbnail)
        XCTAssertFalse(FileManager.default.fileExists(atPath: oldCover.path))
        XCTAssertEqual(try resolve { store.read(id: first, completion: $0) }.1, history.current)
        try resolve { store.delete(id: first, completion: $0) }
        XCTAssertThrowsError(try resolve { store.read(id: first, completion: $0) })
        XCTAssertEqual(try resolve(store.loadList).map(\.id), [second])
        XCTAssertTrue(try resolve { store.read(id: second, completion: $0) }.0.data == source.data)
    }

    func testFailedUpdateAndInterruptedTransactionLeaveLastCommitIntact() throws {
        let folder = isolatedDirectory()
        let store = SCDraftStore(directory: folder)
        let source = try SCPhotoSource.sample()
        let id = try resolve { store.save(id: nil, source: source, edit: .init(), completion: $0) }
        var invalid = SCEditHistory.Edit()
        invalid.values["亮度"] = .nan
        XCTAssertThrowsError(try resolve { store.save(id: id, source: source, edit: invalid, completion: $0) })

        let files = FileManager.default
        let pending = folder.appendingPathComponent(".pending-" + UUID().uuidString, isDirectory: true)
        try files.copyItem(at: folder.appendingPathComponent(id.uuidString), to: pending)
        let corrupt = folder.appendingPathComponent(UUID().uuidString, isDirectory: true)
        try files.createDirectory(at: corrupt, withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: corrupt.appendingPathComponent("manifest.json"))
        let reopened = SCDraftStore(directory: folder)
        XCTAssertEqual(try resolve(reopened.loadList).map(\.id), [id])
        XCTAssertFalse(files.fileExists(atPath: pending.path))
        XCTAssertTrue(files.fileExists(atPath: corrupt.path))
        XCTAssertEqual(try resolve { reopened.read(id: id, completion: $0) }.1, .init())
    }

    func testRawOnlySurvivesAnUnavailableDecoderAndDamagedRawIsRejected() throws {
        let folder = isolatedDirectory()
        let store = SCDraftStore(directory: folder)
        let data = Data([1, 2, 3, 4])
        let source = SCPhotoSource(recoveredDNG: data, rawSize: CGSize(width: 4016, height: 3012), aspect: 16 / 9)
        let id = try resolve { store.save(id: nil, source: source, edit: .init(), completion: $0) }
        let (recovered, _) = try resolve { store.read(id: id, completion: $0) }
        XCTAssertTrue(recovered.isRawOnly)
        XCTAssertEqual(recovered.size, source.size)
        XCTAssertEqual(recovered.raw, data)
        let directory = folder.appendingPathComponent(id.uuidString)
        XCTAssertFalse(FileManager.default.fileExists(atPath: directory.appendingPathComponent("raw").path))
        try Data([4, 3, 2, 1]).write(to: directory.appendingPathComponent("original"), options: .atomic)
        XCTAssertThrowsError(try resolve { store.read(id: id, completion: $0) })
    }

    func testUnknownSensorDimensionsDoNotHideARecoveredDNG() throws {
        let folder = isolatedDirectory()
        let store = SCDraftStore(directory: folder)
        let data = Data([1, 2, 3, 4])
        let source = SCPhotoSource(recoveredDNG: data, rawSize: .zero, aspect: 4 / 3)
        let id = try resolve { store.save(id: nil, source: source, edit: .init(), completion: $0) }

        let reopened = SCDraftStore(directory: folder)
        let item = try XCTUnwrap(resolve(reopened.loadList).first)
        XCTAssertEqual(item.id, id)
        XCTAssertEqual(item.size, .zero)
        XCTAssertNotNil(UIImage(contentsOfFile: item.thumbnail.path))
        let (photo, _) = try resolve { reopened.read(id: id, completion: $0) }
        XCTAssertTrue(photo.isRawOnly)
        XCTAssertEqual(photo.originalSize, .zero)
        XCTAssertEqual(photo.raw, data)
        XCTAssertEqual(photo.aspect, source.aspect)
    }

    func testUnavailablePreviewKeepsBothOriginalsAndAllowsCoverRegeneration() throws {
        let folder = isolatedDirectory()
        // Force a decoder failure without relying on OS-specific handling of a truncated JPEG.
        let store = SCDraftStore(directory: folder, preview: { _ in nil })
        let source = try SCPhotoSource(data: SCPhotoSource.sample().data, raw: Data([5, 6, 7]))
        var history = SCEditHistory()
        history.select(SCFilterTemplate.templates[1])
        history.setStrength(72)
        let id = try resolve { store.save(id: nil, source: source, edit: history.current, completion: $0) }

        let reopened = SCDraftStore(directory: folder)
        let item = try XCTUnwrap(resolve(reopened.loadList).first)
        XCTAssertEqual(item.size, source.size)
        let placeholder = try XCTUnwrap(UIImage(contentsOfFile: item.thumbnail.path))
        XCTAssertEqual(placeholder.size.width, placeholder.size.height)
        let (photo, edit) = try resolve { reopened.read(id: id, completion: $0) }
        XCTAssertTrue(photo.data == source.data)
        XCTAssertTrue(photo.raw == source.raw)
        XCTAssertEqual(edit, history.current)
        _ = try resolve { reopened.save(id: id, source: photo, edit: edit, completion: $0) }
        let updated = try XCTUnwrap(resolve(reopened.loadList).first)
        let cover = try XCTUnwrap(UIImage(contentsOfFile: updated.thumbnail.path))
        XCTAssertGreaterThan(cover.size.width, cover.size.height)
    }

    func testInvalidSensorDimensionsCannotReplaceAReadableDraft() throws {
        let folder = isolatedDirectory()
        let store = SCDraftStore(directory: folder)
        let source = try SCPhotoSource.sample()
        let id = try resolve { store.save(id: nil, source: source, edit: .init(), completion: $0) }
        let invalid = SCPhotoSource(recoveredDNG: Data([1, 2]), rawSize: CGSize(width: -1, height: 0), aspect: 1)
        XCTAssertThrowsError(try resolve { store.save(id: id, source: invalid, edit: .init(), completion: $0) })
        XCTAssertTrue(try resolve { store.read(id: id, completion: $0) }.0.data == source.data)
    }
}
