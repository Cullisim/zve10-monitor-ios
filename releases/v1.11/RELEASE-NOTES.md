# ZV-E10 Monitor v1.11 · 人像美颜公开测试版

本项目基于 [SohtaMei / sohtamei 的 CrCmd.DPCC.ios](https://github.com/sohtamei/CrCmd.DPCC.ios) 二次开发，保留上游 Apache-2.0 许可证及原始说明。

## 新增功能

- 在实时滤镜栏点击 **人像** 开启美颜，默认关闭。
- 设置页提供 **轻磨皮、肤色提亮、冷暖、红润**，可恢复自然参数。
- Apple Vision 定位人脸及五官，在面部范围内配合肤色约束处理；眼睛、眉毛、嘴唇受到保护。
- 没有可靠人脸时跳过美颜。多人场景最多处理 8 张可靠人脸，合照效果仍需实测。
- 拍照时锁定设置，原尺寸 JPEG 重新定位人脸后使用同一组参数处理；保留原片与导出尺寸，沿用自动保存。
- 包含 v1.10 的自动影调、实时 LUT、参数显示、方向切换和水平仪。

## 使用与边界

使用原 Apple 账号及 Bundle ID，通过 Sideloadly 覆盖安装未签名 IPA。进入监看点击 **人像**，在 ⚙️ 中调整参数，建议低强度检查肤质和脸颈颜色。

首版主要处理面部，采用“人脸范围＋五官排除＋肤色约束”，不等同于完整的皮肤语义分割或商业修图产品。颈部和身体没有整体处理；侧脸、遮挡、重妆、小脸及复杂光线仍需真机核对。实际帧率、发热和等待时间需要 iPhone 测试。

图像在本机处理，不依赖远程修图服务。拍摄 JPEG 与实时流本身可能不同，设置一致不能保证逐像素相同。

## 来源与下载

高反差细节保护部分适配自 [YuAo/YUCIHighPassSkinSmoothing](https://github.com/YuAo/YUCIHighPassSkinSmoothing)，MIT 许可，原始声明随 App 和源码分发。Swift 集成、Vision 区域及色彩控制为本项目新增实现。完整资料见 [人像美颜说明](https://github.com/Cullisim/zve10-monitor-ios/blob/main/doc/PORTRAIT-RETOUCHING.md)。

附件包含未签名 IPA、对应源码 ZIP、构建和验证记录、SHA-256 校验文件及许可证。构建来源和校验值见 `BUILD-INFO.json`、`BUILD-CHECKS.txt`、`SHA256SUMS.txt`。运行时人像效果尚未在用户 iPhone 上验证。
