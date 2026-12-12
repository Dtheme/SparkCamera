import Foundation
import RealmSwift
import os

/// The UI owns these settings. The capture queue only receives a value-type snapshot.
final class SCCameraSettingsManager {
    static let shared = SCCameraSettingsManager()
    private static let logger = Logger(subsystem: "dzw.SparkCamera", category: "Settings")
    // Earlier releases derived the schema from their version number, up to 100.
    private static let schemaVersion: UInt64 = 101
    let realm: Realm?
    private var current: SCCameraSettings
    private(set) var resetGeneration = 0

    // These preferences are independent of the Realm schema and remain available
    // if the photo library or the preset database is temporarily inaccessible.
    private enum Key {
        static let mirrorFront = "camera.mirrorFront"
        static let rememberLevel = "camera.rememberLevel"
        static let levelEnabled = "camera.levelEnabled"
        static let countdownFeedback = "camera.countdownFeedback"
        static let maskAppSwitcher = "privacy.maskAppSwitcher"
        static let shootingDefaults = [mirrorFront: true, rememberLevel: false,
                                       levelEnabled: false, countdownFeedback: true]
    }
    private let preferences = UserDefaults.standard

    private static func configuration() throws -> Realm.Configuration {
        let documents = try FileManager.default.url(for: .documentDirectory, in: .userDomainMask,
                                                    appropriateFor: nil, create: true)
        return Realm.Configuration(
            fileURL: documents.appendingPathComponent("SparkCamera.realm"),
            schemaVersion: schemaVersion,
            migrationBlock: { migration, _ in
                migration.enumerateObjects(ofType: SCCameraSettings.className()) { old, new in
                    guard let old, let new else { return }
                    let fields = Set(old.objectSchema.properties.map(\.name))
                    if !fields.contains("isAutoSaveEnabled") { new["isAutoSaveEnabled"] = false }
                    if !fields.contains("autoSaveMode") {
                        let enabled = fields.contains("isAutoSaveEnabled") && old["isAutoSaveEnabled"] as? Bool == true
                        new["autoSaveMode"] = enabled ? 1 : 0
                    }
                }
            })
    }

    private init() {
        preferences.register(defaults: Key.shootingDefaults)
        preferences.register(defaults: [Key.maskAppSwitcher: true])
        do {
            realm = try Realm(configuration: Self.configuration())
        } catch {
            // Neither a locked file nor a failed migration is permission to overwrite user presets.
            realm = nil
            Self.logger.error("Settings unavailable. Changes will remain in memory for this session.")
        }
        if let saved = realm?.object(ofType: SCCameraSettings.self, forPrimaryKey: "default") {
            current = SCCameraSettings(value: saved)
        } else {
            current = .defaultSettings()
        }
    }

    private func save() {
        current.updateTimestamp()
        guard let realm else { return }
        do {
            try realm.write { realm.add(SCCameraSettings(value: current), update: .modified) }
        } catch {
            Self.logger.error("Unable to persist camera settings.")
        }
    }

    var mirrorFront: Bool {
        get { preferences.bool(forKey: Key.mirrorFront) }
        set { preferences.set(newValue, forKey: Key.mirrorFront) }
    }

    var rememberLevel: Bool {
        get { preferences.bool(forKey: Key.rememberLevel) }
        set { preferences.set(newValue, forKey: Key.rememberLevel) }
    }

    var levelEnabled: Bool {
        get { preferences.bool(forKey: Key.levelEnabled) }
        set { preferences.set(newValue, forKey: Key.levelEnabled) }
    }

    var countdownFeedback: Bool {
        get { preferences.bool(forKey: Key.countdownFeedback) }
        set { preferences.set(newValue, forKey: Key.countdownFeedback) }
    }

    var maskAppSwitcher: Bool {
        get { preferences.bool(forKey: Key.maskAppSwitcher) }
        set { preferences.set(newValue, forKey: Key.maskAppSwitcher) }
    }

    /// Replace only the camera record. Privacy settings, presets and drafts are separate.
    func resetShootingSettings() {
        current = .defaultSettings()
        save()
        for key in Key.shootingDefaults.keys { preferences.removeObject(forKey: key) }
        resetGeneration &+= 1
    }

    func restoreAutomaticExposure() {
        current.exposureValue = 0
        current.isoValue = 0
        current.shutterSpeedValue = 0
        current.whiteBalanceMode = SCWhiteBalanceState.auto.rawValue
        save()
    }

    var autoSaveMode: Int {
        get { (0...2).contains(current.autoSaveMode) ? current.autoSaveMode : 0 }
        set {
            current.autoSaveMode = newValue
            current.isAutoSaveEnabled = newValue != 0
            save()
        }
    }

    var compositionGuideMode: Int {
        get { current.compositionGuideMode }
        set { current.compositionGuideMode = newValue; save() }
    }

    var isCompositionGuideVisible: Bool {
        get { current.isCompositionGuideVisible }
        set { current.isCompositionGuideVisible = newValue; save() }
    }

    var flashMode: Int {
        get { current.flashMode }
        set { current.flashMode = newValue; save() }
    }

    var isLivePhotoEnabled: Bool { current.isLivePhotoEnabled }

    var ratioMode: Int {
        get { current.ratioMode }
        set { current.ratioMode = newValue; save() }
    }

    var exposureValue: Float {
        get { current.exposureValue.isFinite ? current.exposureValue : 0 }
        set { current.exposureValue = newValue; save() }
    }

    var isoValue: Float {
        get { current.isoValue.isFinite ? current.isoValue : 0 }
        set { current.isoValue = newValue; save() }
    }

    var whiteBalanceMode: Int {
        get { current.whiteBalanceMode }
        set { current.whiteBalanceMode = newValue; save() }
    }

    var timerMode: Int {
        get { current.timerMode }
        set { current.timerMode = newValue; save() }
    }

    var shutterSpeedValue: Float {
        get { current.shutterSpeedValue.isFinite ? current.shutterSpeedValue : 0 }
        set { current.shutterSpeedValue = newValue; save() }
    }

    struct CameraSettings {
        let flashState: SCFlashState
        let ratioState: SCRatioState
        let timerState: SCTimerState
        let whiteBalanceState: SCWhiteBalanceState
        let isoState: SCISOState
    }

    func getCameraSettings() -> CameraSettings {
        let isoStates: [SCISOState] = [.auto, .iso100, .iso200, .iso400, .iso800]
        return CameraSettings(
            flashState: SCFlashState(rawValue: flashMode) ?? .auto,
            ratioState: SCRatioState(rawValue: ratioMode) ?? .ratio4_3,
            timerState: SCTimerState(rawValue: timerMode) ?? .off,
            whiteBalanceState: SCWhiteBalanceState(rawValue: whiteBalanceMode) ?? .auto,
            isoState: isoStates.first { $0.value == isoValue } ?? .auto
        )
    }
}
