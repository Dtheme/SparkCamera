<div align="center">

<img src="docs/assets/brand/SparkCamera.png" width="88" height="88" alt="Spark Camera" />

# Spark Camera

<p>
  一款为 iPhone 和 iPad 设计的摄影工作台。<br />在取景前试构图，拍完后调色，将原片和调整参数一起保存在本机。
</p>

<p>
  <a href="SparkCamera.xcodeproj/project.pbxproj"><img src="https://img.shields.io/badge/iOS-15%2B-25434A?style=flat-square&labelColor=172D33" alt="iOS 15+" /></a>
  <a href="SparkCamera.xcworkspace"><img src="https://img.shields.io/badge/Xcode-27.2-25434A?style=flat-square&labelColor=172D33" alt="Xcode 27.2" /></a>
  <a href="SparkCamera/Modules"><img src="https://img.shields.io/badge/Swift-UIKit-25434A?style=flat-square&labelColor=172D33" alt="Swift and UIKit" /></a>
  <a href="SparkCamera/Modules/PhotoPreview/Models/SCImageRenderer.swift"><img src="https://img.shields.io/badge/Core_Image-sRGB-25434A?style=flat-square&labelColor=172D33" alt="Core Image, sRGB" /></a>
</p>

<p>
  <a href="#从源码运行">从源码运行</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#主要功能">主要功能</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#草稿与导出">草稿与导出</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#快捷操作">快捷操作</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="#开发与验证">开发与验证</a>
  &nbsp;&nbsp;&nbsp;&nbsp;
  <a href="README.md">English</a>
</p>

</div>

<p align="center">
  <picture>
    <source media="(max-width: 700px) and (prefers-color-scheme: dark)" srcset="docs/assets/screenshots/gallery-narrow-dark.jpg" />
    <source media="(max-width: 700px)" srcset="docs/assets/screenshots/gallery-narrow-light.jpg" />
    <source media="(prefers-color-scheme: dark)" srcset="docs/assets/screenshots/gallery-wide-dark.jpg" />
    <img src="docs/assets/screenshots/gallery-wide-light.jpg" width="100%" alt="工作台、胶片调色和黄金螺旋裁切" />
  </picture>
</p>

## 从源码运行

```sh
git clone https://github.com/Dtheme/SparkCamera.git
cd SparkCamera
open SparkCamera.xcworkspace
```

使用 Xcode 27.2，选择 `SparkCamera` 方案和目标设备，按 ⌘R。真机运行前，在 **Signing & Capabilities** 中选择自己的开发团队，按需更换 Bundle Identifier。仓库已包含锁定版本的 Pods，首次运行直接打开工作区即可。

应用支持 iOS 15 及以上，界面为简体中文。模拟器可以从相册导入照片，完成调色、构图和导出。实时取景和镜头测试需要真机。

## 主要功能

| 场景 | 可以做什么 |
| --- | --- |
| 打开 App | 点相机拍摄、点相纸导入、点布面相册查看本机草稿。没有强制引导，首次进入首页无需相机或相册权限。长按桌面图标可直接拍摄或导入。 |
| 预先构图 | 左右滑动构图画册，用山湖、拱廊和帆船练习水平对称、汇聚线和三分法。点「显示辅助线」带入下次拍摄，或轻点构图名称，从 15 类、22 种形态中选择。 |
| 拍摄 | 按镜头能力提供焦段、分辨率、闪光灯、曝光补偿、ISO、快门与白平衡。支持前置镜像、水平仪、4:3、1:1、16:9 和 3、5、10 秒定时。 |
| 调色 | 用当前照片预览 10 款内置滤镜，调节强度与 14 项参数。手动调过的参数会在改变强度时保留，可以存成自定义预设。 |
| 二次构图 | 选原比例、1:1、4:5、3:2、4:3 或 16:9，切换横竖方向并拖动选区。辅助线随选区变化，裁切和调色都能撤销。 |
| 检查细节 | 全屏缩放、对比原色、查看拍摄信息。点亮度直方图以蓝色标记暗部、红色标记高光，预估比例和标记不会写入照片。 |
| 更换设备或窗口 | 横屏宽窗口把编辑工具移到画面右侧。iPhone Duo 按系统报告的分区与遮挡安排操作区，紧凑布局将部分拍摄选项收进菜单。 |

<p align="center">
  <img src="docs/assets/screenshots/editor-landscape.jpg" width="760" alt="横屏调节亮度并查看直方图" />
