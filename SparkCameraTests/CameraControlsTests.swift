import XCTest
import AVFoundation
import UIKit
@testable import SparkCamera

final class CameraControlsTests: XCTestCase {
    private let regular = CMVideoDimensions(width: 4032, height: 3024)
    private let deferred = CMVideoDimensions(width: 5712, height: 4284)
    private let full = CMVideoDimensions(width: 8064, height: 6048)

    func testHeaderKeepsTapTargetsInsideNarrowViewfinder() {
        for width in stride(from: CGFloat(137), through: 430, by: 0.5) {
            let layout = SCCameraHeaderLayout(width: width)
            var previous: CGFloat = 0
            for frame in [layout.home, layout.options, layout.save] + layout.tools {
                XCTAssertGreaterThanOrEqual(frame.width, 44)
                XCTAssertGreaterThanOrEqual(frame.height, 44)
                XCTAssertGreaterThanOrEqual(frame.minX, previous - 0.001)
                XCTAssertLessThanOrEqual(frame.maxX, width)
                previous = frame.maxX
            }
        }
        XCTAssertEqual(SCCameraHeaderLayout(width: 200).tools.count, 1)
        XCTAssertEqual(SCCameraHeaderLayout(width: 225).tools.count, 2)
        XCTAssertEqual(SCCameraHeaderLayout(width: 269).tools.count, 3)
        XCTAssertEqual(SCCameraHeaderLayout(width: 390).save, CGRect(x: 178, y: 2, width: 64, height: 46))
    }

    func testResolutionChoicesRequireTwoDirectJPEGOptions() throws {
        XCTAssertNil(SCPhotoResolution(supported: [], raw: false))
        XCTAssertNil(SCPhotoResolution(supported: [regular, regular, deferred], raw: false))
        XCTAssertNil(SCPhotoResolution(supported: [regular, full], raw: true))
        XCTAssertNil(SCPhotoResolution(supported: [regular, .init(width: 0, height: 1)], raw: false))
        let modes = try XCTUnwrap(SCPhotoResolution(supported: [full, deferred, regular], raw: false))
        XCTAssertEqual(modes.standard.width, regular.width)
        XCTAssertEqual(modes.maximum.width, full.width)
        XCTAssertFalse(SCCameraConfiguration().maximizeResolution)
        XCTAssertTrue(SCCameraConfiguration().mirrorFront)
    }

    func testPerShotLimitNeverExceedsOutputAfterLensChange() throws {
        let modes = try XCTUnwrap(SCPhotoResolution(supported: [full, regular], raw: false))
        XCTAssertEqual(modes.request(maximize: false, limit: full)?.width, regular.width)
        XCTAssertEqual(modes.request(maximize: true, limit: full)?.width, full.width)
        XCTAssertEqual(modes.request(maximize: true, limit: regular)?.height, regular.height)
        let shorter = CMVideoDimensions(width: full.width, height: regular.height)
        XCTAssertFalse(modes.supportsMaximum(limit: shorter))
        XCTAssertEqual(modes.request(maximize: true, limit: shorter)?.width, regular.width)
        XCTAssertNil(modes.request(maximize: true, limit: .init(width: 1920, height: 1080)))
    }

    @MainActor
    func testToolbarAdaptsToResolutionAndManualExposure() throws {
        let toolbar = SCCameraToolBar()
        let settings = SCCameraSettingsManager.CameraSettings(flashState: .off, ratioState: .ratio4_3,
                                                              timerState: .off, whiteBalanceState: .auto, isoState: .iso200)
        var caps = SCCameraCapabilities()
        caps.manual = true
        caps.resolution = SCPhotoResolution(supported: [regular, full], raw: false)
        let config = SCCameraConfiguration(maximizeResolution: true, iso: 200)
        toolbar.configure(settings: settings, config: config, capabilities: caps)
        let scroll = try XCTUnwrap(toolbar.subviews.compactMap { $0 as? UIScrollView }.first)
        let buttons = scroll.subviews.compactMap { $0 as? UIButton }
        let sizeButton = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier == "拍摄分辨率" })
        XCTAssertEqual(sizeButton.menu?.children.count, 2)
        XCTAssertEqual((sizeButton.menu?.children.last as? UIAction)?.state, .on)
        let speed = try XCTUnwrap(buttons.first { $0.accessibilityIdentifier == "快门速度" })
        XCTAssertEqual(speed.accessibilityValue, "锁定当前测光值")
        XCTAssertTrue(speed.menu?.children.contains { $0.title == "恢复自动曝光" } == true)

        for wide in [false, true] {
            toolbar.wide = wide
            toolbar.frame.size = wide ? CGSize(width: 218, height: 122) : CGSize(width: 320, height: 64)
            toolbar.layoutIfNeeded()
            for button in buttons {
                XCTAssertGreaterThanOrEqual(button.bounds.width, 44)
                XCTAssertGreaterThanOrEqual(button.bounds.height, 44)
                XCTAssertLessThanOrEqual(button.frame.maxX, toolbar.bounds.maxX + 0.5)
                XCTAssertLessThanOrEqual(button.frame.maxY, toolbar.bounds.maxY + 0.5)
            }
        }
        caps.resolution = nil
        toolbar.configure(settings: settings, config: config, capabilities: caps)
        XCTAssertTrue(sizeButton.isHidden)
        XCTAssertNil(sizeButton.menu)
    }

    @MainActor
    func testSingleLensOffersNativeReturnOnlyWhileZoomed() throws {
        let selector = SCLensSelectorView()
        selector.update(stops: [1], zoom: 1)
        XCTAssertTrue(selector.isHidden)
        selector.update(stops: [1], zoom: 1.8)
        XCTAssertFalse(selector.isHidden)
        let button = try XCTUnwrap(selector.arrangedSubviews.first as? UIButton)
        var selected: CGFloat?
        selector.onSelect = { selected = $0 }
        button.sendActions(for: .touchUpInside)
        XCTAssertEqual(selected, 1)
        selector.update(stops: [1], zoom: 1)
        XCTAssertTrue(selector.isHidden)
    }
}
