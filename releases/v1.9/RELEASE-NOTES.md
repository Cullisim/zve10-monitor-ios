# ZV-E10 Monitor v1.9 · 公开测试版

**基于 [SohtaMei / sohtamei 的 CrCmd.DPCC.ios](https://github.com/sohtamei/CrCmd.DPCC.ios) 二次开发**，沿用 Apache-2.0 许可证并保留上游说明。感谢原作者提供的相机连接、PTP / CrCommand 通信及控制基础。本修改版由 Cullisim 维护。

## 本版新增

- 监看画面默认跟随手机，支持竖屏、左右横屏及横屏翻转 180°。
- 设置中可选择“跟随手机”或“保持横屏”。
- 加入可关闭的手机水平仪，显示手机倾斜角度，接近水平时变绿。
- 调整竖屏按钮布局，并在横屏将水平仪放在参数条旁。

同时包含实时滤镜、16 个内置 LUT（含 8 个富士风格近似预设）、自定义 `.cube` 导入、原尺寸 JPEG 接收与处理、自动保存到系统相册，以及 v1.8 的相机拍摄参数显示。

## 下载与安装

- `ZVE10Monitor-v1.9-unsigned.ipa`：未签名的 iPhone / iPad 安装包，需自行签名。最低系统版本 26.2；Windows 可按仓库指引使用 Sideloadly。
- `zve10-monitor-ios-v1.9-source.zip`：对应发布标签的完整已跟踪源码，包含 README、工程、资源、测试和许可证。
- `BUILD-INFO.json`、`BUILD-CHECKS.txt`：构建来源与验证记录。
- `SHA256SUMS.txt`：附件的 SHA-256 校验值。
- `LICENSE.txt`、`NOTICE.txt`、`THIRD-PARTY-NOTICES.md`：应用许可证及来源说明。

更新时使用原 Apple 账号与 Bundle ID 覆盖安装。连接初代 ZV-E10 时使用支持数据传输的 USB 线，相机端为 Multi / Micro USB。

## 已完成验证与待验证项

已通过原图接收、全部 23 个预设的预览／导出比较、6000×4000 JPEG 导出、原文件与 EXIF 处理、相机参数解析、方向及水平仪计算测试，并成功编译 iPhone Release 包。参数与水平仪布局已通过生成预览检查。

用户已反馈初代 ZV-E10 与 iPhone 16 Pro 的 USB 监看和 v1.7 原图接收可用。v1.8 参数读数、v1.9 真实传感器旋转与水平仪仍需真机核对。手机水平仪测量手机姿态，只有手机与相机固定并对齐时，才适合辅助判断相机水平。

当前处理 JPEG；滤镜成片在手机端生成，不会回写到相机 SD 卡。富士风格为基于 MIT 开源引擎的独立近似，未经配对相机实拍标定。

## 构建来源

安装包复用已通过 [GitHub Actions 构建](https://github.com/Cullisim/zve10-monitor-ios/actions/runs/46264979666) 的应用提交 `5ae1bd2b7a763f1c2a8c49cdcbafecc91e3afcd2`。发布标签增加说明文档与发布工具；发布流程核对应用源码、工程配置和资源与该构建提交一致。

IPA SHA-256：`f95064ef5f7d9e693a8787bc5c4f4cfaefc813b5700ea4cde15d37f9de809e6b`。

完整安装、使用和第三方来源说明见 [项目 README](https://github.com/Cullisim/zve10-monitor-ios#readme)。