</p>

## 草稿与导出

拍完照或导入后，在编辑器右上角点 **更多 → 存为草稿**。下次从首页点 **继续编辑**，即可回到保存时的构图、滤镜和参数。重新打开时，撤销从这份状态开始。向左轻扫草稿并确认可以删除它，已导出的相册照片不受影响。

| 目标 | 选择 | 文件与隐私 |
| --- | --- | --- |
| 继续调整 | 存为草稿、更新草稿 | 保存原片、可用的 DNG 和调整参数。草稿仅在本机，排除在系统备份之外。卸载前请导出重要照片。 |
| 拍完即存 | 相机设置 → 自动保存 | 可选关闭、JPEG、DNG + JPEG。支持 RAW 的镜头使用原生焦段，DNG 保留完整画幅。镜头不支持时提示并改存 JPEG。 |
| 导出成片 | 轻点编辑页顶端的尺寸 | 选择 JPEG 或设备支持的 HEIF、全尺寸或长边 2048、两档画质。可先计算文件大小。小图不会被放大，设置只对当前照片生效。 |
| 发送照片 | 分享按钮 | 分享 JPEG 或 HEIF 副本时移除位置数据。单独导出原始 DNG 会保留原文件及其元数据。 |

首次拍摄时再请求相机权限。导入使用系统照片选择器，App 只接收选中的文件。保存到相册只申请添加权限，写入失败时可以改存本机草稿。默认在多任务界面遮住预览，开关位于相机设置。

## 快捷操作

| 位置 | 操作 | 效果 |
| --- | --- | --- |
| 取景器 | 点按、长按主体 | 对焦测光、锁定可用项目。点锁定标签恢复自动模式。 |
| 取景器 | 双击画面、双指缩放 | 开关水平仪、调整变焦倍率。俯拍时用圆心与十字找平。 |
| 构图按钮 | 点按、长按 | 初次选择或切换显隐，长按更换构图。 |
| 快门 | 倒计时中再按一次 | 取消定时。支持的真机上也可使用系统硬件快门事件。 |
| 滤镜与参数 | 再点当前滤镜、长按参数 | 调节强度、恢复当前强度下的预设值。 |
| 照片预览 | 点按、长按、双击 | 切换全屏、对比原色、放大检查。 |
| 自定义预设 | 长按缩略图 | 重命名或删除。预设只保存色彩参数。 |

## 开发与验证

- [首页与导入](SparkCamera/Modules/Home) 管理首次启动、快捷入口、系统照片选择器和草稿列表。
- [相机](SparkCamera/CameraKit) 使用 AVFoundation，按设备能力配置拍摄会话。[布局](SparkCamera/Utilities/SCStageView.swift) 按当前窗口计算取景与控制区域。
- [编辑器](SparkCamera/Modules/PhotoPreview) 使用 Core Image 处理预览和全尺寸输出。保留最近的预览请求，导出时从编码原片渲染。已调色的成片使用 sRGB。
- [草稿存储](SparkCamera/Modules/Models/SCDraftStore.swift) 使用受保护文件、校验摘要和原子替换。RealmSwift 保存拍摄偏好和自定义预设。修改依赖时用 CocoaPods 1.16.2 执行 `pod install`。
- [设计调研和验收清单](docs/design.zh-CN.md) 说明首页取舍、原片保护、设备适配与真机验证范围。

测试目标要求 iOS 17 及以上。按 ⌘U 或将下面的目的地换成本机已安装的模拟器。

```sh
xcodebuild -workspace SparkCamera.xcworkspace -scheme SparkCamera \
  -destination 'platform=iOS Simulator,name=iPhone 16 Pro,OS=18.5' \
  -parallel-testing-enabled NO test
```

额外的相册测试会写入照片。运行 [`./Scripts/test-photos.sh`](Scripts/test-photos.sh) 会新建临时 iPhone 16 Pro 模拟器，导入测试图，授权添加照片，跑完整测试并在退出时删除该模拟器。默认使用 iOS 18.5，可用 `SPARK_DEVICE` 和 `SPARK_RUNTIME` 指定本机已安装的设备类型与运行时标识。测试图和测试入口均与应用目标隔离。

## 许可

仓库目前没有为应用源码声明单独的开源许可。第三方依赖遵循各自的许可条款，详见 [Realm](Pods/Realm/LICENSE) 和 [RealmSwift](Pods/RealmSwift/LICENSE)。
