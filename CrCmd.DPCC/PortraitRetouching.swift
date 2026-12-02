import Foundation
import CoreGraphics
import CoreImage
import ImageIO
import Vision

nonisolated struct PortraitSettings: Codable, Equatable, Sendable {
    static let algorithmVersion = 1
    var isEnabled = false
    var smoothing = 0.25
    var brightness = 0.2
    var warmth = 0.0
    var rosiness = 0.08

    var safe: Self {
        Self(isEnabled: isEnabled, smoothing: Self.clamp(smoothing, 0, 1), brightness: Self.clamp(brightness, 0, 1),
             warmth: Self.clamp(warmth, -1, 1), rosiness: Self.clamp(rosiness, 0, 1))
    }
    var isActive: Bool {
        let p = safe
        return p.isEnabled && (p.smoothing > 0 || p.brightness > 0 || p.warmth != 0 || p.rosiness > 0)
    }
    static func clamp(_ value: Double, _ lower: Double, _ upper: Double) -> Double {
        value.isFinite ? min(upper, max(lower, value)) : 0
    }
}

nonisolated struct PortraitPoint: Codable, Equatable, Sendable { let x: Double; let y: Double }
nonisolated struct PortraitFace: Codable, Equatable, Sendable {
    // Vision coordinates: bottom-left origin, normalised to the upright image.
    let x: Double
    let y: Double
    let width: Double
    let height: Double
    let protectedRegions: [[PortraitPoint]]
    var isValid: Bool {
        [x, y, width, height].allSatisfy(\.isFinite) && x >= 0 && y >= 0 && width > 0 && height > 0
            && x + width <= 1.001 && y + height <= 1.001
    }
}

nonisolated enum PortraitFaceDetector {
    static func detect(_ data: Data) throws -> [PortraitFace] {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil),
              let image = CGImageSourceCreateThumbnailAtIndex(source, 0, [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 384
              ] as CFDictionary) else { throw PhotoPipelineError.message("人像美颜无法读取照片") }
        let request = VNDetectFaceLandmarksRequest()
        try VNImageRequestHandler(cgImage: image, options: [:]).perform([request])
        return (request.results ?? []).filter { $0.confidence >= 0.5 }
            .sorted { $0.boundingBox.width * $0.boundingBox.height > $1.boundingBox.width * $1.boundingBox.height }
            .prefix(8).compactMap { observation in
                let box = observation.boundingBox
                func points(_ region: VNFaceLandmarkRegion2D?) -> [PortraitPoint] {
                    (region?.normalizedPoints ?? []).map {
                        PortraitPoint(x: Double(box.minX + $0.x * box.width), y: Double(box.minY + $0.y * box.height))
                    }
                }
                let landmarks = observation.landmarks
                // A reliable eye/mouth boundary is required; otherwise leave this face alone.
                let holes = [points(landmarks?.leftEye), points(landmarks?.rightEye),
                             points(landmarks?.leftEyebrow), points(landmarks?.rightEyebrow), points(landmarks?.outerLips)]
                guard holes[0].count >= 3, holes[1].count >= 3, holes[4].count >= 3 else { return nil }
                let face = PortraitFace(x: Double(box.minX), y: Double(box.minY), width: Double(box.width),
                                        height: Double(box.height), protectedRegions: holes)
                return face.isValid ? face : nil
            }
    }
}

