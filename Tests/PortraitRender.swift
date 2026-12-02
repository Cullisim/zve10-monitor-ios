import Foundation
import CoreImage
import ImageIO
import SwiftUI
import UniformTypeIdentifiers

enum PortraitVisualQA {
    @MainActor static func run() async throws {
        let folder = URL(fileURLWithPath: "build/telemetry-previews", isDirectory: true)
        let processor = ImageProcessingService(documents: folder)
        let data = try Data(contentsOf: URL(fileURLWithPath: "Tests/Fixtures/astronaut.png"))
        let settings = PortraitSettings(isEnabled: true, smoothing: 0.55, brightness: 0.65, warmth: 0.15, rosiness: 0.3)
        let before = try await processor.renderPreview(data, settings: FilterSettings(), lut: nil)
        let after = try await processor.renderPreview(data, settings: FilterSettings(), lut: nil, portrait: settings)
        let faces = try PortraitFaceDetector.detect(data)
        let image = CIImage(data: data, options: [.applyOrientationProperty: true])!
        let mask = try PortraitRenderer.skinMask(image, faces: faces)
        let overlay = mask.applyingFilter("CIColorMatrix", parameters: [
            "inputRVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputGVector": CIVector(x: 1, y: 0, z: 0, w: 0),
            "inputBVector": CIVector(x: 0, y: 0, z: 0, w: 0), "inputAVector": CIVector(x: 0.55, y: 0, z: 0, w: 0)])
            .composited(over: image)
        let context = CIContext(options: [.workingColorSpace: FilterEngine.colorSpace, .outputColorSpace: FilterEngine.colorSpace])
        guard let maskImage = context.createCGImage(overlay, from: image.extent, format: .RGBA8, colorSpace: FilterEngine.colorSpace) else {
            throw PhotoPipelineError.message("Could not render portrait-mask QA")
        }
        let comparison = VStack(alignment: .leading, spacing: 12) {
            Text("人像美颜初版 · 面部局部处理验证").font(.headline)
            Text("NASA / Eileen Collins 公共领域测试照片 · 检测到 \(faces.count) 张人脸").font(.caption)
            HStack(alignment: .top, spacing: 12) {
                tile("原色", before.image); tile("提亮 + 轻磨皮 + 红润", after.image); tile("绿色：实际处理范围", maskImage)
            }
            Text("测试素材仅用于软件验证；首次人像美颜效果仍需 iPhone 与实际拍摄核对。").font(.caption2)
        }.padding(16).frame(width: 1000).background(Color.black).foregroundStyle(.white)
        try AutoToneVisualQA.save(comparison, to: folder.appendingPathComponent("portrait-comparison.png"))
        let controls = PortraitPanel(settings: .constant(settings), status: "识别到 1 张人脸 · 保护眼睛、眉毛与嘴唇")
            .padding(16).frame(width: 351).background(Color.black).foregroundStyle(.white)
        try AutoToneVisualQA.save(controls, to: folder.appendingPathComponent("portrait-controls.png"))
        let toolbar = HStack(spacing: 8) {
            AutoTonePanel(isEnabled: .constant(true), strength: .constant(0.7), summary: "", status: "", compact: true)
            PortraitPanel(settings: .constant(settings), status: "", compact: true)
            Text("富士风格  内置 LUT  人像  风景").font(.caption2).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(10).frame(width: 351).background(Color.black).foregroundStyle(.white)
        try AutoToneVisualQA.save(toolbar, to: folder.appendingPathComponent("portrait-toolbar.png"))
        print("Rendered portrait retouching: before/after/skin mask, settings and narrow monitor toolbar")
    }
    @MainActor private static func tile(_ title: String, _ image: CGImage) -> some View {
        VStack(spacing: 6) {
            Text(title).font(.caption)
            Image(decorative: image, scale: 1).resizable().scaledToFit()
        }.frame(maxWidth: .infinity)
    }
}
