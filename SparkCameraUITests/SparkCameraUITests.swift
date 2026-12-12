import XCTest

final class SparkCameraUITests: XCTestCase {
    @MainActor
    private func record(_ name: String) {
        // Screen coordinates track rotation. App snapshots can stay portrait on a landscape simulator.
        let shot = XCTAttachment(screenshot: XCUIScreen.main.screenshot())
        shot.name = name
        shot.lifetime = .keepAlways
        add(shot)
    }

    #if targetEnvironment(simulator)
    @MainActor
    func testTimerCanBeCancelled() {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-SparkCameraUITests"]
        app.launch()
        let timer = app.buttons["延时拍摄"]
        XCTAssertTrue(timer.waitForExistence(timeout: 12))
        timer.tap()
        app.buttons["10秒"].firstMatch.tap()
        let shutter = app.buttons["快门"]
        shutter.tap()
        XCTAssertEqual(shutter.label, "取消倒计时")
        XCTAssertFalse(app.buttons["导入照片"].isEnabled)
        shutter.tap()
        XCTAssertEqual(shutter.label, "试拍示例")
        XCTAssertTrue(app.buttons["导入照片"].isEnabled)
        timer.tap()
        app.buttons["关闭"].firstMatch.tap()
    }

    // Opt in on a disposable simulator with photos-add access. Never write to a developer's library by default.
    #if SPARK_TEST_PHOTOS
    @MainActor
    func testSaveInIsolatedLibrary() {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-SparkCameraUITests"]
        app.launch()
        let shutter = app.buttons["快门"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 12))
        shutter.tap()
        let filter = app.cells["富士胶片"]
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.tap()
        let save = app.buttons["保存照片"]
        save.tap()
        let saved = expectation(for: NSPredicate(format: "label == '已保存'"), evaluatedWith: save)
        wait(for: [saved], timeout: 15)
        XCTAssertFalse(save.isEnabled)
        app.buttons["撤销"].tap()
        XCTAssertTrue(save.isEnabled)
        app.buttons["重做"].tap()
        XCTAssertFalse(save.isEnabled)
        app.buttons["返回相机"].tap()
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
    }
    #endif
    #endif

    @MainActor
    func testEditRotateUndoAndReturnToCamera() throws {
        #if !targetEnvironment(simulator)
        throw XCTSkip("Uses the simulator sample camera.")
        #else
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-SparkCameraUITests"]
        app.launch()
        let shutter = app.buttons["快门"]
        XCTAssertTrue(shutter.waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["导入照片"].isHittable)
        record("Camera")
        shutter.tap()
        let brightness = app.buttons["亮度"]
        XCTAssertTrue(brightness.waitForExistence(timeout: 8))
        let filter = app.cells["富士胶片"]
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.tap()
        XCTAssertTrue(app.buttons["撤销"].isEnabled)
        app.buttons["更多操作"].tap()
        app.buttons["亮度直方图"].firstMatch.tap()
        XCTAssertTrue(app.descendants(matching: .any)["亮度直方图"].firstMatch.waitForExistence(timeout: 4))
        record("Film")
        brightness.tap()
        let slider = app.sliders["参数值"]
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        slider.adjust(toNormalizedSliderPosition: 0.72)
        XCUIDevice.shared.orientation = .landscapeLeft
        let hittable = NSPredicate(format: "isHittable == YES")
        let sliderReady = expectation(for: hittable, evaluatedWith: slider)
        let saveReady = expectation(for: hittable, evaluatedWith: app.buttons["保存照片"])
        wait(for: [sliderReady, saveReady], timeout: 5)
        // Duo's outer display and floating windows can stay tall after a physical rotation.
        // Verify the placement of controls relative to the actual viewport.
        let window = app.frame
        let save = app.buttons["保存照片"]
        XCTAssertTrue(window.contains(slider.frame))
        XCTAssertTrue(window.contains(save.frame))
        XCTAssertFalse(slider.frame.intersects(save.frame))
        if window.width > max(550, window.height * 1.12) {
            XCTAssertGreaterThan(slider.frame.midX, window.midX)
            record("Wide")
        } else {
            XCTAssertGreaterThan(slider.frame.midY, window.midY)
            record("Compact")
        }
        app.buttons["撤销"].tap()
        XCTAssertTrue(app.buttons["重做"].isEnabled)
        app.buttons["重做"].tap()
        app.buttons["还原原图"].tap()
        app.buttons["返回相机"].tap()
        XCTAssertTrue(shutter.waitForExistence(timeout: 5))
        XCUIDevice.shared.orientation = .portrait
        wait(for: [expectation(for: hittable, evaluatedWith: shutter)], timeout: 5)
        #endif
    }
}
