<div align="center">

<img src="docs/assets/brand/SparkCamera.png" width="88" height="88" alt="Spark Camera" />

# Spark Camera

<p>
  A photography studio for iPhone and iPad.<br />Plan a frame, take a picture, and return to an editable draft on your device.
</p>

<p>
  <a href="SparkCamera.xcodeproj/project.pbxproj"><img src="https://img.shields.io/badge/iOS-15%2B-25434A?style=flat-square&labelColor=172D33" alt="iOS 15+" /></a>
  <a href="SparkCamera.xcworkspace"><img src="https://img.shields.io/badge/Xcode-27.2-25434A?style=flat-square&labelColor=172D33" alt="Xcode 27.2" /></a>
  <a href="SparkCamera/Modules"><img src="https://img.shields.io/badge/Swift-UIKit-25434A?style=flat-square&labelColor=172D33" alt="Swift and UIKit" /></a>
  <a href="SparkCamera/Modules/PhotoPreview/Models/SCImageRenderer.swift"><img src="https://img.shields.io/badge/Core_Image-sRGB-25434A?style=flat-square&labelColor=172D33" alt="Core Image, sRGB" /></a>
</p>

<p>
  <a href="#installation">Installation</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#capabilities">Capabilities</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#drafts-and-export">Drafts and export</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#shortcuts-and-gestures">Gestures</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#development">Development</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="README.zh-CN.md">简体中文</a>
</p>

</div>

<p align="center">
  <picture>
    <source media="(max-width: 700px) and (prefers-color-scheme: dark)" srcset="docs/assets/screenshots/gallery-narrow-dark.jpg" />
    <source media="(max-width: 700px)" srcset="docs/assets/screenshots/gallery-narrow-light.jpg" />
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/screenshots/gallery-wide-dark.jpg" />
    <img src="docs/assets/screenshots/gallery-wide-light.jpg" width="100%" alt="The studio, film editor and golden spiral crop tool" />
  </picture>
</p>

## Installation

```sh
git clone https://github.com/Dtheme/SparkCamera.git
cd SparkCamera
open SparkCamera.xcworkspace
```

Use Xcode 27.2, select the `SparkCamera` scheme and press ⌘R. To run on a physical device, select your development team under **Signing & Capabilities** and choose a unique bundle identifier if needed. The workspace includes the locked Pods.

The app targets iOS 15 and later. Its interface is in Simplified Chinese. You can import, edit and export photos in Simulator. Live capture and lens controls require a device with a camera.

## Capabilities

| Task | What you can do |
| --- | --- |
| Start a session | Go straight to the studio. Tap the camera to shoot, the stack of prints to import or the album to open your drafts. No setup tour or permissions are required to open the studio. Long-press the app icon for either shortcut. |
| Plan a frame | Swipe between a lake, an arcade and a sailboat to try symmetry, leading lines and thirds. Tap **显示辅助线** to carry a guide into the viewfinder or tap its name to choose from 22 variations across 15 families. |
| Capture | Choose lenses, resolution, flash, EV, ISO, shutter speed and white balance when available. Set front-camera mirroring, select 4:3, 1:1 or 16:9 and use a 3, 5 or 10 second timer. |
| Develop a look | Preview ten built-in filters on the current photo. Vary intensity, tune 14 individual controls and save custom presets. Manual adjustments survive changes to filter strength. |
| Reframe | Keep the original aspect or crop to 1:1, 4:5, 3:2, 4:3 or 16:9. Swap orientation and reposition the frame. Guides follow the selected crop. Undo and redo cover both color and framing. |
| Inspect | Zoom, compare with the original colors and check exposure details. Tap the luminance histogram for blue shadow and red highlight warnings. Estimates and overlays stay out of the exported image. |
| Resize | Wide windows move the controls beside the image. On iPhone Duo, the layout uses the system’s display divisions and occlusions. Narrow viewfinders move secondary controls into the shooting menu. |

