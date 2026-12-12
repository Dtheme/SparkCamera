import XCTest
import UIKit
import ImageIO
import UniformTypeIdentifiers
@testable import SparkCamera

// Test-only data asset. Never fall back to the app's resource bundle.
extension SCPhotoSource {
    static func sample(aspect: CGFloat? = nil) throws -> SCPhotoSource {
        let resources = Bundle(for: SparkCameraTests.self)
        let asset = try XCTUnwrap(NSDataAsset(name: "Studio", bundle: resources))
        return try SCPhotoSource(data: asset.data, aspect: aspect)
    }
}

final class SparkCameraTests: XCTestCase {
    func testFixtureIsOnlyInTheUnitTestBundle() throws {
        XCTAssertNil(NSDataAsset(name: "Studio", bundle: Bundle(for: SCPhotoPreviewVC.self)))
        XCTAssertEqual(try SCPhotoSource.sample().originalSize, CGSize(width: 1920, height: 1254))
    }

    func testCanvasAndControlsStayInsideSafeAreaDuringResize() {
        for width in stride(from: 320, through: 1370, by: 17) {
            for height in stride(from: 360, through: 1370, by: 61) {
                let safe = CGRect(x: 16, y: 40, width: width, height: height)
                for controls: CGFloat in [174, 214] {
                    let stage = SCStageLayout(safeArea: safe, controlsHeight: controls)
                    XCTAssertTrue(safe.contains(stage.canvas))
                    XCTAssertTrue(safe.contains(stage.controls))
                    XCTAssertTrue(stage.canvas.intersection(stage.controls).isEmpty)
                    XCTAssertGreaterThanOrEqual(stage.controls.width, 218)
                    XCTAssertGreaterThanOrEqual(stage.controls.height, controls)
                }
            }
        }
    }

    func testFoldAndSideCameraDoNotCoverControls() {
        for landscape in [true, false] {
            let bounds = CGRect(x: 0, y: 0, width: landscape ? 890 : 626, height: landscape ? 626 : 890)
            let hinge = landscape ? CGRect(x: 425, y: 0, width: 40, height: 626) :
                CGRect(x: 0, y: 425, width: 626, height: 40)
            let camera = CGRect(x: bounds.maxX - 42, y: 160, width: 42, height: 92)
            let layout = SCStageLayout(safeArea: bounds, division: hinge, occlusions: [camera], controlsHeight: 214)
            XCTAssertEqual(layout.sideBySide, landscape)
            for pane in [layout.canvas, layout.controls] {
                XCTAssertTrue(pane.intersection(hinge).isEmpty)
                XCTAssertTrue(pane.intersection(camera).isEmpty)
            }
        }
    }

    func testCroppingIsCenteredAndIntegral() {
        for size in [CGSize(width: 4032, height: 3024), CGSize(width: 3024, height: 4032), CGSize(width: 799, height: 799)] {
            for aspect: CGFloat in [1, 4 / 3, 16 / 9] {
                let rect = SCPhotoSource.crop(in: size, aspect: aspect)
                XCTAssertEqual(rect, rect.integral)
                XCTAssertEqual(rect.midX, size.width / 2, accuracy: 0.5)
                XCTAssertEqual(rect.midY, size.height / 2, accuracy: 0.5)
                XCTAssertEqual(max(rect.width, rect.height) / min(rect.width, rect.height), aspect, accuracy: 0.002)
            }
        }
    }

    func testRawZoomUsesNativeLensAndRegularZoomStaysBelowRequestedValue() {
        let stops: [CGFloat] = [0.5, 1, 3]
        var config = SCCameraConfiguration(zoom: 2.5)
        XCTAssertEqual(config.opticalStop(in: stops), 1)
        config.raw = true
        XCTAssertEqual(config.opticalStop(in: stops), 3)
        config.zoom = 0.2
        XCTAssertEqual(config.opticalStop(in: stops), 0.5)
        config.zoom = 1
        XCTAssertEqual(config.opticalStop(in: stops), 1)
        XCTAssertNil(config.opticalStop(in: []))
    }

    func testParameterRangesHaveNoDeadZones() {
        for parameter in SCFilterParameter.allCases where parameter != .presetTemplates {
            var previous = -Float.infinity
            for ui in stride(from: parameter.minValue, through: parameter.maxValue, by: parameter.step) {
                let value = parameter.uiToEngine(ui)
                XCTAssertGreaterThan(value, previous, parameter.displayName)
                XCTAssertEqual(parameter.engineToUi(value), ui, accuracy: 0.001)
                previous = value
            }
            XCTAssertEqual(parameter.uiToEngine(parameter.defaultValue), SCEditHistory().current.values[parameter.displayName])
        }
    }

