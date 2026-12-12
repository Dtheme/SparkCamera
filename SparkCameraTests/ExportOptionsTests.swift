import CoreImage
import ImageIO
import UniformTypeIdentifiers
import XCTest
@testable import SparkCamera

final class ExportOptionsTests: XCTestCase {
    // Generate a fixture independent of sample assets or Photos permission.
    private func fixture(width: Int = 160, height: Int = 96) throws -> SCPhotoSource {
        let rect = CGRect(x: 0, y: 0, width: width, height: height)
        let color = CIColor(red: 0.23, green: 0.52, blue: 0.87)
        let image = CIImage(color: color).cropped(to: rect)
        let rgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let data = try XCTUnwrap(SCImageRenderer.context.jpegRepresentation(of: image, colorSpace: rgb))
        return try SCPhotoSource(data: data)
    }

    func testDefaultKeepsOriginalAndDuplicateKeysUseActualDimensions() throws {
        let source = try fixture()
        let edit = SCEditHistory.Edit()
        let original = SCExportOptions()
        var requested = SCExportOptions(dimension: .compact)
        XCTAssertEqual(original.key(source, edit), requested.key(source, edit))
        XCTAssertEqual(try SCExportSession(source).encode(edit, original), source.data)
        XCTAssertEqual(try SCExportSession(source).encode(edit, requested), source.data)
        requested.quality = .balanced
        XCTAssertNotEqual(original.key(source, edit), requested.key(source, edit))
        requested.quality = .high
        requested.format = .heif
        XCTAssertNotEqual(original.key(source, edit), requested.key(source, edit))
    }

    func testFullSizeExportIsNotProofOfAnOriginalOrDraftBackup() throws {
        let source = try fixture()
        let options = SCExportOptions()
        let original = options.key(source, .init())
        var history = SCEditHistory()
        history.change(.brightness, uiValue: 20)
        let edited = options.key(source, history.current)
        let compressed = SCExportOptions(quality: .balanced).key(source, .init())
        XCTAssertEqual(edited.size, original.size)
        let capture = SCExitState(capture: true, backedUp: false, draft: nil, current: history.current,
                                  saved: [edited, compressed], original: original)
        XCTAssertTrue(capture.exported)
        XCTAssertTrue(capture.needsOriginal())
        XCTAssertTrue(capture.needsOriginal(including: edited))
        XCTAssertFalse(capture.needsOriginal(including: original))
        let draft = SCExitState(capture: false, backedUp: false, draft: .init(), current: history.current,
                                saved: [edited], original: original)
        XCTAssertFalse(draft.needsOriginal())
        XCTAssertTrue(draft.exported)
        XCTAssertTrue(draft.needsDraftUpdate)
    }

    func testResizeUsesTheEditedCropAndNeverEnlarges() throws {
        let options = SCExportOptions(dimension: .compact)
        XCTAssertEqual(options.size(for: CGSize(width: 4000, height: 3000)), CGSize(width: 2048, height: 1536))
        XCTAssertEqual(options.size(for: CGSize(width: 511, height: 511)), CGSize(width: 511, height: 511))
        let source = try fixture(width: 1699, height: 2593)
        var edit = SCEditHistory.Edit()
        edit.framing = SCFraming(aspect: 0.5, anchor: CGPoint(x: 1, y: 0))
        let key = options.key(source, edit)
        XCTAssertEqual(key.size, CGSize(width: 1024, height: 2048))
        let saved = try SCPhotoLibrary.Resources(source: source, edit: edit, options: options)
        XCTAssertEqual(saved.type, .jpeg)
        XCTAssertEqual(try SCPhotoSource(data: saved.primary).size, key.size)
    }

    func testCompactCropUsesTheTopLeftPreviewAnchor() throws {
        let bounds = CGRect(x: 0, y: 0, width: 2200, height: 800)
        let red = CIImage(color: CIColor(red: 1, green: 0, blue: 0))
        let blue = CIImage(color: CIColor(red: 0, green: 0, blue: 1))
        let upper = red.cropped(to: CGRect(x: 0, y: 400, width: 2200, height: 400))
        let frame = upper.composited(over: blue.cropped(to: bounds))
        let rgb = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let data = try XCTUnwrap(SCImageRenderer.context.jpegRepresentation(of: frame, colorSpace: rgb))
        let session = SCExportSession(try SCPhotoSource(data: data))
        let options = SCExportOptions(dimension: .compact)
        for y: CGFloat in [0, 1] {
            var edit = SCEditHistory.Edit()
            edit.framing = SCFraming(aspect: 5.5, anchor: CGPoint(x: 0, y: y))
            let pixels = try session.encode(edit, options)
            let output = try XCTUnwrap(CIImage(data: pixels))
            XCTAssertEqual(output.extent.size, CGSize(width: 2048, height: 372))
            var sample = [UInt8](repeating: 0, count: 4)
            let center = CGRect(x: output.extent.midX, y: output.extent.midY, width: 1, height: 1)
            SCImageRenderer.context.render(output, toBitmap: &sample, rowBytes: 4,
                                           bounds: center, format: .RGBA8, colorSpace: rgb)
            XCTAssertGreaterThan(sample[y == 0 ? 0 : 2], 240)
            XCTAssertLessThan(sample[y == 0 ? 2 : 0], 15)
        }
    }

