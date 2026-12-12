import UIKit

extension SCCameraVC {
    func configureTools() {
        configuration.raw = settings.autoSaveMode == 2
        configuration.shutter = settings.shutterSpeedValue
        configuration.iso = settings.isoValue
        configuration.exposure = settings.exposureValue
        configuration.whiteBalance = SCWhiteBalanceState(rawValue: settings.whiteBalanceMode) ?? .auto
        toolBar.onSelect = { [weak self] _, state in self?.selectSetting(state) }
        toolBar.onResolution = { [weak self] high in
            guard let self, self.ready, !self.busy, self.capabilities.resolution != nil,
                  self.configuration.maximizeResolution != high else { return }
            self.configuration.maximizeResolution = high
            self.applyCameraTools()
        }
        toolBar.onAutoExposure = { [weak self] in
            guard let self, self.ready, !self.busy, self.configuration.manual else { return }
            if self.configuration.iso > 0 { self.settings.isoValue = 0 }
            if self.configuration.shutter > 0 { self.settings.shutterSpeedValue = 0 }
            self.configuration.iso = 0
            self.configuration.shutter = 0
            self.applyCameraTools()
        }
        toolBar.onExposure = { [weak self] value, finished in
            guard let self else { return }
            self.configuration.exposure = value
            self.camera.setExposure(value)
            if finished { self.settings.exposureValue = value }
        }
        refreshTools()
    }

    func refreshTools() {
        let state = settings.getCameraSettings()
        toolBar.configure(settings: state, config: configuration, capabilities: capabilities)
        let flash = capabilities.flash ? state.flashState : .off
        flashButton.setImage(flash.icon, for: .normal)
        flashButton.accessibilityValue = flash.title
        flashButton.tintColor = flash == .on ? SCConstants.themeColor : .white
        flashButton.menu = UIMenu(title: "闪光灯", children: [SCFlashState.auto, .on, .off].map { mode in
            UIAction(title: mode.title, image: mode.icon, state: flash == mode ? .on : .off) { [weak self] _ in
                guard let self, self.ready, !self.busy, self.settings.flashMode != mode.rawValue else { return }
                self.settings.flashMode = mode.rawValue
                self.refreshTools()
            }
        })
        let titles = ["手动保存", "自动保存 JPEG", "自动保存 DNG + JPEG"]
        let mode = settings.autoSaveMode
        let fallback = mode == 2 && !capabilities.raw
        let text = mode == 0 ? "手动" : mode == 1 ? "JPEG" : fallback ? "JPEG*" : "RAW+"
        autoSaveButton.setTitle(text, for: .normal)
        autoSaveButton.tintColor = mode == 0 ? .white : SCConstants.themeColor
        autoSaveButton.accessibilityLabel = "自动保存"
        autoSaveButton.accessibilityValue = fallback ? "当前镜头仅保存 JPEG" : titles[mode]
        autoSaveButton.menu = UIMenu(title: fallback ? "当前镜头不支持 DNG，将保存 JPEG" : "原片保存方式",
                                     children: titles.enumerated().map { index, title in
            UIAction(title: title, state: mode == index ? .on : .off) { [weak self] _ in
                guard let self, self.ready, !self.busy, self.settings.autoSaveMode != index else { return }
                self.settings.autoSaveMode = index
                // Moving between manual save and automatic JPEG does not affect the capture pipeline.
                if self.configuration.raw == (index == 2) { self.refreshTools(); return }
                self.configuration.raw = index == 2
                self.applyCameraTools()
            }
        })
    }

    private func applyCameraTools() {
        UISelectionFeedbackGenerator().selectionChanged()
        ready = false
        camera.start(configuration)
    }

    private func selectSetting(_ state: SCToolState) {
        guard ready, !busy else { return }
        switch state {
        case let ratio as SCRatioState:
            guard settings.ratioMode != ratio.rawValue else { return }
            settings.ratioMode = ratio.rawValue
            stage.setNeedsLayout()
            SCConstants.animate { self.stage.layoutIfNeeded() }
        case let timer as SCTimerState:
            guard settings.timerMode != timer.rawValue else { return }
            settings.timerMode = timer.rawValue
        case let wb as SCWhiteBalanceState:
            guard configuration.whiteBalance != wb else { return }
            settings.whiteBalanceMode = wb.rawValue
            configuration.whiteBalance = wb
        case let iso as SCISOState:
            guard configuration.iso != iso.value else { return }
            settings.isoValue = iso.value
            configuration.iso = iso.value
        case let speed as SCShutterSpeedState:
            guard configuration.shutter != speed.value else { return }
            settings.shutterSpeedValue = speed.value
            configuration.shutter = speed.value
        default: return
        }
        if state is SCRatioState || state is SCTimerState {
            UISelectionFeedbackGenerator().selectionChanged()
            refreshTools()
        } else { applyCameraTools() }
    }
}
