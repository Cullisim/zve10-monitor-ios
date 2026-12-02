# ZV-E10 Monitor v1.10 · 自动优化初版

基于 [SohtaMei / sohtamei 的 CrCmd.DPCC.ios](https://github.com/sohtamei/CrCmd.DPCC.ios) 二次开发，保留原始说明、版权与 Apache-2.0 许可证。本修改版由 Cullisim 维护。

## 新增功能

- 全屏监看的滤镜分类左侧新增 **自动** 按钮，一键开启／关闭自动影调优化。
- 设置页可调自动强度，默认关闭、强度 70%；可先选“原色”对照，再叠加创意滤镜。
- 按普通 JPEG 的亮度分布估计曝光、黑白层次、阴影与高光，保持相机白平衡。
- 用最长边不超过 320 像素的小图分析，至多每 0.75 秒一次，逐步更新参数；调整映射缓存后用于实时预览。
- App 快门锁定实际显示的自动参数，原尺寸 JPEG 沿用同一配方，不会拍完另算一套。回看页显示本张照片的自动参数，导出旁的 JSON 保留完整记录。
- 手动导入或按当前设置重新处理 JPEG 时，从那张原片的小图估计参数。

保留 v1.9 的原尺寸接收、自动相册保存、16 个内置 LUT／23 个预设选项、相机参数、横竖屏及手机水平仪。

## 下载与安装

- `ZVE10Monitor-v1.10-unsigned.ipa`：未签名安装包，需自行签名安装。
- `zve10-monitor-ios-v1.10-source.zip`：对应发布标签的源码、工程、资源、测试和说明。
- `BUILD-INFO.json`、`BUILD-CHECKS.txt`：构建来源、测试及云端性能记录。
- `SHA256SUMS.txt`：附件校验值。
- `LICENSE.txt`、`NOTICE.txt`、`THIRD-PARTY-NOTICES.md`：许可证及来源说明。

最低系统版本为 26.2。使用原 Apple 账号和 Bundle ID，通过 Sideloadly 覆盖安装。先确认相机为普通 JPEG、图片配置文件关闭，并沿用已跑通的相机保存／传输设置。

## 验证与边界

验证覆盖自动关闭／开启时全部 23 个预设的 sRGB、Adobe RGB 预览／导出比较、精确的零强度旁路、曲线单调性、中性色、场景保护、分析频率与参数平滑、拍摄配方隔离，以及 6000×4000 JPEG 导出和原文件保留。保留已有的相机接收、参数和方向回归。另生成四类合成场景对照图及共享控制面板，供视觉检查。

这是独立实现的保守影调优化，结果不保证与 Lightroom Auto 相同。它没有额外自动白平衡、饱和度增强、局部蒙版或人脸识别；不能恢复 JPEG 中已经丢失的细节，也不替代 S-Log 转换或屏幕校准。

真实人像、逆光及夜景效果、相机实时流与照片的差异、机身快门事件时序，以及 iPhone 的帧率、发热和耗电仍需实测。设置页的分析时间不含 USB 传输和完整导出；macOS 云端数据不能当成手机基准。

安装包和源码提交通过发布流程核对，对应来源见附件 `BUILD-INFO.json`。详见 [项目 README](https://github.com/Cullisim/zve10-monitor-ios#readme)、[自动优化说明](https://github.com/Cullisim/zve10-monitor-ios/blob/v1.10/doc/AUTO-TONE.md) 和 [Windows 测试步骤](https://github.com/Cullisim/zve10-monitor-ios/blob/v1.10/WINDOWS-TESTING.md)。
