# Spark Camera

Swift、UIKit 与 AVFoundation 构建的 iPhone / iPad 相机。Core Image 在本地完成预览和导出，Realm 保存拍摄偏好和自定义预设。

## 运行

使用 Xcode 27.2 打开 `SparkCamera.xcworkspace`，选择 `SparkCamera` scheme。应用最低支持 iOS 15，测试目标要求 iOS 17 或更高版本。仓库已包含锁定版本的 Pods。修改依赖时使用 CocoaPods 1.16.2 执行 `pod install`。真机运行前需选择自己的签名团队。

模拟器使用标注为“示例”的本地照片，快门会按取景框比例裁切它。示例不自动保存。相机权限关闭或硬件暂不可用时，仍可点左下角导入照片，或长按打开示例。

## 拍摄

- 点按画面对焦和测光，双指缩放。点按网格图标切换辅助线，长按选择构图方式。双击画面或点按水平仪图标开关水平仪。
- 可以选择 4:3、1:1、16:9 和 3、5、10 秒定时。倒计时期间再次点快门即可取消。
- ISO 和快门按设备能力提供档位。手动曝光时未指定的一项沿用当前测光值，两项都切回自动后可调曝光补偿。
- 顶部保存菜单提供手动、JPEG、DNG + JPEG。RAW 拍摄使用原生焦段，不支持的镜头显示 JPEG* 并提示回退。DNG 保留传感器画幅，JPEG 按构图裁切。
- 横屏宽窗口将操作区放到右侧。iPhone Duo 在系统报告折叠分区时分开布置画面与操作区，并避让相机遮挡。切换屏幕时保留拍摄和编辑状态。

## 编辑与导出

- 预设缩略图取自正在编辑的照片。在参数栏横滑可选择 14 项调整。长按参数或点按复位按钮恢复该预设的初始值，一次连续拖动对应一次撤销。
- 长按照片对比原图，双击或双指缩放。右上角菜单提供亮度直方图、照片信息、自定义预设保存和原始 DNG 导出。
- 预览使用降采样图，滑动时仅保留最新待处理请求。保存和分享从原文件重新渲染。未经裁切和调色的 JPEG 直接复用原始数据，编辑结果单独输出为 sRGB JPEG。
- 系统照片选择器只交付用户选中的照片。保存时申请添加照片权限。原片和 RAW 伴随文件作为同一个相册资源写入，重复保存同一编辑状态会被禁用。

## 验证

安装对应模拟器运行时后，可以在 Xcode 中按 ⌘U，或将下面的设备名换成本机已有的模拟器。

```sh
xcodebuild -workspace SparkCamera.xcworkspace -scheme SparkCamera \
  -destination 'platform=iOS Simulator,name=iPhone SE (3rd generation),OS=18.5' \
  -parallel-testing-enabled NO test
```

默认测试涵盖布局、镜头选择、EXIF、裁切、像素效果、直方图、全尺寸导出、编辑历史、过期预览、旋转和倒计时。UI 测试使用内存中的偏好设置。额外的写入测试会向相册添加一张示例图，仅在专用测试模拟器上运行。将其已启动的设备标识设为 `UDID` 后执行以下命令。

```sh
xcrun simctl privacy "$UDID" grant photos-add dzw.SparkCamera
xcodebuild -workspace SparkCamera.xcworkspace -scheme SparkCamera \
  -destination "platform=iOS Simulator,id=$UDID" -parallel-testing-enabled NO \
  'SWIFT_ACTIVE_COMPILATION_CONDITIONS=$(inherited) SPARK_TEST_PHOTOS' test
```

发布前还需在真机检查前后相机切换、各焦段的对焦和曝光、闪光灯、RAW 配对、折叠时拍摄方向、来电中断恢复，以及高像素照片连续导出的峰值内存和耗时。
