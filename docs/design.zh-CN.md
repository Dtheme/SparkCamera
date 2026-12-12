# Spark Camera 的工作台与拍摄流程

## 打开时先让用户做选择

首页下方的旁轴相机、相纸和布面相册分别对应拍摄、导入和本机草稿。横屏时，操作区可以移到照片右侧。首次使用时，下方的手册可以随时翻阅。保存第一份草稿后，同一位置会显示最近编辑的缩略图，轻点即可续编。右上角的拨盘始终可以打开指南与设置。

[VSCO 的 Studio](https://support.vsco.co/en/articles/12698393-how-to-use-vsco) 将导入、整理和处理照片放在同一个工作区。[Lightroom 移动端工作区](https://helpx.adobe.com/lightroom/mobile/get-started/workspace-overview.html) 提供拍摄、照片管理和设置入口。Spark Camera 把首页的照片范围限定为用户主动保存的草稿，因此首次打开无须授权浏览相册。希望立即拍摄的用户也能长按桌面图标直达相机。

[Apple 启动设计指南](https://developer.apple.com/design/human-interface-guidelines/launching) 强调缩短等待并保持首屏的视觉连续性。系统启动画面和首页复用纯白底水彩图标，图标外的纸色背景随系统外观变化。启动时没有额外计时器、视频或联网请求。进入后台时，默认用相同底色和图标遮住任务切换器中的画面，可在相机设置中关闭。

## 构图画册

左右滑动照片可分别练习水平对称、汇聚线和三分法。点照片下方的构图名称选择其他线型，点「显示辅助线」会把推荐的线型带到取景器。开启后，即使翻页也会保持已选线型。隐藏后，可以继续浏览每张照片的推荐。画册照片只用于演示构图。

<p align="center">
  <img src="assets/screenshots/studio.jpg" width="100%" alt="新版工作台中的倒影、拱廊与海面，三张照片分别配有不同的取景提示" />
</p>

- 练习水平对称时，让水面与倒影的分界贴近中线。
- 拍帆船时，把帆放在右下交点，看看左侧海面的留白如何改变画面。
- 拍拱廊时，先找两侧边缘延伸的方向，再用汇聚线核对消失点。
- 裁切时，辅助线按选区的宽高重新绘制。旋转螺旋或翻转 S 曲线不会修改原片。

[画册布局](../SparkCamera/Modules/Home/SCStudioViews.swift) 为每张方形照片记录一个主体位置和一个构图目标位置。旋转后，照片等比缩放至能完全覆盖画面的最小尺寸，同时让这两个位置重合。这样在横屏上，帆船仍然靠近三分线交点，走廊的消失点仍然位于汇聚线中心。

## 让取景器适应实际设备

[Apple 的相机控制说明](https://support.apple.com/guide/iphone/use-the-camera-control-iph0c397b154/ios) 将快速拍摄和拍摄参数放在一起。Spark Camera 把常用调整留在取景器，单独收纳镜像、自动保存和隐私偏好。画面较窄时，部分工具进入菜单，给快门和返回操作留出空间。

[SCStageView](../SparkCamera/Utilities/SCStageView.swift) 根据当前窗口的安全区、系统报告的分区和遮挡计算布局。横屏宽窗口使用右侧操作区。遇到折叠分区时分别检查两侧空间，避免简单地按屏幕中点切开。设备是否提供 DNG、具体分辨率、闪光灯和手动曝光由当前镜头决定。

<p align="center">
  <img src="assets/screenshots/duo-guide.jpg" width="330" alt="iPhone Duo 模拟器的深色首页和三分构图，操作区域避开右侧系统状态区" />
</p>

## 原片、配方和成片分别保存

[Darkroom 的编辑界面](https://darkroom.co/help/guide/interface-overview) 和 [Halide 关于原始底片的介绍](https://www.lux.camera/introducing-process-zero-for-iphone/) 提供了两种值得保留的能力，即回到原片和明确选择输出。Spark Camera 将它们分成三个操作。

| 操作 | 之后还能得到什么 |
| --- | --- |
| 存为草稿或更新草稿 | 编码原片、可用的 DNG、拍摄画幅、裁切位置、滤镜强度和手动参数。重开时以保存的状态作为新的撤销起点。 |
| 保存到相册 | 按当前设置写入照片。保存成片不会覆盖原有草稿，退出时可以单独选择更新。 |
| 导出原始 DNG | 直接取出原文件，可能带有拍摄位置等元数据。 |

[Dazz Cam](https://apps.apple.com/us/app/dazz-cam-vintage-camera/id1422471180) 和 [Leica LUX](https://apps.apple.com/us/app/leica-lux-pro-manual-camera/id6477182657) 都强调具有辨识度的成像风格。这里将内置风格做成可调整的配方，强度变化不会覆盖已经手动调整的单项。自定义预设保存色彩设置，构图留给每张照片单独决定。

参考 [Lightroom 移动端导出选项](https://helpx.adobe.com/lightroom/mobile/share-save-and-export/export-photos-in-multiple-formats.html)，导出面板分别提供格式、尺寸和画质。长边 2048 只缩小大图。主动计算文件大小时先编码，随后保存可复用这次结果。分享 JPEG 和 HEIF 时会另行清理位置元数据。

## 验证范围

使用 Xcode 27.2 构建未签名的 iOS Release 版本。以下记录来自独立模拟器，数量按各轮执行时的测试集统计。

| 模拟器 | 系统 | 实际覆盖 |
| --- | --- | --- |
| iPhone SE 第三代 | iOS 18.5 | 63 项单元测试和 3 项界面测试，覆盖小屏画册、翻页、设置和横竖屏返回 |
| iPhone 16 Pro | iOS 18.5 | 63 项单元测试和 10 项界面测试，覆盖首页画册、导入、预设、裁切、保存、文件大小和草稿重启 |
| iPhone Duo | iOS 27.2 | 63 项单元测试和 3 项界面测试，覆盖深色首页、设置、构图切换、无镜头提示和旋转返回 |
| iPad Air 第五代 | iOS 18.5 | 上版运行了 60 项单元测试和 3 项界面测试。本轮以 iPad 窗口尺寸验证新版首页入口布局。 |

## 上架前的实机验证

- 首次安装、旧版升级和冷启动都要检查可达性。分别验证拒绝相机、拒绝相册写入、取消 iCloud 照片下载和返回前台。
- 在多摄设备上验证前置镜像、镜头切换、曝光锁定、最高分辨率、DNG 与 JPEG 配对、硬件快门和占用恢复。
- 在 iPhone Duo 上验证真机开合、单手操作、分区和遮挡。在 iPad 上验证连续缩放窗口、横竖切换和弹窗位置。
- 使用真实大图检查色彩、峰值内存、热状态、空间不足时的保存失败和重试。验证系统照片中的成片方向及分享副本元数据。
- 对签名归档检查依赖版本、隐私清单、素材授权与商店隐私披露。应用的 [PrivacyInfo.xcprivacy](../SparkCamera/PrivacyInfo.xcprivacy) 使用 [Apple 的 API 使用原因](https://developer.apple.com/documentation/bundleresources/app-privacy-configuration/nsprivacyaccessedapitypes/nsprivacyaccessedapitypereasons?language=objc) 描述本地偏好、时间差测量和应用容器内的文件属性。