<p align="center">
  <img src="docs/assets/screenshots/editor-landscape.jpg" width="760" alt="Adjusting brightness beside the photo and its histogram in landscape" />
</p>

## Drafts and export

Choose **更多 → 存为草稿** in the editor. Tap **继续编辑** on the next launch to pick up the same crop, recipe and adjustments. Undo starts from that saved state. Swipe left on a draft and confirm to remove it. Copies in Photos are unaffected.

| Goal | Control | What is kept |
| --- | --- | --- |
| Keep editing | Save or update a draft | The encoded original, available DNG and edit settings stay on the device. Drafts are excluded from system backups. Export important work before uninstalling. |
| Save as you shoot | Camera settings → Auto-save | Off, JPEG or DNG + JPEG. RAW uses a native lens and keeps the full sensor frame. Unsupported lenses fall back to JPEG with a notice. |
| Export a finished photo | Tap the dimensions at the top of the editor | Choose JPEG or HEIF where available, full size or a 2048 px long edge, and one of two quality settings. Check the encoded size before saving. Smaller images are never enlarged. Settings apply to the current photo. |
| Share a file | Share button | JPEG and HEIF share copies omit location data. Exporting the original DNG preserves its embedded metadata. |

Camera access is requested when you shoot. The system picker delivers only the selected photo. Saving to Photos requests add-only access. If a write fails, you can keep a local draft. A privacy screen hides the preview in the app switcher by default.

## Shortcuts and gestures

| Where | Gesture | Result |
| --- | --- | --- |
| Viewfinder | Tap or hold the subject | Focus and meter, or lock supported controls. Tap the lock label to return to continuous adjustment. |
| Viewfinder | Double-tap or pinch | Toggle the level or zoom. Align the crosshair and circle for overhead shots. |
| Grid button | Tap or hold | Choose a guide, toggle its visibility or hold to change it. |
| Shutter | Press again during a countdown | Cancel the timer. Hardware capture events are supported on compatible devices. |
| Filters and adjustments | Tap the selected filter again or hold a parameter | Adjust intensity or restore the value for the current strength. |
| Photo | Tap, hold or double-tap | Toggle full screen, compare original colors or zoom in. |
| Custom preset | Hold a thumbnail | Rename or delete the recipe. Presets store color settings independently of the crop. |

## Development

- [Studio and import](SparkCamera/Modules/Home) handles launch, quick actions, the system picker and the draft list.
- [CameraKit](SparkCamera/CameraKit) configures AVFoundation for the active lens. [Stage layout](SparkCamera/Utilities/SCStageView.swift) uses the current window geometry.
- [The editor](SparkCamera/Modules/PhotoPreview) uses Core Image, coalesces preview requests and renders from the encoded original at export time. Processed output uses sRGB.
- [The draft store](SparkCamera/Modules/Models/SCDraftStore.swift) uses protected files, content digests and atomic replacement. RealmSwift stores camera settings and custom presets. Use CocoaPods 1.16.2 and `pod install` when changing dependencies.
- [Design notes and device checklist](docs/design.zh-CN.md) cover workflow research, original-file handling and hardware verification in Chinese.

Test targets require iOS 17 or later. Press ⌘U or substitute an installed simulator in this command.

```sh
xcodebuild -workspace SparkCamera.xcworkspace -scheme SparkCamera \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5' \
  -parallel-testing-enabled NO test
```

For the extra Photos workflows, run [`./Scripts/test-photos.sh`](Scripts/test-photos.sh). It creates a temporary iPhone 16 Pro simulator, seeds a fixture, grants add-only access, runs the full suite and removes that simulator on exit. The default runtime is iOS 18.5. Override `SPARK_DEVICE` and `SPARK_RUNTIME` with installed simulator type and runtime identifiers as needed. The fixture and test entry points are isolated from the app target.

## License

This repository does not currently specify an open-source license for the app. The bundled dependencies retain their own licenses. See [Realm](Pods/Realm/LICENSE) and [RealmSwift](Pods/RealmSwift/LICENSE).
