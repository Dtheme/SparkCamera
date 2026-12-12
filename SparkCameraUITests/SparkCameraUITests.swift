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
    private func startCamera() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launchArguments = ["-SparkCameraUITests"]
        app.launch()
        XCTAssertTrue(app.buttons["快门"].waitForExistence(timeout: 12))
        return app
    }

    @MainActor
    func testGuideOrientationRecallAndFocusLock() {
        let app = startCamera()
        let grid = app.buttons["构图辅助线"]
        grid.tap()
        let spiral = app.cells["黄金螺旋"]
        XCTAssertTrue(spiral.waitForExistence(timeout: 4))
        spiral.tap()
        app.buttons["切换方向"].tap()
        record("Spiral")
        app.buttons["完成构图"].tap()
        XCTAssertEqual(grid.value as? String, "螺旋·左下")
        grid.tap()
        XCTAssertEqual(grid.value as? String, "关闭")
        grid.tap()
        XCTAssertEqual(grid.value as? String, "螺旋·左下")
        app.coordinate(withNormalizedOffset: CGVector(dx: 0.45, dy: 0.37)).press(forDuration: 0.7)
        let unlock = app.buttons["解除锁定"]
        XCTAssertTrue(unlock.waitForExistence(timeout: 3))
        record("Focus")
        unlock.tap()
        XCTAssertFalse(unlock.exists)
        grid.press(forDuration: 0.7)
        app.cells["三分法"].tap()
        record("Thirds")
        app.buttons["完成构图"].tap()
        XCTAssertEqual(grid.value as? String, "三分法")
    }

    @MainActor
    func testFilterStrengthFineAdjustmentAndFullscreen() {
        let app = startCamera()
        app.buttons["快门"].tap()
        let filter = app.cells["富士胶片"]
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.tap()
        app.buttons["滤镜强度"].tap()
        let value = app.sliders["参数值"]
        XCTAssertTrue(value.waitForExistence(timeout: 4))
        app.buttons["减小参数"].tap()
        XCTAssertEqual(value.value as? String, "99%")
        app.buttons["撤销"].tap()
        XCTAssertEqual(value.value as? String, "100%")
        app.buttons["重做"].tap()
        XCTAssertEqual(value.value as? String, "99%")
        app.buttons["还原参数"].tap()
        XCTAssertEqual(value.value as? String, "100%")
        value.adjust(toNormalizedSliderPosition: 0.55)
        record("Strength")
        let photo = app.images["照片预览"]
        photo.tap()
        let exit = app.buttons["退出全屏"]
        XCTAssertTrue(exit.waitForExistence(timeout: 4))
        XCTAssertFalse(app.buttons["保存照片"].exists)
        photo.doubleTap()
        record("Detail")
        exit.tap()
        XCTAssertTrue(value.waitForExistence(timeout: 4))
        XCTAssertTrue(app.buttons["保存照片"].isHittable)
    }

    @MainActor
    func testReframeGuideUndoAndReset() {
        let app = startCamera()
        app.buttons["快门"].tap()
        let crop = app.buttons["重新构图"]
        XCTAssertTrue(crop.waitForExistence(timeout: 8))
        app.cells["富士胶片"].tap()
        crop.tap()
        app.buttons["1:1"].tap()
        let selection = app.descendants(matching: .any)["裁切选区"].firstMatch
        selection.coordinate(withNormalizedOffset: CGVector(dx: 0.5, dy: 0.34)).tap()
        app.buttons["裁切辅助线"].tap()
        app.cells["黄金螺旋"].tap()
        app.buttons["完成构图"].tap()
        record("Reframe")
        app.buttons["完成裁切"].tap()
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        XCTAssertEqual(crop.value as? String, "已裁切")
        app.buttons["撤销"].tap()
        XCTAssertEqual(crop.value as? String, "原比例")
        app.buttons["重做"].tap()
        XCTAssertEqual(crop.value as? String, "已裁切")
        crop.tap()
        app.buttons["4:5"].tap()
        app.buttons["横竖切换"].tap()
        app.buttons["取消裁切"].tap()
        XCTAssertTrue(crop.waitForExistence(timeout: 5))
        app.buttons["还原原图"].tap()
        XCTAssertEqual(crop.value as? String, "原比例")
        XCTAssertFalse(app.buttons["还原原图"].isEnabled)
        app.buttons["撤销"].tap()
        XCTAssertEqual(crop.value as? String, "已裁切")
    }

    @MainActor
    func testCustomRecipeLifecycle() {
        let app = startCamera()
        app.buttons["快门"].tap()
        let filter = app.cells["富士胶片"]
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.tap()
        app.buttons["更多操作"].tap()
        app.buttons["保存为预设"].firstMatch.tap()
        let field = app.alerts.textFields.firstMatch
        let confirm = app.alerts.buttons["保存"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        field.typeText("F12")
        confirm.tap()
        let item = app.cells["F12"]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.press(forDuration: 0.8)
        app.buttons["重命名"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("x")
        confirm.tap()
        let renamed = app.cells["F12x"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 5))
        renamed.press(forDuration: 0.8)
        app.buttons["删除预设"].firstMatch.tap()
        app.alerts.buttons["删除"].tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 4))
        XCTAssertTrue(renamed.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["还原原图"].isEnabled)
    }

    @MainActor
    func testGuideAndCameraSettingsMenu() {
        let app = startCamera()
        let options = app.buttons["拍摄选项"]
        options.tap()
        app.buttons["操作指南"].firstMatch.tap()
        let done = app.buttons["关闭操作指南"]
        XCTAssertTrue(done.waitForExistence(timeout: 5))
        record("Guide")
        done.tap()
        options.tap()
        app.buttons["恢复自动测光与白平衡"].firstMatch.tap()
        XCTAssertTrue(app.buttons["快门"].isEnabled)
    }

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
        let histogram = app.buttons["亮度直方图"]
        let percentages = histogram.value as? String
        XCTAssertNotNil(percentages)
        histogram.tap()
        XCTAssertTrue(histogram.isSelected)
        XCTAssertEqual(histogram.value as? String, percentages)
        record("Warnings")
        histogram.tap()
        XCTAssertFalse(histogram.isSelected)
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
