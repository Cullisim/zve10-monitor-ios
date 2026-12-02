# 项目来源与第三方许可证

本文件说明应用与所附资源的来源。原始许可证内容保留在下面列出的文件中。

## CrCmd.DPCC.ios

- 作者／上游维护者：**SohtaMei / sohtamei**。
- 项目：<https://github.com/sohtamei/CrCmd.DPCC.ios>。
- 本仓库基于的提交：`c46fc57b45233421c4d95ee358ae067b7d0285dc`。
- 许可证：[Apache License 2.0](LICENSE)。
- 原始项目说明：[UPSTREAM-README.md](UPSTREAM-README.md)，保留上游声明及链接。

本项目复用上游的相机连接、PTP / CrCommand 通信和控制基础。Cullisim 维护的修改版增加 ZV-E10 监看界面、实时滤镜、原尺寸 JPEG 接收处理、相册保存、相机参数显示、手机方向与水平仪，以及构建测试和发布流程。具体改动保留在 Git 提交历史中。

## Lightframes

- 来源：<https://www.lightframes.si/free-presets-luts>。
- 上游仓库：<https://github.com/joancomadran/lightframes>。
- 固定来源提交：`7667dfcc1609934e743259f84295b47de99497f1`。
- 许可证：**CC0-1.0**；保留的上游声明见 [UPSTREAM-README.txt](Resources/PhotoLooks.bundle/UPSTREAM-README.txt)。
- 本项目原样分发 8 个 `.cube` 文件，增加中文名称和应用内分组。

## Fuji Recipe Converter

- 来源：<https://github.com/sadziu/Fuji-Recipe-Converter>。
- 固定来源提交：`a6691ea0e880ddd5fd19d7ca2d48a502fb0e7e07`。
- 原版权声明：Copyright (c) 2026 Sadziu and contributors。
- 许可证：**MIT**；完整原文见 [源代码许可证](Tools/Vendor/FujiRecipeConverter/LICENSE) 和 [随 App 分发的许可证](Resources/PhotoLooks.bundle/FUJI-RECIPE-CONVERTER-LICENSE.txt)。
- 使用范围：保留的 `js/data.js` 和 `js/engine.js` 子集，以及由其生成的 8 个普通 JPEG 风格近似 LUT。生成代码和针对 JPEG 的调整见 [Tools/README.md](Tools/README.md)。

这些预设是独立的风格近似，并非 FUJIFILM 官方相机配置文件。相关风格名称用于说明灵感来源。每个 LUT 的来源、许可证和校验值见 [Catalog.json](Resources/PhotoLooks.bundle/Catalog.json)。

## YUCIHighPassSkinSmoothing

- 作者：Yu Ao；来源：<https://github.com/YuAo/YUCIHighPassSkinSmoothing>。
- 固定提交：`b5057b98f3488464da5f40cfd57067ed14450485`。
- 许可证：**MIT**；[原许可证](Tools/Vendor/YUCIHighPassSkinSmoothing/LICENSE) 和 [App 内的许可证](Resources/PhotoLooks.bundle/YUCI-HIGH-PASS-LICENSE.txt)。
- 本项目在 `PortraitRetouching.swift` 中适配三个高反差细节保护 kernel，增加 Swift 集成、人脸与五官约束、肤色区域及有界颜色控制。原始 kernel 和 SHA-256 保留在 `Tools/Vendor/YUCIHighPassSkinSmoothing`，未引入 Vivid 依赖。

`Tests/Fixtures/astronaut.png` 是公共领域的 NASA / Eileen Collins 资料照片，仅用于可复现测试，不随 iPhone App 分发；出处、公共领域说明和校验值见 [测试素材说明](Tests/Fixtures/README.md)。

## 分发说明

本仓库保留上游版权及许可证文件。源码 ZIP 包含以上文件与资源；IPA 内的 `PhotoLooks.bundle` 包含滤镜原始声明与 MIT 许可证，Release 附件同时提供应用 LICENSE 与本来源说明。第三方资源沿用各自许可证。