    func testUndoRestoresPresetAndCoalescesDrag() {
        var history = SCEditHistory()
        history.select(SCFilterTemplate.templates[1])
        let baseline = history.current
        history.beginDrag()
        for i in 1...90 { history.change(.brightness, uiValue: Float(i)) }
        history.endDrag()
        XCTAssertEqual(history.current.modified, [.brightness])
        history.undo()
        XCTAssertEqual(history.current, baseline)
        history.undo()
        XCTAssertTrue(history.current.isOriginal)
        history.redo()
        XCTAssertEqual(history.current, baseline)
        history.change(.brightness, uiValue: 20)
        XCTAssertFalse(history.canRedo)
        history.change(.brightness, uiValue: nil)
        XCTAssertEqual(history.current, baseline)
    }

    func testLargeExportDoesNotReuseThumbnail() throws {
        let source = try SCPhotoSource.sample(aspect: 1)
        let preview = try source.preview(maxPixel: 180)
        XCTAssertLessThanOrEqual(preview.width, 180)
        let edit = SCFilterTemplate.templates[3].parameters
        let output = try SCImageRenderer.jpeg(source, parameters: edit)
        let result = try SCPhotoSource(data: output)
        XCTAssertEqual(result.size, source.size)
        XCTAssertGreaterThan(result.size.width, 1000)
        XCTAssertTrue(result.isJPEG)
    }

    func testExifRotationAndMirroring() throws {
        let input = try SCPhotoSource.sample().preview(maxPixel: 160)
        for orientation in 1...8 {
            let data = NSMutableData()
            let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, input, [kCGImagePropertyOrientation: orientation] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            let source = try SCPhotoSource(data: data as Data, aspect: 16 / 9)
            let preview = try source.preview(maxPixel: 160)
            XCTAssertEqual(orientation < 5, preview.width > preview.height)
            let bytes = try SCImageRenderer.jpeg(source, parameters: .init())
            let output = try SCPhotoSource(data: bytes)
            XCTAssertEqual(output.size, source.size)
            let before = try pixels(preview)
            let after = try pixels(output.preview(maxPixel: 160))
            XCTAssertEqual(before.count, after.count)
            let difference = zip(before, after).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            XCTAssertLessThan(Double(difference) / Double(before.count), 6, "EXIF orientation \(orientation)")
        }
    }

