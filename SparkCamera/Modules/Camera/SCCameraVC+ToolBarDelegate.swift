import UIKit
import SwiftMessages

extension SCCameraVC {
    func configureTools() {
        configuration.raw = settings.autoSaveMode == 2
        configuration.shutter = settings.shutterSpeedValue
        configuration.iso = settings.isoValue
        configuration.exposure = settings.exposureValue
        configuration.whiteBalance = SCWhiteBalanceState(rawValue: settings.whiteBalanceMode) ?? .auto
        toolBar.onSelect = { [weak self] _, state in self?.selectSetting(state) }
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
                self?.settings.flashMode = mode.rawValue
                self?.refreshTools()
            }
        })
        let titles = ["手动保存", "自动保存 JPEG", "自动保存 DNG + JPEG"]
        let mode = settings.autoSaveMode
        let fallback = mode == 2 && !capabilities.raw
        let text = demo ? "示例" : mode == 0 ? "手动" : mode == 1 ? "JPEG" : fallback ? "JPEG*" : "RAW+"
        autoSaveButton.setTitle(text, for: .normal)
        autoSaveButton.tintColor = mode == 0 ? .white : SCConstants.themeColor
        autoSaveButton.accessibilityLabel = "自动保存"
        autoSaveButton.accessibilityValue = text
        autoSaveButton.menu = UIMenu(title: fallback ? "当前镜头不支持 DNG，将保存 JPEG" : "原片保存方式",
                                     children: titles.enumerated().map { index, title in
            UIAction(title: title, state: mode == index ? .on : .off) { [weak self] _ in
                guard let self, self.ready, !self.busy else { return }
                self.settings.autoSaveMode = index
                self.configuration.raw = index == 2
                self.ready = false
                self.camera.start(self.configuration)
            }
        })
    }

    private func selectSetting(_ state: SCToolState) {
        guard ready, !busy else { return }
        UISelectionFeedbackGenerator().selectionChanged()
        switch state {
        case let ratio as SCRatioState:
            settings.ratioMode = ratio.rawValue
            stage.setNeedsLayout()
            SCConstants.animate { self.stage.layoutIfNeeded() }
        case let timer as SCTimerState: settings.timerMode = timer.rawValue
        case let wb as SCWhiteBalanceState:
            settings.whiteBalanceMode = wb.rawValue
            configuration.whiteBalance = wb
        case let iso as SCISOState:
            settings.isoValue = iso.value
            configuration.iso = iso.value
        case let speed as SCShutterSpeedState:
            settings.shutterSpeedValue = speed.value
            configuration.shutter = speed.value
        default: return
        }
        refreshTools()
        if !demo && !(state is SCRatioState) && !(state is SCTimerState) {
            ready = false
            camera.start(configuration)
        }
    }
}
