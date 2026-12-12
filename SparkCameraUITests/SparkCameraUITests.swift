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
    private func startHome() -> XCUIApplication {
        continueAfterFailure = false
        let app = XCUIApplication()
        XCUIDevice.shared.orientation = .portrait
        app.launch()
        XCTAssertTrue(app.buttons["导入照片"].waitForExistence(timeout: 12))
        XCTAssertTrue(app.buttons["拍摄选项"].waitForExistence(timeout: 5))
        XCTAssertTrue(app.buttons["拍摄"].waitForExistence(timeout: 5))
        return app
    }

    @MainActor
    func testHomeGalleryRecommendationsAndPinnedGuide() throws {
        let app = startHome()
        let gallery = app.scrollViews["构图画册"]
        let guide = app.buttons["取景构图"]
        let show = app.buttons["显示构图线"]
        let hide = app.buttons["隐藏构图线"]
        XCTAssertTrue(gallery.waitForExistence(timeout: 5))
        try XCTSkipIf(hide.exists, "保留设备上已开启的构图线设置。")
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        defer {
            XCUIDevice.shared.orientation = .portrait
            if hide.exists {
                // Return to Highland before restoring visibility, even after a failed assertion.
                for _ in 0..<2 where gallery.value as? String != "1 / 3" { gallery.swipeRight() }
                hide.tap()
                XCTAssertTrue(show.waitForExistence(timeout: 5))
            }
        }

        func checkPage(_ number: Int, guide title: String) {
            let position = NSPredicate(format: "value == %@", "\(number) / 3")
            let recommendation = NSPredicate(format: "value == %@ AND isHittable == YES", title)
            wait(for: [expectation(for: position, evaluatedWith: gallery),
                       expectation(for: recommendation, evaluatedWith: guide)], timeout: 6)
        }

        checkPage(1, guide: "水平对称")
        gallery.swipeLeft()
        checkPage(2, guide: "汇聚线")
        record("Arcade")
        gallery.swipeLeft()
        checkPage(3, guide: "三分法")
        record("Coast")
        XCUIDevice.shared.orientation = .landscapeLeft
        checkPage(3, guide: "三分法")
        XCTAssertTrue(app.frame.contains(guide.frame))
        XCTAssertTrue(show.isHittable)
        XCTAssertFalse(guide.frame.intersects(show.frame))
        record("HomeWide")
        XCUIDevice.shared.orientation = .portrait
        checkPage(3, guide: "三分法")
        gallery.swipeRight()
        checkPage(2, guide: "汇聚线")
        gallery.swipeRight()
        checkPage(1, guide: "水平对称")

        // Only the first page may toggle the remembered camera guide. Paging alone
        // must not replace it with the recommendations for Arcade or Coast.
        show.tap()
        XCTAssertTrue(hide.waitForExistence(timeout: 5))
        let pinned = try XCTUnwrap(guide.value as? String)
        XCTAssertFalse(pinned.isEmpty)
        gallery.swipeLeft()
        checkPage(2, guide: pinned)
        XCTAssertTrue(hide.isHittable)
        gallery.swipeLeft()
        checkPage(3, guide: pinned)
        XCTAssertTrue(hide.isHittable)
        gallery.swipeRight()
        checkPage(2, guide: pinned)
        gallery.swipeRight()
        checkPage(1, guide: pinned)
        hide.tap()
        XCTAssertTrue(show.waitForExistence(timeout: 5))
        checkPage(1, guide: "水平对称")
    }

    @MainActor
    func testUnavailableCameraKeepsImportAndHomeReachableAfterRotation() {
        let app = startHome()
        record("Home")
        let guides = app.buttons["取景构图"]
        let show = app.buttons["显示构图线"]
        if show.exists {
            show.tap()
            XCTAssertTrue(app.buttons["隐藏构图线"].waitForExistence(timeout: 4))
            record("HomeGuide")
            app.buttons["隐藏构图线"].tap()
            XCTAssertTrue(show.waitForExistence(timeout: 4))
        }
        XCTAssertTrue(guides.isHittable)
        app.buttons["拍摄"].tap()
        let home = app.buttons["返回首页"]
        XCTAssertTrue(home.waitForExistence(timeout: 5))
        let library = app.buttons["导入照片"]
        let shutter = app.buttons["快门"]
        defer { XCUIDevice.shared.orientation = .portrait }
        for orientation: UIDeviceOrientation in [.portrait, .landscapeLeft] {
            XCUIDevice.shared.orientation = orientation
            let ready = NSPredicate(format: "isHittable == YES AND isEnabled == YES")
            wait(for: [expectation(for: ready, evaluatedWith: library),
                       expectation(for: ready, evaluatedWith: home)], timeout: 6)
            XCTAssertFalse(shutter.exists && shutter.isEnabled)
            XCTAssertTrue(app.frame.contains(library.frame))
            XCTAssertFalse(library.frame.intersects(home.frame))
            record(orientation == .portrait ? "Camera" : "CameraRotated")
        }
        home.tap()
        XCTAssertTrue(app.buttons["拍摄"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testGuideAndCameraSettingsMenu() {
        let app = startHome()
        let options = app.buttons["拍摄选项"]
        for entry in ["操作指南", "相机设置"] {
            options.tap()
            let menu = app.buttons.matching(NSPredicate(format: "label == %@ AND identifier != '首页操作指南'", entry)).firstMatch
            XCTAssertTrue(menu.waitForExistence(timeout: 5))
            menu.tap()
            let done = app.buttons["关闭" + entry]
            XCTAssertTrue(done.waitForExistence(timeout: 5))
            record(entry == "操作指南" ? "Guide" : "Settings")
            done.tap()
            XCTAssertTrue(done.waitForNonExistence(timeout: 5))
            XCTAssertTrue(options.waitForExistence(timeout: 5))
        }
        XCTAssertTrue(app.buttons["导入照片"].isHittable)
    }

    // Opt in only on a disposable simulator seeded with Studio.jpg via simctl addmedia.
    // The app has no fixture loading path or test launch switch. All imports use PHPicker.
    #if SPARK_TEST_PHOTOS
    @MainActor
    private func importFixture(_ home: XCUIApplication? = nil) -> XCUIApplication {
        let app = home ?? startHome()
        app.buttons["导入照片"].tap()
        // Photo labels contain localized descriptions and dates. Locate a visible asset
        // by the thumbnail geometry instead of relying on a particular system language.
        XCTAssertTrue(app.buttons["拍摄"].waitForNonExistence(timeout: 8))
        let deadline = Date().addingTimeInterval(15)
        let gridItem = app.images["PXGGridLayout-Info"].firstMatch
        var thumbnail: XCUIElement? = gridItem.waitForExistence(timeout: 4) ? gridItem : nil
        while thumbnail == nil && Date() < deadline {
            for type: XCUIElement.ElementType in [.image, .cell, .button] {
                let candidates = app.descendants(matching: type).allElementsBoundByIndex
                thumbnail = candidates.prefix(24).first { element in
                    let rect = element.frame
                    let side = min(rect.width, rect.height)
                    return side >= 60 && side <= 340 && abs(rect.width - rect.height) < side * 0.15 &&
                        element.isHittable
                }
                if thumbnail != nil { break }
            }
            if thumbnail == nil { RunLoop.current.run(until: Date().addingTimeInterval(0.25)) }
        }
        guard let thumbnail else {
            XCTFail("PHPicker did not show a photo. Seed an isolated simulator with Fixtures.xcassets/Studio.dataset/Studio.jpg.")
            return app
        }
        thumbnail.tap()
        XCTAssertTrue(app.cells["富士胶片"].waitForExistence(timeout: 15))
        // Fail before any write, preset change or screenshot if the picker returned a different size.
        let detail = app.buttons["导出设置"]
        let fixture = expectation(for: NSPredicate(format: "value CONTAINS '1920 × 1254'"), evaluatedWith: detail)
        wait(for: [fixture], timeout: 6)
        return app
    }

    @MainActor
    func testExportFormatSizeAndQuality() {
        let app = importFixture()
        let export = app.buttons["导出设置"]
        export.tap()
        let formats = app.segmentedControls["文件格式"]
        XCTAssertTrue(formats.waitForExistence(timeout: 5))
        let heif = formats.buttons["HEIF"]
        let format = heif.exists && heif.isEnabled ? "HEIF" : "JPEG"
        formats.buttons[format].tap()
        app.segmentedControls["输出尺寸"].buttons["长边 2048"].tap()
        app.segmentedControls["导出画质"].buttons["均衡"].tap()
        let bytes = app.buttons["导出文件大小"]
        bytes.tap()
        wait(for: [expectation(for: NSPredicate(format: "label CONTAINS '文件约'"), evaluatedWith: bytes)], timeout: 12)
        record("Export")
        app.buttons["完成"].firstMatch.tap()
        XCTAssertTrue(formats.waitForNonExistence(timeout: 5))
        let settings = export.value as? String ?? ""
        XCTAssertTrue(settings.contains(format), settings)
        XCTAssertTrue(settings.contains("均衡"), settings)
        XCTAssertTrue(settings.contains("1920 × 1254"), "Export should not upscale the fixture.")
    }

    @MainActor
    func testFilterStrengthFineAdjustmentAndFullscreen() {
        let app = importFixture()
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
        let app = importFixture()
        let crop = app.buttons["重新构图"]
        XCTAssertTrue(crop.waitForExistence(timeout: 8))
        app.cells["富士胶片"].tap()
        crop.tap()
        app.buttons["1:1"].tap()
        let selection = app.descendants(matching: .any)["裁切选区"].firstMatch
        selection.coordinate(withNormalizedOffset: CGVector(dx: 0.34, dy: 0.5)).tap()
        XCTAssertTrue(app.buttons["裁切居中"].isEnabled)
        app.buttons["裁切居中"].tap()
        XCTAssertFalse(app.buttons["裁切居中"].isEnabled)
        app.buttons["裁切辅助线"].tap()
        app.cells["黄金螺旋"].tap()
        app.buttons["切换方向"].tap()
        record("Spiral")
        app.buttons["完成构图"].tap()
        XCTAssertEqual(app.buttons["裁切辅助线"].value as? String, "螺旋·左下")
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
        let app = importFixture()
        let filter = app.cells["富士胶片"]
        XCTAssertTrue(filter.waitForExistence(timeout: 8))
        filter.tap()
        app.buttons["更多操作"].tap()
        app.buttons["保存为预设"].firstMatch.tap()
        let field = app.alerts.textFields.firstMatch
        let confirm = app.alerts.buttons["保存"]
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        XCTAssertFalse(confirm.isEnabled)
        // Only manage a uniquely named preset created by this test. Existing names
        // are rejected by the editor before the save action can be used.
        let name = String(Int.random(in: 1_000_000_000...9_999_999_999))
        field.typeText(name)
        XCTAssertTrue(confirm.isEnabled)
        confirm.tap()
        let item = app.cells[name]
        XCTAssertTrue(item.waitForExistence(timeout: 5))
        item.press(forDuration: 0.8)
        app.buttons["重命名"].firstMatch.tap()
        XCTAssertTrue(field.waitForExistence(timeout: 5))
        field.typeText("7")
        confirm.tap()
        let renamed = app.cells[name + "7"]
        XCTAssertTrue(renamed.waitForExistence(timeout: 5))
        renamed.press(forDuration: 0.8)
        app.buttons["删除预设"].firstMatch.tap()
        XCTAssertTrue(app.alerts.staticTexts["删除「" + name + "7」？"].firstMatch.waitForExistence(timeout: 5))
        app.alerts.buttons["删除"].tap()
        XCTAssertTrue(item.waitForNonExistence(timeout: 4))
        XCTAssertTrue(renamed.waitForNonExistence(timeout: 4))
        XCTAssertTrue(app.buttons["还原原图"].isEnabled)
    }

    @MainActor
    func testSaveDraftReopenAfterLaunchAndDeleteOnlyCreatedDraft() throws {
        let app = startHome()
        let drafts = app.buttons["本机草稿"]
        let resume = app.buttons["继续编辑"]
        XCTAssertTrue(drafts.waitForExistence(timeout: 5))
        // Existing drafts are private. Only exercise deletion on an empty test installation.
        try XCTSkipIf(resume.waitForExistence(timeout: 2) || (drafts.value as? String) != "0 份",
                      "Requires an isolated simulator without existing drafts.")
        _ = importFixture(app)
        app.cells["富士胶片"].tap()
        app.buttons["滤镜强度"].tap()
        app.buttons["减小参数"].tap()
        let slider = app.sliders["参数值"]
        XCTAssertEqual(slider.value as? String, "99%")
        app.buttons["更多操作"].tap()
        app.buttons["存为草稿"].firstMatch.tap()
        let home = app.buttons["返回首页"]
        let ready = NSPredicate(format: "isEnabled == YES AND isHittable == YES")
        wait(for: [expectation(for: ready, evaluatedWith: home)], timeout: 10)
        home.tap()
        XCTAssertTrue(resume.waitForExistence(timeout: 8))
        XCTAssertEqual(drafts.value as? String, "1 份")
        record("HomeDraft")

        app.terminate()
        app.launch()
        XCTAssertTrue(resume.waitForExistence(timeout: 10))
        resume.tap()
        let strength = app.buttons["滤镜强度"]
        XCTAssertTrue(strength.waitForExistence(timeout: 8))
        strength.tap()
        XCTAssertTrue(slider.waitForExistence(timeout: 5))
        XCTAssertEqual(slider.value as? String, "99%")
        home.tap()
        XCTAssertTrue(drafts.waitForExistence(timeout: 5))
        XCTAssertEqual(drafts.value as? String, "1 份")
        drafts.tap()
        let cells = app.cells.matching(identifier: "草稿作品")
        XCTAssertTrue(cells.firstMatch.waitForExistence(timeout: 5))
        guard cells.count == 1 else {
            XCTFail("Expected exactly one newly created draft. Leaving all drafts untouched.")
            return
        }
        record("Drafts")
        cells.firstMatch.swipeLeft()
        let confirm = app.alerts.buttons["删除"].firstMatch
        // A full swipe can present the confirmation immediately.
        if !confirm.exists { app.buttons["删除"].firstMatch.tap() }
        XCTAssertTrue(confirm.waitForExistence(timeout: 5))
        confirm.tap()
        XCTAssertTrue(cells.firstMatch.waitForNonExistence(timeout: 5))
    }

    @MainActor
    func testSaveInIsolatedLibrary() {
        let app = importFixture()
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
        app.buttons["返回首页"].tap()
        XCTAssertTrue(app.buttons["导入照片"].waitForExistence(timeout: 5))
    }

    @MainActor
    func testEditRotateUndoAndReturnHome() {
        let app = importFixture()
        defer { XCUIDevice.shared.orientation = .portrait }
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
        app.buttons["返回首页"].tap()
        let library = app.buttons["导入照片"]
        XCTAssertTrue(library.waitForExistence(timeout: 5))
        wait(for: [expectation(for: hittable, evaluatedWith: library)], timeout: 5)
    }
    #endif
    #endif
}
