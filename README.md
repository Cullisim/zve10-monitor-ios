# ZV-E10 Monitor for iOS

<img src="CrCmd.DPCC/Assets.xcassets/AppIcon.appiconset/icon.png" width="112" height="112" alt="ZV-E10 Monitor 摄影师图标">

将 iPhone 作为 Sony ZV-E10 的 USB 实时监看屏：一键预览滤镜，拍摄后接收原尺寸 JPEG，套用拍摄时的滤镜并自动保存到手机相册。

**本项目基于 [SohtaMei / sohtamei 的开源项目 CrCmd.DPCC.ios](https://github.com/sohtamei/CrCmd.DPCC.ios) 二次开发。** 相机连接、PTP / CrCommand 通信及原有控制功能来自上游；本仓库在此基础上增加面向 ZV-E10 的监看界面、实时滤镜、原尺寸照片处理、拍摄参数显示和手机水平仪。感谢原作者的开源贡献。

上游基础版本为 [`c46fc57`](https://github.com/sohtamei/CrCmd.DPCC.ios/tree/c46fc57b45233421c4d95ee358ae067b7d0285dc)，原始说明完整保留在 [UPSTREAM-README.md](UPSTREAM-README.md)，原 [Apache-2.0 许可证](LICENSE) 保持不变。本项目由 Cullisim 维护，是社区修改版，与 Sony、Apple、FUJIFILM 无隶属或官方背书关系。

**当前公开测试版：v1.11（构建 11），增加人像美颜初版，保留一键自动优化。**

[下载安装包](https://github.com/Cullisim/zve10-monitor-ios/releases/tag/v1.11) · [下载对应源码](https://github.com/Cullisim/zve10-monitor-ios/archive/refs/tags/v1.11.zip) · [Windows 安装与测试](WINDOWS-TESTING.md) · [反馈问题](https://github.com/Cullisim/zve10-monitor-ios/issues)

## 已有功能

| 功能 | 说明 |
| --- | --- |
| USB 实时监看 | 复用上游相机连接，支持全屏显示、点按隐藏按钮 |
| 横竖屏切换 | 默认跟随手机，支持竖屏及左右横屏；也可选择保持横屏 |
| 完整画面 / 铺满屏幕 | 完整画面保留取景范围；铺满屏幕会裁切边缘 |
| 实时滤镜 | 点击滤镜缩略图即可预览，可调强度与处理曝光 |
| 一键自动优化 | 小图估计曝光与影调，拍照锁定参数并用于原尺寸 JPEG；默认关闭，支持强度调节 |
| 人像美颜初版 | 默认关闭；面部提亮、冷暖、红润及轻磨皮，保护眼眉嘴唇，无可靠人脸时跳过 |
| 内置 LUT | 16 个内置 LUT，含 8 个富士风格近似预设；共 23 个预设选项，含原色与自定义入口 |
| 导入滤镜与照片 | 支持标准 2–64 点三维 `.cube` LUT，以及手动导入 JPEG |
| 原尺寸 JPEG 处理 | 接收相机原图，保留原始文件与照片像素尺寸，输出 sRGB JPEG |
| 自动保存与对照 | 自动存入系统相册；支持最近成片、拍摄时预览及原片对照，并可按新滤镜另存 |
| 拍摄参数 | 显示相机上报的模式、光圈、快门、ISO、曝光补偿、白平衡及可用电量 |
| 手机水平仪 | 根据手机重力方向显示倾斜，接近水平时变绿，可在设置中关闭 |

App 快门会锁定当时显示的滤镜与自动优化配方，接收到的原尺寸 JPEG 使用同一套算法导出，不会拍完重新分析另一组自动参数。相机实时流与拍摄 JPEG 本身可能存在色调、曝光和分辨率差异，因此“使用同一算法”并不代表已经完成实拍色彩标定。

v1.10 可点滤镜分类左侧的 **自动** 开启影调优化；设置页可调强度。初版保持相机白平衡，保守调整曝光、黑白层次、阴影和高光。它是独立实现，效果不保证与 Lightroom Auto 相同。使用与性能边界见 [自动优化说明](doc/AUTO-TONE.md)。

v1.11 可在滤镜栏点 **人像** 开启局部处理，设置页可调强度。首版主要处理面部；详见 [人像美颜说明、开源来源与真机检查](doc/PORTRAIT-RETOUCHING.md)。

## 设备与验证范围

- 当前工程最低系统要求为 **iOS / iPadOS 26.2**，已使用 Xcode 26.3 编译 iPhone Release 包。
- 用户反馈的实测组合为 **初代 Sony ZV-E10 + iPhone 16 Pro**，USB 实时监看及 v1.7 原图接收流程已跑通。
- v1.8 的相机参数读数、v1.9 的真实传感器旋转和水平仪仍需在设备上逐项核对；云端测试不能替代真机测试。
- 本修改版主要围绕初代 ZV-E10 开发；上游列出的其他相机不代表本版本逐一验证。
- 当前主要验证 USB 连接。保留的 IP 连接入口不作为已验证的 ZV-E10 无线方案。

## 下载与安装

前往 [v1.11 Releases](https://github.com/Cullisim/zve10-monitor-ios/releases/tag/v1.11)，下载 `ZVE10Monitor-v1.11-unsigned.ipa`。同页提供源码 ZIP、构建记录、许可证说明和 `SHA256SUMS.txt`；[v1.9](https://github.com/Cullisim/zve10-monitor-ios/releases/tag/v1.9) 保留供对照。

IPA 是**未签名安装包**，需要自行签名安装。Windows 用户可参考 [Sideloadly 官方网站](https://sideloadly.io/) 和本仓库的 [Windows 指引](WINDOWS-TESTING.md)；Mac 用户可通过 Xcode 选择自己的开发团队后编译安装。更新现有安装时，使用原来的 Apple 账号与 Bundle ID。

上游 App Store 页面对应原作者发布的版本，本仓库新增功能以这里提供的源码和 IPA 为准。

## 连接相机并拍摄

1. 将 ZV-E10 切换到照片模式，选择普通 JPEG／默认照片风格；内置 LUT 按普通 JPEG 输入设计，建议关闭图片配置文件。
2. 使用支持数据传输的线材连接手机与相机。初代 ZV-E10 的相机端是 **Multi / Micro USB**，iPhone 16 Pro 端是 USB-C，请按接口选择线材或转接方案。
3. 在相机上选择 **电脑遥控（PC Remote）**。根据菜单可用项，设置保存至 **电脑+拍摄装置（PC+Camera）**、电脑保存图像尺寸为 **原始（Original）**；如使用 RAW+JPEG，传至电脑的格式选择 **仅 JPEG**。
4. 打开 App，选择 USB，点击 **连接相机**。默认连接后进入全屏监看，点击滤镜缩略图即可切换效果。
5. 在 **⚙️** 中确认自动接收原图及自动保存到系统相册已开启。需要自动优化时，开启 **自动** 并等首帧分析完成，再点 App 快门锁定显示参数；相机机身快门也可触发接收，但事件上报时序仍需实机核对。
6. 完成后查看系统相册或最近成片。原片与导出文件也保留在 **文件 → 我的 iPhone → ZV-E10 Monitor → ZVE10Photos**。

如果原图准备失败，先在相机中核对上述设置，再点 **重新检查**。初代 ZV-E10 在手动设置正确后，也可使用 **按相机现有设置校验试拍**。接收到的 JPEG 仍会校验像素尺寸，2M 传输图不会作为原尺寸成片导出。详见 [接收兼容性说明](doc/DEVELOPMENT-NOTES.md#original-photo-reception-compatibility-17)。

手机水平仪测量的是手机姿态；手机与相机固定并对齐后，才适合辅助判断相机水平。若界面没有旋转，先关闭手机系统方向锁定，并核对 **⚙️ → 跟随手机 / 保持横屏**。

## 滤镜与第三方来源

内置 LUT 适用于已经显影的普通 sRGB JPEG，不是 S-Log2 / S-Log3 转换 LUT。

- **8 个创意 LUT**：来自 [Lightframes](https://www.lightframes.si/free-presets-luts)，按其原始 **CC0-1.0** 声明分发，包含暖肤人像、日落暖阳、玫瑰胶片、海岸清透、森系柔绿、都市夜景、银雨冷调和墨影黑白。
- **8 个富士风格近似预设**：基于 [sadziu/Fuji-Recipe-Converter](https://github.com/sadziu/Fuji-Recipe-Converter) 的 **MIT** 色彩引擎及参数，针对普通 JPEG 生成。包括经典正片、经典负片、怀旧负片、柔和人像、标准负片、鲜艳风景、电影柔调和质感黑白。

富士风格预设是独立风格近似，未经 ZV-E10 与富士相机配对实拍标定。来源提交、逐文件 SHA-256 和许可证记录在 [Catalog.json](Resources/PhotoLooks.bundle/Catalog.json)；生成过程见 [Tools/README.md](Tools/README.md)。

## 当前边界

- 首版处理 JPEG；暂未实现 RAW 显影、视频滤镜录制及触屏指定对焦点。
- 滤镜成片在手机端生成，不会把自定义滤镜写入相机 SD 卡中的照片。SD 卡原片是否保留由相机设置决定。
- 成片页目前主要查看最近一张；文件目录保留历史文件，完整的 App 成片库和持久化任务队列尚未实现。
- 原图传输和处理期间可能暂停预览刷新；实际帧率和延迟取决于设备、连接及处理负载。

## 从源码构建

```sh
git clone https://github.com/Cullisim/zve10-monitor-ios.git
cd zve10-monitor-ios
git checkout v1.10
open "CrCmd DPCC.xcodeproj"
```

在 Xcode 中选择 **ZVE10Monitor** scheme，设置自己的签名团队和 Bundle ID，再连接 iPhone 运行。已验证构建环境包含 **Xcode 26.3 / macOS 15、26**；本地 iOS 构建需要 Mac。

只有 Windows 时，可使用 [GitHub Actions](https://github.com/Cullisim/zve10-monitor-ios/actions)：`Build iOS monitor` 会在应用源码变更或手动运行时执行测试并生成未签名 IPA，下载后自行签名安装。Actions 临时产物与 Releases 长期下载入口分开提供。

发布包来自已通过测试的应用提交，发布标签额外包含说明与发布工具；二者的应用源码、工程配置及资源一致。对应提交和构建链接见 [v1.10 构建记录](releases/v1.10/BUILD-INFO.json)。

## 验证与开发资料

[v1.11 构建](https://github.com/Cullisim/zve10-monitor-ios/actions/runs/46916988685) 已通过人像区域与眼唇保护、不同亮度肤色、Vision 五官定位、精确旁路、拍摄参数锁定、预览／导出一致性及 24MP 原片保留测试，并通过现有滤镜、自动影调和接收回归。iPhone Release 编译成功。已检查人像前后对照及蒙版图；手机帧率、发热、滑块交互和实拍效果仍待真机验证。

[v1.10 构建](https://github.com/Cullisim/zve10-monitor-ios/actions/runs/46910095549) 已通过全部 23 个预设在自动开启／关闭、sRGB／Adobe RGB 下的预览与导出比较，以及自动强度为零的精确旁路、曲线与中性色、更新节奏、配方锁定、24MP 导出和现有接收回归。iPhone Release 编译成功。macOS 性能记录及合成测试图用于开发验证，真实手机性能和照片效果仍需实测。

[v1.9 构建](https://github.com/Cullisim/zve10-monitor-ios/actions/runs/46264979666) 已通过原图接收回归、全部 23 个预设的预览／导出比较、6000×4000 JPEG 导出、EXIF 方向与原文件保留、参数解析、方向与水平仪计算测试，以及 iPhone Release 编译。另生成 8 张参数和水平仪预览供布局检查。

- [v1.11 测试记录](releases/v1.11/BUILD-CHECKS.txt)
- [人像美颜设计、开源来源与限制](doc/PORTRAIT-RETOUCHING.md)
- [自动优化设计与限制](doc/AUTO-TONE.md)
- [Windows 安装与真机测试](WINDOWS-TESTING.md)
- [版本实现与历史开发说明](doc/DEVELOPMENT-NOTES.md)
- [LUT 可复现生成流程](Tools/README.md)
- [v1.11 发布说明](releases/v1.11/RELEASE-NOTES.md)

反馈时请附相机型号、手机型号、系统与 App 版本、连接方式及复现步骤。原图接收问题可附设置页中的 **原图接收诊断**，提交前自行检查日志与照片是否包含个人信息。

## 致谢与许可证

感谢 **SohtaMei / sohtamei** 提供 [CrCmd.DPCC.ios](https://github.com/sohtamei/CrCmd.DPCC.ios) 的相机通信和控制基础，感谢 Lightframes 与 Sadziu 及贡献者提供滤镜资源和色彩引擎，感谢 [YuAo](https://github.com/YuAo/YUCIHighPassSkinSmoothing) 提供高反差细节保护参考实现。

应用源码沿用上游 [Apache-2.0](LICENSE) 许可证，保留原有版权与来源声明；第三方资源分别遵循自身的 CC0-1.0、MIT 许可证。参见 [NOTICE](NOTICE)、[第三方来源与许可证](THIRD-PARTY-NOTICES.md) 及 [上游原始说明](UPSTREAM-README.md)。
