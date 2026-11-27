# ZV-E10 大画面测试版

基于上游 `sohtamei/CrCmd.DPCC.ios`，版本 `c46fc57`。App Store 原版及修改版 1.1 已在 iPhone 16 Pro 上通过 USB 连接初代 ZV-E10 并显示实时画面。用户反馈 1.1 全屏仍保持竖屏；1.2 修复横屏切换，新增铺满选项，需重新安装后验证。

## 1.2 横屏修复

- 点击 **Full screen** 后主动请求系统切换到横屏，全屏期间支持左右两种横屏方向。
- 补全生成的 Info.plist 中的基础屏幕方向声明；云端构建时检查最终 App 的横屏配置。
- 默认 **完整画面** 保持比例及全部取景范围；点 **铺满屏幕** 填满屏幕，会裁切部分边缘；再点 **完整画面** 恢复。
- 预览使用全屏区域，按钮仍避开刘海等安全区域；点击画面可隐藏按钮。
- 关闭全屏后恢复进入前的界面方向，相机连接及取景任务继续运行。
- 新包版本为 1.2（构建 2）。使用同一 Apple 账户和相同 Bundle ID 通过 Sideloadly 覆盖安装。

## 首次构建结果

- 日期：2026-11-27。
- 源码提交：`5d23e0ec67d07c156a201c79d171f968a29b76bd`。
- 环境：GitHub Actions macOS 26，Xcode 26.6，iPhoneOS Release 构建。
- 结果：编译、IPA 打包、Artifact 上传成功；下载后的 ZIP 与 IPA 完整性检查通过。
- 安装包：`ZVE10Monitor-unsigned.ipa`，约 3 MB。
- App 名称：`ZV-E10 Monitor`；Bundle ID：`local.zve10.monitor`；最低系统：iOS 26.2。
- IPA SHA-256：`5680f280473dfd2b0fcda3ee311a2e31a09daa918f7465f2408215965f30b150`。

[本次构建与下载页面](https://github.com/Cullisim/zve10-monitor-ios/actions/runs/45953417885)。安装包未签名，不能直接点击安装；先按下文完成签名侧载。

## 这次的修改

- 将原来固定为 160 × 90 界面点的预览移到独立区域，使用可用宽度显示。
- 点击画面或 **Full screen** 进入横屏全屏。
- 默认按原比例完整显示相机帧，屏幕比例不同时保留黑边；可切换为铺满模式。
- 全屏时点击画面隐藏或显示按钮；点击 **Close** 返回。
- 全屏复用当前连接和取景任务；退出全屏后继续取景。
- 相机断开或关闭 LiveView 时退出全屏。
- 页面可上下滚动，原来的相机控制、参数调试及日志仍可访问。

这只改变显示布局，不增加相机传来的取景分辨率，也不改变拍摄照片的视野。此版尚未添加滤镜及完整照片自动下载。

## 只有 Windows 时如何编译

仓库已包含 GitHub Actions 工作流 `.github/workflows/build-ios.yml`。推送相机源码、Xcode 工程或工作流变更到 `main` 时自动构建，也可以手动运行。它在云端 macOS 上构建，无需在 Windows 上安装 Xcode。

1. 将包含本地修改的项目放入你自己的 GitHub 仓库。只 Fork 原作者仓库不会自动包含这些修改。
2. 在你的仓库打开 **Actions → Build iOS monitor → Run workflow**，选择包含修改的分支。
3. 等待任务成功，然后在该次运行的 **Artifacts** 中下载 `ZVE10Monitor-unsigned`。
4. 解压得到 `ZVE10Monitor-unsigned.ipa`。这是未签名安装包，需要通过签名工具签名后才能安装到 iPhone。

工作流不会发布 App Store 版本，不需要把 Apple ID 或 Apple 密码加入 GitHub Secrets。构建时使用独立的 Bundle ID `local.zve10.monitor` 和显示名称 `ZV-E10 Monitor`。

## Windows 安装到 iPhone

可以使用 [AltStore Classic 的 Windows 官方安装流程](https://faq.altstore.io/altstore-classic/how-to-install-altstore-windows)。配置好 AltServer 和 AltStore 后，在 AltStore 的 My Apps 页面导入上一步的 IPA 并签名安装。

普通 Apple ID 签名的应用需要每 7 天刷新签名。具体设备、iOS 版本的安装情况以实际操作为准。Apple ID 登录和签名由用户在自己的设备上完成。

现有 App Store 安装版不会因本地源码修改而自动更新，需要安装本次重新构建的版本。

## ZV-E10 连接设置

使用已验证能传输数据的 C to C 线：

1. 相机关闭“智能手机连接”。
2. 在“网络 → 电脑遥控功能”中开启“电脑遥控”，连接方法选择 **USB**。
3. 按上游说明关闭“USB 供电”。
4. 手机允许访问相机，App 中选择 **USB → connect → LiveView**。
5. 点击大预览画面或 **Full screen**。

初代 ZV-E10 的电脑遥控设置见[索尼官方帮助](https://helpguide.sony.net/ilc/2070/v1/en/contents/TP0002392805.html)。

## 实机检查

1. 竖屏打开实时取景，确认画面独占一行，显示范围比原版更大。
2. 手机竖放时进入全屏，确认界面主动切换为横屏；分别在竖排方向锁定开启、关闭时验证。
3. 点击画面隐藏按钮，再次点击恢复；使用 Close 返回。
4. 点击 **铺满屏幕**，确认画面覆盖屏幕；点击 **完整画面**，确认全部取景范围恢复，图像比例不变。
5. 返回后确认恢复进入前的方向、画面继续更新，再次进入全屏。
6. 全屏时断开相机，确认返回连接页面，再测试重新连接。
7. 在全屏状态将 App 切到后台再返回，确认保持横屏，并检查左右横屏方向切换。

项目本身尚未提供自动重连，重新连接仍沿用上游的手动连接流程。
