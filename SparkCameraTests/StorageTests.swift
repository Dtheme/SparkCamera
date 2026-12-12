import XCTest
import ImageIO
import UniformTypeIdentifiers
@testable import SparkCamera

final class StorageTests: XCTestCase {
    // A payload sentinel verifies byte preservation without depending on a RAW codec.
    private let raw = Data([0x49, 0x49, 0x2a, 0, 8, 0, 0, 0])
    private let rawSize = CGSize(width: 4032, height: 3024)

    func testMissingRawRetainsJPEGAndWarns() throws {
        let data = try SCPhotoSource.sample().data
        let source = try SCCaptureRequest.resolve(jpeg: data, raw: nil, rawSize: rawSize, aspect: 1,
                                                  expectsRaw: true, error: SCError.captureDeviceNotFound)
        XCTAssertEqual(source.data, data)
        XCTAssertTrue(source.captureWarning?.contains("DNG") == true)
        XCTAssertNil(source.raw)
        XCTAssertFalse(source.isRawOnly)
        let original = try SCPhotoLibrary.Resources(source: source, edit: nil)
        XCTAssertEqual(original.primary, data)
        XCTAssertEqual(original.type, .jpeg)
        XCTAssertNil(original.alternateDNG)
    }

    func testUnreadableJPEGDoesNotDiscardStandaloneDNG() throws {
        let source = try SCCaptureRequest.resolve(jpeg: Data([1, 2]), raw: raw, rawSize: rawSize,
                                                  aspect: 1, expectsRaw: true, error: nil)
        XCTAssertTrue(source.isRawOnly)
        XCTAssertNotNil(source.captureWarning)
        XCTAssertEqual(source.originalSize, rawSize)
        let original = try SCPhotoLibrary.Resources(source: source, edit: .init())
        XCTAssertEqual(original.type, SCPhotoSource.dng)
        XCTAssertEqual(original.primary, raw)
        XCTAssertNil(original.alternateDNG)
    }

    func testCompleteCaptureSavesPairAndEditsExportJPEGOnly() throws {
        let jpeg = try SCPhotoSource.sample().data
        let source = try SCCaptureRequest.resolve(jpeg: jpeg, raw: raw, rawSize: rawSize, aspect: 1,
                                                  expectsRaw: true, error: nil)
        XCTAssertNil(source.captureWarning)
        let original = try SCPhotoLibrary.Resources(source: source, edit: nil)
        XCTAssertEqual(original.primary, jpeg)
        XCTAssertEqual(original.alternateDNG, raw)
        var history = SCEditHistory()
        history.change(.brightness, uiValue: 8)
        let edit = try SCPhotoLibrary.Resources(source: source, edit: history.current)
        XCTAssertNil(edit.alternateDNG)
        XCTAssertEqual(edit.type, .jpeg)
        XCTAssertEqual(try SCPhotoSource(data: edit.primary).size, source.size)
    }

    func testNoRepresentationsPreservesUnderlyingError() {
        let failure = NSError(domain: "test", code: 418)
        XCTAssertThrowsError(try SCCaptureRequest.resolve(jpeg: nil, raw: Data(), rawSize: .zero, aspect: 1,
                                                         expectsRaw: true, error: failure)) { error in
            XCTAssertEqual(error as NSError, failure)
        }
    }

    func testShareCopyExcludesGPSAndPreservesOrientationAndPixels() throws {
        let image = try SCPhotoSource.sample().preview(maxPixel: 256)
        let jpeg = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(jpeg, UTType.jpeg.identifier as CFString, 1, nil))
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 12.3, kCGImagePropertyGPSLatitudeRef: "N",
                                     kCGImagePropertyGPSLongitude: 45.6, kCGImagePropertyGPSLongitudeRef: "E"]
        let metadata: [CFString: Any] = [kCGImagePropertyGPSDictionary: gps, kCGImagePropertyOrientation: 6]
        CGImageDestinationAddImage(destination, image, metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let source = try SCPhotoSource(data: jpeg as Data)
        let shared = try source.jpegForSharing(source.data)
        func properties(_ data: Data) throws -> [CFString: Any] {
            let image = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            return try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(image, 0, nil) as? [CFString: Any])
        }
        XCTAssertNotNil(try properties(source.data)[kCGImagePropertyGPSDictionary])
        XCTAssertNil(try properties(shared)[kCGImagePropertyGPSDictionary])
        XCTAssertEqual(try properties(shared)[kCGImagePropertyOrientation] as? Int, 6)
        let before = try source.preview(maxPixel: 200)
        let after = try SCPhotoSource(data: shared).preview(maxPixel: 200)
        XCTAssertEqual(try XCTUnwrap(before.dataProvider?.data) as Data, try XCTUnwrap(after.dataProvider?.data) as Data)
        XCTAssertThrowsError(try source.jpegForSharing(Data()))
    }
}