    func testOffsetCropMatchesPreviewAcrossRotationAndMirroring() throws {
        let image = try SCPhotoSource.sample().preview(maxPixel: 384)
        for orientation in 1...8 {
            let data = NSMutableData()
            let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
            CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation] as CFDictionary)
            XCTAssertTrue(CGImageDestinationFinalize(destination))
            let source = try SCPhotoSource(data: data as Data, aspect: orientation.isMultiple(of: 2) ? 4 / 3 : nil)
            let anchor: CGFloat = (orientation - 1) % 4 < 2 ? 0 : 1
            let frame = SCFraming(aspect: 1, anchor: CGPoint(x: anchor, y: anchor))
            let before = try pixels(frame.preview(source.preview(maxPixel: 384)))
            var edit = SCEditHistory.Edit()
            edit.framing = frame
            let exported = try SCPhotoLibrary.Resources(source: source, edit: edit)
            let copy = try SCPhotoSource(data: exported.primary)
            XCTAssertEqual(copy.size, frame.rect(in: source.size).size)
            let after = try pixels(copy.preview(maxPixel: 384))
            XCTAssertEqual(before.count, after.count)
            let difference = zip(before, after).reduce(0) { $0 + abs(Int($1.0) - Int($1.1)) }
            XCTAssertLessThan(Double(difference) / Double(before.count), 6, "EXIF orientation \(orientation)")
        }
    }

    private func pixels(_ image: CGImage) throws -> [UInt8] {
        // Normalize channel layout, row padding and color space before comparing image content.
        let context = try XCTUnwrap(CGContext(data: nil, width: image.width, height: image.height,
            bitsPerComponent: 8, bytesPerRow: image.width * 4, space: CGColorSpace(name: CGColorSpace.sRGB)!,
            bitmapInfo: CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue))
        context.draw(image, in: CGRect(x: 0, y: 0, width: image.width, height: image.height))
        let data = try XCTUnwrap(context.data)
        return Array(UnsafeBufferPointer(start: data.assumingMemoryBound(to: UInt8.self), count: image.width * image.height * 4))
    }

    func testPortraitSampleMatchesViewfinderAndExport() throws {
        let source = try SCPhotoSource.sample(aspect: 3 / 4)
        let preview = try source.preview(maxPixel: 1024)
        XCTAssertEqual(Double(preview.width) / Double(preview.height), 0.75, accuracy: 0.002)
        let output = try SCImageRenderer.jpeg(source, parameters: .init())
        XCTAssertEqual(try SCPhotoSource(data: output).size, source.size)
        XCTAssertEqual(source.size.width / source.size.height, 0.75, accuracy: 0.002)
    }

    func testPhotoInformationReadsExifAndActualFileSize() throws {
        let image = try SCPhotoSource.sample().preview(maxPixel: 100)
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, UTType.jpeg.identifier as CFString, 1, nil))
        let exif: [CFString: Any] = [kCGImagePropertyExifFNumber: 1.8, kCGImagePropertyExifExposureTime: 0.004,
                                     kCGImagePropertyExifISOSpeedRatings: [320], kCGImagePropertyExifFocalLength: 6.4]
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyExifDictionary: exif] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        let source = try SCPhotoSource(data: data as Data)
        for value in ["ƒ/1.8", "1/250 s", "ISO 320", "6.4 mm",
                      ByteCountFormatter.string(fromByteCount: Int64(data.length), countStyle: .file)] {
            XCTAssertTrue(source.information.contains(value), source.information)
        }
    }

    func testExposureOverlayUsesOnlyExtremeLumaAndNeverChangesPhoto() throws {
        for value: CGFloat in [0, 0.5, 1] {
            let color = CIColor(red: value, green: value, blue: value)
            let image = try XCTUnwrap(SCImageRenderer.context.createCGImage(CIImage(color: color),
                                                                           from: CGRect(x: 0, y: 0, width: 800, height: 400)))
            XCTAssertNil(SCLuminanceHistogram.analyze(image, marking: false).mask)
            let reading = SCLuminanceHistogram.analyze(image, marking: true)
            XCTAssertEqual(reading.bins, SCLuminanceHistogram.distribution(image))
            let mask = try XCTUnwrap(reading.mask)
            XCTAssertEqual(mask.width, 512)
            XCTAssertEqual(mask.height, 256)
            let result = try pixels(mask)
            if value == 0 { XCTAssertGreaterThan(result[0], result[2]) }
            if value == 1 { XCTAssertGreaterThan(result[2], result[0]) }
            if value == 0.5 { XCTAssertEqual(result[3], 0) }
            let original = try pixels(image)
            XCTAssertEqual(original[0], original[2])
            XCTAssertEqual(original[3], 255)
        }
    }

    func testHistogramLevelsAndSampleBudget() throws {
        for white: CGFloat in [0, 1] {
            let image = CIImage(color: CIColor(red: white, green: white, blue: white))
            let cg = try XCTUnwrap(SCImageRenderer.context.createCGImage(image, from: CGRect(x: 0, y: 0, width: 960, height: 480)))
            let values = SCLuminanceHistogram.distribution(cg)
            XCTAssertEqual(values.reduce(0, +), 192 * 96)
            XCTAssertEqual(white == 0 ? values.first : values.last, 192 * 96)
        }
    }

    func testFilmPresetsPreserveStreetShadowsAndNeutralGrays() throws {
        let input = try SCPhotoSource.sample().preview(maxPixel: 440)
        let fuji = try pixels(XCTUnwrap(SCImageRenderer.preview(input, parameters: .fujiFilm)))
        let indices = stride(from: 0, to: fuji.count, by: 4)
        let crushed = indices.filter { max(fuji[$0], fuji[$0 + 1], fuji[$0 + 2]) < 6 }.count
        XCTAssertLessThan(Double(crushed) / Double(input.width * input.height), 0.10)
        let mono = try pixels(XCTUnwrap(SCImageRenderer.preview(input, parameters: .blackAndWhite)))
        let error = indices.map { i in
            Int(max(mono[i], mono[i + 1], mono[i + 2])) - Int(min(mono[i], mono[i + 1], mono[i + 2]))
        }
        XCTAssertLessThanOrEqual(error.max() ?? 0, 2)
    }

    func testPresetsAndPreviouslyInactiveEffectsRender() throws {
        let input = try SCPhotoSource.sample().preview(maxPixel: 172)
        let original = try pixels(input)
        for p in SCFilterTemplate.templates.dropFirst().map(\.parameters) + [.init(grain: 1), .init(glow: 1), .init(edgeStrength: 2)] {
            let result = try XCTUnwrap(SCImageRenderer.preview(input, parameters: p))
            XCTAssertEqual(result.width, input.width)
            XCTAssertFalse(try pixels(result) == original, "No pixel change from \(p)")
        }
    }

    func testUneditedJPEGIsLosslessAndBadDataFails() throws {
        let source = try SCPhotoSource.sample()
        XCTAssertEqual(try SCImageRenderer.jpeg(source, parameters: .init()), source.data)
        XCTAssertThrowsError(try SCPhotoSource(data: Data([0, 1, 2])))
    }

    @MainActor func testObsoletePreviewCannotReplaceLatestSliderValue() throws {
        let renderer = SCPreviewRenderer()
        let input = try SCPhotoSource.sample().preview(maxPixel: 180)
        let latest = expectation(description: "Latest preview")
        for index in 1...25 {
            renderer.submit(input, parameters: .init(brightness: CGFloat(index) / 100)) { result in
                XCTAssertEqual(index, 25)
                XCTAssertNotNil(result)
                latest.fulfill()
            }
        }
        wait(for: [latest], timeout: 8)
    }
}
