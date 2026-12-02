import Foundation
import CoreImage
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

nonisolated enum FilterEngine {
    static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB)!

    static func apply(_ settings: FilterSettings, lut: CubeLUT?, to input: CIImage,
                      autoTone: AutoToneProfile? = nil, autoCube: Data? = nil) throws -> CIImage {
        let source: CIImage
        if let autoTone, !autoTone.isIdentity {
            source = try run("CIColorCubeWithColorSpace", input,
                             ["inputCubeDimension": 33, "inputCubeData": autoCube ?? autoTone.cubeData(),
                              "inputColorSpace": colorSpace])
        } else { source = input }
        var image = source
        if settings.preset != .original, settings.intensity > 0 {
            let processed: CIImage
            switch settings.preset {
            case .original: processed = source
            case .warm:
                processed = try run("CIColorMatrix", source, [
                    "inputRVector": CIVector(x: 1.04, y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: 1.01, z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: 0.93, w: 0),
                    "inputBiasVector": CIVector(x: 0.012, y: 0.002, z: -0.006, w: 0)
                ])
            case .clear:
                processed = try run("CIColorControls", source,
                                    [kCIInputSaturationKey: 1.12, kCIInputContrastKey: 1.06, kCIInputBrightnessKey: 0.015])
            case .film: processed = try run("CIPhotoEffectFade", source)
            case .cinema: processed = try run("CIPhotoEffectProcess", source)
            case .mono: processed = try run("CIPhotoEffectNoir", source)
            case .custom, .coastal, .golden, .ink, .sage, .rose, .midnight, .ember, .silver,
                 .fujiChrome, .fujiNegative, .fujiNostalgic, .fujiAstia, .fujiProNeg, .fujiVelvia, .fujiEterna, .fujiAcros:
                guard let lut else { throw PhotoPipelineError.message("所选 LUT 尚未加载，请稍后重试或重新导入") }
                let scales = zip(lut.domainMin, lut.domainMax).map { CGFloat(1 / ($0.1 - $0.0)) }
                let normalized = try run("CIColorMatrix", source, [
                    "inputRVector": CIVector(x: scales[0], y: 0, z: 0, w: 0),
                    "inputGVector": CIVector(x: 0, y: scales[1], z: 0, w: 0),
                    "inputBVector": CIVector(x: 0, y: 0, z: scales[2], w: 0),
                    "inputBiasVector": CIVector(x: -CGFloat(lut.domainMin[0]) * scales[0],
                                                y: -CGFloat(lut.domainMin[1]) * scales[1],
                                                z: -CGFloat(lut.domainMin[2]) * scales[2], w: 0)
                ])
                processed = try run("CIColorCubeWithColorSpace", normalized,
                                    ["inputCubeDimension": lut.dimension, "inputCubeData": lut.rgba,
                                     "inputColorSpace": colorSpace])
            }
            image = try run("CIDissolveTransition", source,
                            [kCIInputTargetImageKey: processed, kCIInputTimeKey: min(1, max(0, settings.intensity))])
        }
        if settings.exposure != 0 {
            image = try run("CIExposureAdjust", image, [kCIInputEVKey: settings.exposure])
        }
        // Preview fit/fill and screen dimensions never enter the export graph.
        return image.cropped(to: source.extent)
    }

    private static func run(_ name: String, _ image: CIImage, _ parameters: [String: Any] = [:]) throws -> CIImage {
        guard let filter = CIFilter(name: name) else { throw PhotoPipelineError.message("此设备无法使用滤镜：\(name)") }
        filter.setValue(image, forKey: kCIInputImageKey)
        for (key, value) in parameters { filter.setValue(value, forKey: key) }
        guard let result = filter.outputImage else { throw PhotoPipelineError.message("滤镜处理失败：\(name)") }
        return result
    }
}