/// High-pass detail masking below is adapted from Yu Ao's MIT-licensed
/// YUCIHighPassSkinSmoothing, commit b5057b98f3488464da5f40cfd57067ed14450485.
/// Copyright (c) 2016 Yu Ao https://yuao.me
/// Modifications: Swift/Core Image integration, face/feature/skin constraints,
/// bounded colour controls and resolution-relative radii, by Cullisim (2026).
/// Full original notice ships in PhotoLooks.bundle/YUCI-HIGH-PASS-LICENSE.txt.
nonisolated enum PortraitRenderer {
    private static let overlayKernel = CIColorKernel(source: """
        kernel vec4 portraitOverlay(__sample image) {
            float v = 2.0 * image.g * image.b;
            return vec4(v, v, v, image.a);
        }
        """)
    private static let detailKernel = CIColorKernel(source: """
        kernel vec4 portraitDetail(__sample image, __sample blurred) {
            float v = image.b - blurred.b + 0.5;
            for (int i = 0; i < 3; ++i) {
                if (v < 0.5) { v = 2.0 * v * v; }
                else { v = 1.0 - 2.0 * (1.0 - v) * (1.0 - v); }
            }
            v = clamp((v - 75.0 / 255.0) * (255.0 / 89.0), 0.0, 1.0);
            return vec4(v, v, v, 1.0);
        }
        """)
    private static let skinKernel = CIColorKernel(source: """
        kernel vec4 portraitSkin(__sample image, __sample region) {
            vec3 c = clamp(unpremultiply(image).rgb, 0.0, 1.0);
            float cb = 0.5 + dot(c, vec3(-0.168736, -0.331264, 0.5));
            float cr = 0.5 + dot(c, vec3(0.5, -0.418688, -0.081312));
            float d = pow((cb - 0.42) / 0.14, 2.0) + pow((cr - 0.60) / 0.17, 2.0);
            float y = dot(c, vec3(0.2126, 0.7152, 0.0722));
            float skin = (1.0 - smoothstep(0.55, 1.3, d)) * smoothstep(0.025, 0.1, y)
                        * (1.0 - smoothstep(0.93, 0.995, y));
            float v = clamp(region.r * skin, 0.0, 1.0);
            return vec4(v, v, v, 1.0);
        }
        """)
    private static let colourKernel = CIColorKernel(source: """
        kernel vec4 portraitColour(__sample image, float lift, float warmth, float rose) {
            vec3 c = clamp(unpremultiply(image).rgb, 0.0, 1.0);
            vec3 linear = mix(c / 12.92, pow((c + 0.055) / 1.055, vec3(2.4)), step(vec3(0.04045), c));
            float y = dot(linear, vec3(0.2126, 0.7152, 0.0722));
            float gain = pow(2.0, lift * 0.35);
            float target = y * gain / (1.0 + (gain - 1.0) * y);
            vec3 tinted = linear * vec3(1.0 + 0.045 * warmth + 0.035 * rose,
                                       1.0 - 0.015 * rose, 1.0 - 0.045 * warmth + 0.01 * rose);
            float ty = dot(tinted, vec3(0.2126, 0.7152, 0.0722));
            vec3 result = tinted * target / max(ty, 0.000001);
            float largest = max(max(result.r, result.g), result.b);
            float chroma = largest > 1.0 ? max(0.0, (1.0 - target) / max(0.000001, largest - target)) : 1.0;
            result = clamp(vec3(target) + (result - vec3(target)) * chroma, 0.0, 1.0);
            vec3 encoded = mix(result * 12.92, 1.055 * pow(result, vec3(1.0 / 2.4)) - 0.055,
                               step(vec3(0.0031308), result));
            return premultiply(vec4(clamp(encoded, 0.0, 1.0), image.a));
        }
        """)

    static func run(_ name: String, _ image: CIImage, _ values: [String: Any] = [:]) throws -> CIImage {
        guard let filter = CIFilter(name: name) else { throw PhotoPipelineError.message("设备无法使用人像滤镜：" + name) }
        filter.setValue(image, forKey: kCIInputImageKey)
        for (key, value) in values { filter.setValue(value, forKey: key) }
        guard let output = filter.outputImage else { throw PhotoPipelineError.message("人像滤镜处理失败：" + name) }
        return output
    }

    static func regionMask(extent: CGRect, faces: [PortraitFace]) throws -> CIImage {
        guard !extent.isEmpty, !extent.isInfinite, extent.width.isFinite, extent.height.isFinite else {
            throw PhotoPipelineError.message("人像画面尺寸无效")
        }
        let scale = min(1, 512 / max(extent.width, extent.height))
        let w = max(1, Int((extent.width * scale).rounded())), h = max(1, Int((extent.height * scale).rounded()))
        guard let ctx = CGContext(data: nil, width: w, height: h, bitsPerComponent: 8, bytesPerRow: w,
                                  space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            throw PhotoPipelineError.message("无法创建人像区域")
        }
        ctx.setFillColor(gray: 0, alpha: 1); ctx.fill(CGRect(x: 0, y: 0, width: w, height: h))
        for face in faces.prefix(8) where face.isValid {
            let box = CGRect(x: face.x * Double(w), y: face.y * Double(h),
                             width: face.width * Double(w), height: face.height * Double(h))
            ctx.setFillColor(gray: 1, alpha: 1)
            ctx.fillEllipse(in: box.insetBy(dx: box.width * 0.035, dy: box.height * 0.015))
        }
        // Protect all detected features after combining faces, including overlaps.
        ctx.setFillColor(gray: 0, alpha: 1)
        for face in faces.prefix(8) where face.isValid {
            for polygon in face.protectedRegions where polygon.count >= 3 {
                let xs = polygon.map { $0.x * Double(w) }, ys = polygon.map { $0.y * Double(h) }
                guard xs.allSatisfy(\.isFinite), ys.allSatisfy(\.isFinite),
                      let minX = xs.min(), let maxX = xs.max(), let minY = ys.min(), let maxY = ys.max() else { continue }
                let padding = max(1, face.width * Double(w) * 0.025)
                let hole = CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                    .insetBy(dx: -padding, dy: -padding)
                ctx.fillEllipse(in: hole)
            }
        }
        guard let cgImage = ctx.makeImage() else { throw PhotoPipelineError.message("无法生成人像区域") }
        var mask = CIImage(cgImage: cgImage)
        mask = try run("CIGaussianBlur", mask.clampedToExtent(), [kCIInputRadiusKey: 0.75])
            .cropped(to: CGRect(x: 0, y: 0, width: w, height: h))
        return mask.transformed(by: CGAffineTransform(scaleX: extent.width / CGFloat(w), y: extent.height / CGFloat(h)))
            .transformed(by: CGAffineTransform(translationX: extent.minX, y: extent.minY)).cropped(to: extent)
    }

    static func skinMask(_ image: CIImage, faces: [PortraitFace]) throws -> CIImage {
        guard let skinKernel, let mask = skinKernel.apply(extent: image.extent,
                    arguments: [image, try regionMask(extent: image.extent, faces: faces)]) else {
            throw PhotoPipelineError.message("此设备无法生成人像肤色蒙版")
        }
        return mask
    }

    static func apply(_ image: CIImage, settings: PortraitSettings?, faces: [PortraitFace]) throws -> CIImage {
        guard let settings, settings.isActive, faces.contains(where: \.isValid) else { return image }
        let p = settings.safe, extent = image.extent
        let mask = try skinMask(image, faces: faces)
        var candidate = image
        if p.smoothing > 0 {
            let faceWidth = faces.filter(\.isValid).map(\.width).max() ?? 0.2
            let radius = max(0.5, extent.width * faceWidth * 0.045)
            let exposed = try run("CIExposureAdjust", image, [kCIInputEVKey: -1])
            guard let overlayKernel, let detailKernel,
                  let overlay = overlayKernel.apply(extent: extent, arguments: [exposed]) else {
                throw PhotoPipelineError.message("此设备无法使用细节保护磨皮")
            }
            let blurred = try run("CIGaussianBlur", overlay.clampedToExtent(), [kCIInputRadiusKey: radius]).cropped(to: extent)
            guard let detail = detailKernel.apply(extent: extent, arguments: [overlay, blurred]) else {
                throw PhotoPipelineError.message("无法生成磨皮细节保护")
            }
            let reduced = try run("CINoiseReduction", image, ["inputNoiseLevel": 0.02, "inputSharpness": 0.5])
            let tone = try run("CIToneCurve", reduced, ["inputPoint0": CIVector(x: 0, y: 0),
                "inputPoint1": CIVector(x: 0.25, y: 0.30), "inputPoint2": CIVector(x: 0.5, y: 0.58),
                "inputPoint3": CIVector(x: 0.75, y: 0.79), "inputPoint4": CIVector(x: 1, y: 1)])
            let protected = try run("CIBlendWithMask", image, [kCIInputBackgroundImageKey: tone, kCIInputMaskImageKey: detail])
            candidate = try run("CIDissolveTransition", image, [kCIInputTargetImageKey: protected, kCIInputTimeKey: p.smoothing * 0.65])
        }
        if p.brightness != 0 || p.warmth != 0 || p.rosiness != 0 {
            guard let colourKernel, let result = colourKernel.apply(extent: extent,
                    arguments: [candidate, p.brightness, p.warmth, p.rosiness]) else {
                throw PhotoPipelineError.message("此设备无法使用局部肤色调整")
            }
            candidate = result
        }
        return try run("CIBlendWithMask", candidate, [kCIInputBackgroundImageKey: image, kCIInputMaskImageKey: mask]).cropped(to: extent)
    }
}