    func testMeasurementAndSharingUseCurrentEditAndQuality() throws {
        let source = try fixture()
        let session = SCExportSession(source)
        var history = SCEditHistory()
        history.change(.brightness, uiValue: 10)
        var options = SCExportOptions(quality: .balanced)
        XCTAssertNil(session.cached(history.current, options))
        let measured = try session.encode(history.current, options)
        let asset = try SCPhotoLibrary.Resources(session: session, edit: history.current, options: options)
        XCTAssertEqual(measured, asset.primary)
        XCTAssertEqual(measured, session.cached(history.current, options))
        let shared = try session.shareData(history.current, options)
        let info = try SCPhotoSource(data: shared)
        XCTAssertEqual(info.size, source.size)
        XCTAssertEqual(info.contentType, .jpeg)
        options.quality = .high
        XCTAssertNil(session.cached(history.current, options))
        options.quality = .balanced
        history.change(.brightness, uiValue: 15)
        XCTAssertNil(session.cached(history.current, options))
        history.undo()
        XCTAssertEqual(measured, session.cached(history.current, options))
        session.clear()
        XCTAssertNil(session.cached(history.current, options))
    }

    func testHEIFUsesMatchingContainerAndSharingDropsGPS() throws {
        try XCTSkipUnless(SCExportOptions.Format.supportsHEIF, "No HEIF encoder on this device")
        let options = SCExportOptions(format: .heif)
        let edit = SCEditHistory.Edit()
        let source = try fixture(width: 301, height: 199)
        let saved = try SCPhotoLibrary.Resources(source: source, edit: edit, options: options)
        XCTAssertEqual(saved.type, .heic)
        XCTAssertEqual(options.format.fileExtension, "heic")
        let encoded = try SCPhotoSource(data: saved.primary)
        XCTAssertEqual(encoded.size, source.size)
        XCTAssertEqual(encoded.contentType, .heic)
        XCTAssertEqual(try SCExportSession(encoded).encode(edit, options), saved.primary)

        let original = try XCTUnwrap(CGImageSourceCreateWithData(encoded.data as CFData, nil))
        let located = NSMutableData()
        let output = try XCTUnwrap(CGImageDestinationCreateWithData(located, UTType.heic.identifier as CFString, 1, nil))
        let gps: [CFString: Any] = [kCGImagePropertyGPSLatitude: 12.3, kCGImagePropertyGPSLatitudeRef: "N",
                                     kCGImagePropertyGPSLongitude: 45.6, kCGImagePropertyGPSLongitudeRef: "E"]
        let metadata: [CFString: Any] = [kCGImagePropertyGPSDictionary: gps, kCGImagePropertyOrientation: 6]
        CGImageDestinationAddImageFromSource(output, original, 0, metadata as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(output))
        func hasLocation(_ data: Data) throws -> Bool {
            let input = try XCTUnwrap(CGImageSourceCreateWithData(data as CFData, nil))
            let info = try XCTUnwrap(CGImageSourceCopyPropertiesAtIndex(input, 0, nil) as? [CFString: Any])
            return info[kCGImagePropertyGPSDictionary] != nil
        }
        XCTAssertTrue(try hasLocation(located as Data))
        let session = SCExportSession(try SCPhotoSource(data: located as Data))
        let shared = try session.shareData(edit, options)
        XCTAssertFalse(try hasLocation(shared))
        XCTAssertEqual(session.source.size, CGSize(width: 199, height: 301))
        let received = try SCPhotoSource(data: shared)
        XCTAssertEqual(received.contentType, .heic)
        XCTAssertEqual(received.size, session.source.size)
        let before = try session.source.preview(maxPixel: 200)
        let after = try received.preview(maxPixel: 200)
        XCTAssertEqual(try XCTUnwrap(before.dataProvider?.data) as Data, try XCTUnwrap(after.dataProvider?.data) as Data)
    }

    func testRawBackupIgnoresExportOptionsAndCopiesNeverClaimRaw() throws {
        let image = try fixture()
        let raw = Data([0x49, 0x49, 0x2a, 0])
        let source = try SCPhotoSource(data: image.data, raw: raw)
        let edit = SCEditHistory.Edit()
        let options = SCExportOptions(quality: .balanced)
        let original = try SCPhotoLibrary.Resources(source: source, edit: nil, options: options)
        XCTAssertEqual(original.primary, image.data)
        XCTAssertEqual(original.alternateDNG, raw)
        let automatic = try SCPhotoLibrary.Resources(source: source, edit: edit)
        XCTAssertEqual(automatic.alternateDNG, raw)
        let copy = try SCPhotoLibrary.Resources(source: source, edit: edit, options: options)
        XCTAssertNil(copy.alternateDNG)
        XCTAssertEqual(copy.type, .jpeg)
    }
}