/// Serial background processing bounds memory use. The UI drops preview frames
/// rather than queueing them while a full-resolution export is being rendered.
actor ImageProcessingService {
    private let context = CIContext(options: [.cacheIntermediates: false,
                                             .workingColorSpace: FilterEngine.colorSpace,
                                             .outputColorSpace: FilterEngine.colorSpace])
    private let documents: URL
    private var cachedPortraitData: Data?
    private var cachedPortraitFaces: [PortraitFace] = []
    private var cachedAutoProfile: AutoToneProfile?
    private var cachedAutoCube: Data?

    init(documents: URL = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask)[0]) {
        self.documents = documents
    }

    private func autoCube(for profile: AutoToneProfile?) -> Data? {
        guard let profile, !profile.isIdentity else { return nil }
        if profile != cachedAutoProfile { cachedAutoCube = profile.cubeData(); cachedAutoProfile = profile }
        return cachedAutoCube
    }

    func analyzeAutoTone(_ data: Data) throws -> AutoToneAnalysis {
        let began = ProcessInfo.processInfo.systemUptime
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let thumbnail = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 320,
                kCGImageSourceShouldCacheImmediately: false
              ] as CFDictionary) else { throw PhotoPipelineError.message("无法分析当前 JPEG 画面") }
        let width = thumbnail.width, height = thumbnail.height
        guard width > 0, height > 0, width <= 320, height <= 320 else {
            throw PhotoPipelineError.message("自动优化分析尺寸无效")
        }
        let image = CIImage(cgImage: thumbnail)
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        pixels.withUnsafeMutableBytes { buffer in
            context.render(image, toBitmap: buffer.baseAddress!, rowBytes: width * 4, bounds: image.extent,
                           format: .RGBA8, colorSpace: FilterEngine.colorSpace)
        }
        let profile = try AutoToneEstimator.estimate(rgba: pixels, width: width, height: height)
        return AutoToneAnalysis(profile: profile, width: width, height: height,
                                milliseconds: (ProcessInfo.processInfo.systemUptime - began) * 1000)
    }

    private func portraitFaces(_ data: Data, settings: PortraitSettings?) throws -> [PortraitFace] {
        guard settings?.isActive == true else { return [] }
        if cachedPortraitData != data {
            let faces = try PortraitFaceDetector.detect(data)
            cachedPortraitData = data
            cachedPortraitFaces = faces
        }
        return cachedPortraitFaces
    }

    func renderPreview(_ data: Data, settings: FilterSettings, lut: CubeLUT?, autoTone: AutoToneProfile? = nil,
                       portrait: PortraitSettings? = nil) throws -> PreviewFrame {
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            throw PhotoPipelineError.message("无法读取预览画面")
        }
        let faces = try portraitFaces(data, settings: portrait)
        let retouched = try PortraitRenderer.apply(source, settings: portrait, faces: faces)
        let image = try FilterEngine.apply(settings, lut: lut, to: retouched, autoTone: autoTone, autoCube: autoCube(for: autoTone))
        guard let cgImage = context.createCGImage(image, from: image.extent, format: .RGBA8,
                                                colorSpace: FilterEngine.colorSpace) else {
            throw PhotoPipelineError.message("无法生成滤镜预览")
        }
        return PreviewFrame(image: cgImage, portraitFaceCount: portrait?.isActive == true ? faces.count : nil)
    }

    func filterThumbnails(_ data: Data, settings: FilterSettings, lut: CubeLUT?,
                          bundledLUTs: [FilterPreset: CubeLUT] = [:], autoTone: AutoToneProfile? = nil,
                          portrait: PortraitSettings? = nil) throws -> [FilterPreset: PreviewFrame] {
        guard let source = CIImage(data: data, options: [.applyOrientationProperty: true]) else { return [:] }
        let scale = min(1, 160 / max(source.extent.width, source.extent.height))
        let faces = try portraitFaces(data, settings: portrait)
        let small = try PortraitRenderer.apply(source.transformed(by: CGAffineTransform(scaleX: scale, y: scale)),
                                              settings: portrait, faces: faces)
        var results: [FilterPreset: PreviewFrame] = [:]
        for preset in FilterPreset.allCases {
            let cube = preset == .custom ? lut : bundledLUTs[preset]
            if preset.usesLUT, cube == nil { continue }
            var sample = settings
            sample.preset = preset
            let filtered = try FilterEngine.apply(sample, lut: cube, to: small, autoTone: autoTone, autoCube: autoCube(for: autoTone))
            if let image = context.createCGImage(filtered, from: filtered.extent.integral,
                                               format: .RGBA8, colorSpace: FilterEngine.colorSpace) {
                results[preset] = PreviewFrame(image: image)
            }
        }
        return results
    }

    func loadBundledLUTs() throws -> [FilterPreset: CubeLUT] {
        guard let folder = Bundle.main.url(forResource: "PhotoLooks", withExtension: "bundle") else {
            throw PhotoPipelineError.message("安装包缺少内置 LUT，请重新安装完整版本")
        }
        return try BundledLUTLibrary.load(from: folder)
    }

    func importLUT(data: Data, filename: String) throws -> CubeLUT {
        let cube = try CubeLUT.parse(data, filename: filename)
        let folder = documents.appendingPathComponent("LUTs", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent("current.cube"), options: .atomic)
        return cube
    }

    func readImportFile(_ url: URL, limit: Int) throws -> (Data, String) {
        let values = try url.resourceValues(forKeys: [.fileSizeKey, .isRegularFileKey])
        guard values.isRegularFile == true, let size = values.fileSize, size > 0, size <= limit else {
            throw PhotoPipelineError.message("文件为空或超过允许的大小")
        }
        let data = try Data(contentsOf: url)
        guard data.count <= limit else { throw PhotoPipelineError.message("文件超过允许的大小") }
        return (data, url.lastPathComponent)
    }

    func loadLUT() -> CubeLUT? {
        let url = documents.appendingPathComponent("LUTs/current.cube")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? CubeLUT.parse(data, filename: "自定义 LUT.cube")
    }

    func processPhoto(_ data: Data, filename: String, settings: FilterSettings, lut: CubeLUT?,
                      expectedWidth: Int = 0, expectedHeight: Int = 0,
                      existingOriginal: URL? = nil) throws -> ProcessedPhoto {
        try processPhoto(data, filename: filename, look: CaptureLook(recipe: FilterRecipe(settings: settings, lut: lut)),
                         expectedWidth: expectedWidth, expectedHeight: expectedHeight, existingOriginal: existingOriginal)
    }

    func processPhoto(_ data: Data, filename: String, look: CaptureLook,
                      expectedWidth: Int = 0, expectedHeight: Int = 0,
                      existingOriginal: URL? = nil) throws -> ProcessedPhoto {
        let settings = look.recipe.settings
        let lut = look.recipe.lut
        let folder: URL
        let originalURL: URL
        if let existingOriginal {
            folder = existingOriginal.deletingLastPathComponent()
            originalURL = existingOriginal
        } else {
            folder = documents.appendingPathComponent("ZVE10Photos", isDirectory: true)
                .appendingPathComponent(UUID().uuidString, isDirectory: true)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            let ext = URL(fileURLWithPath: filename).pathExtension.lowercased()
            let safeExtension = ["jpg", "jpeg", "arw"].contains(ext) ? ext : "bin"
            originalURL = folder.appendingPathComponent("original." + safeExtension)
            // Keep the exact received bytes even if decoding/filtering fails.
            try data.write(to: originalURL, options: .atomic)
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              CGImageSourceGetStatus(source) == .statusComplete,
              CGImageSourceGetType(source) as String? == UTType.jpeg.identifier,
              var properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [String: Any],
              let width = properties[kCGImagePropertyPixelWidth as String] as? Int,
              let height = properties[kCGImagePropertyPixelHeight as String] as? Int else {
            throw PhotoPipelineError.message("已保留收到的原文件；滤镜处理需要 JPEG。请将相机设为 JPEG 或 RAW+JPEG，并只传 JPEG")
        }
        guard width > 0, height > 0, width <= 20000, height <= 20000,
              Int64(width) * Int64(height) <= 100_000_000 else {
            throw PhotoPipelineError.message("照片尺寸超过处理上限，原文件已保留")
        }
        if expectedWidth > 0, expectedHeight > 0, (width != expectedWidth || height != expectedHeight) {
            throw PhotoPipelineError.message("收到的照片尺寸与相机文件信息不一致，原文件已保留")
        }
        if let requirement = look.resolutionRequirement, !requirement.accepts(width: width, height: height) {
            throw PhotoPipelineError.message("收到 \(width)×\(height) JPEG，不符合 ZV-E10 拍摄尺寸；原文件已保留，未导出或写入相册。请检查相机电脑保存影像尺寸是否为原始")
        }
        guard let image = CIImage(data: data, options: [.applyOrientationProperty: true]) else {
            throw PhotoPipelineError.message("无法解码原尺寸 JPEG，原文件已保留")
        }
        let faces = try portraitFaces(data, settings: look.recipe.portrait)
        let retouched = try PortraitRenderer.apply(image, settings: look.recipe.portrait, faces: faces)
        let filtered = try FilterEngine.apply(settings, lut: lut, to: retouched,
                                             autoTone: look.recipe.autoTone, autoCube: autoCube(for: look.recipe.autoTone))
        guard let output = context.createCGImage(filtered, from: filtered.extent.integral, format: .RGBA8,
                                                colorSpace: FilterEngine.colorSpace) else {
            throw PhotoPipelineError.message("无法渲染原尺寸照片，原文件已保留")
        }
        let exportURL = folder.appendingPathComponent("filtered-" + String(UUID().uuidString.prefix(8)) + ".jpg")
        guard let destination = CGImageDestinationCreateWithURL(exportURL as CFURL, UTType.jpeg.identifier as CFString, 1, nil) else {
            throw PhotoPipelineError.message("无法创建导出文件，原文件已保留")
        }
        properties[kCGImagePropertyOrientation as String] = 1
        properties[kCGImagePropertyPixelWidth as String] = output.width
        properties[kCGImagePropertyPixelHeight as String] = output.height
        properties[kCGImageDestinationLossyCompressionQuality as String] = 0.98
        properties[kCGImageDestinationEmbedThumbnail as String] = false
        var exif = properties[kCGImagePropertyExifDictionary as String] as? [String: Any] ?? [:]
        exif[kCGImagePropertyExifPixelXDimension as String] = output.width
        exif[kCGImagePropertyExifPixelYDimension as String] = output.height
        properties[kCGImagePropertyExifDictionary as String] = exif
        var tiff = properties[kCGImagePropertyTIFFDictionary as String] as? [String: Any] ?? [:]
        tiff[kCGImagePropertyTIFFOrientation as String] = 1
        properties[kCGImagePropertyTIFFDictionary as String] = tiff
        CGImageDestinationAddImage(destination, output, properties as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoPipelineError.message("导出写入失败，原文件已保留") }
        var referenceURL: URL?
        if let frame = look.referenceFrame {
            let url = exportURL.deletingPathExtension().appendingPathExtension("preview.png")
            if let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) {
                CGImageDestinationAddImage(destination, frame.image, nil)
                if CGImageDestinationFinalize(destination) { referenceURL = url }
            }
        }
        let recipeURL = exportURL.deletingPathExtension().appendingPathExtension("json")
        var recipe: [String: Any] = ["preset": settings.preset.rawValue, "intensity": settings.intensity,
                                     "exposure": settings.exposure, "width": output.width, "height": output.height,
                                     "sourceFilename": filename]
        recipe["outputColorSpace"] = "sRGB"
        if let portrait = look.recipe.portrait {
            recipe["portrait"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(portrait.safe))
            recipe["portraitAlgorithmVersion"] = PortraitSettings.algorithmVersion
            recipe["portraitFaceCount"] = faces.count
            recipe["portraitRegionMethod"] = "Vision face/landmark exclusion + conservative skin-chroma mask"
        }
        if let auto = look.recipe.autoTone {
            recipe["autoTone"] = try JSONSerialization.jsonObject(with: JSONEncoder().encode(auto))
            recipe["autoToneAlgorithmVersion"] = AutoToneProfile.algorithmVersion
            recipe["autoToneSource"] = look.referenceFrame == nil ? "original-jpeg-analysis" : "locked-displayed-preview"
        }
        if let requirement = look.resolutionRequirement { recipe["validatedCameraPixelSizes"] = requirement.sizes }
        if let date = look.capturedAt { recipe["appCaptureTime"] = ISO8601DateFormatter().string(from: date) }
        if let referenceURL { recipe["referencePreview"] = referenceURL.lastPathComponent }
        if let lut, settings.preset.usesLUT {
            let cubeURL = exportURL.deletingPathExtension().appendingPathExtension("lut-rgba")
            try lut.rgba.write(to: cubeURL, options: .atomic)
            recipe["lutTitle"] = lut.title
            recipe["lutDimension"] = lut.dimension
            recipe["lutDomainMin"] = lut.domainMin
            recipe["lutDomainMax"] = lut.domainMax
            if let filename = settings.preset.bundledFilename {
                recipe["bundledLUTFile"] = filename
                if let source = settings.preset.bundledSource {
                    recipe["lutSource"] = source.url
                    recipe["lutLicense"] = source.license
                    recipe["lutSourceCommit"] = source.commit
                }
                recipe["lutApproximation"] = settings.preset.isFujiApproximation
            }
        }
        try JSONSerialization.data(withJSONObject: recipe, options: [.prettyPrinted, .sortedKeys]).write(to: recipeURL, options: .atomic)
        return ProcessedPhoto(originalURL: originalURL, filteredURL: exportURL,
                              width: output.width, height: output.height,
                              filterTitle: (settings.preset == .custom ? (lut?.title ?? "LUT") : settings.preset.title)
                                  + (look.recipe.autoTone == nil ? "" : " · 自动")
                                  + (look.recipe.portrait == nil ? "" : faces.isEmpty ? " · 无人脸" : " · 人像"),
                              referencePreviewURL: referenceURL, settings: settings, autoTone: look.recipe.autoTone,
                              portrait: look.recipe.portrait, portraitFaceCount: faces.count)
    }

    func thumbnail(_ url: URL) -> PreviewFrame? {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 1200
              ] as CFDictionary) else { return nil }
        return PreviewFrame(image: image)
    }
}
