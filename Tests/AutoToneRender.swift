import Foundation
import SwiftUI
import CoreGraphics
import ImageIO
import UniformTypeIdentifiers

enum AutoToneVisualQA {
    static func fixture(offset: Double, scale: Double) throws -> Data {
        let width = 320, height = 200
        let colours = [[0.72, 0.5, 0.4], [0.85, 0.18, 0.15], [0.25, 0.6, 0.2], [0.2, 0.4, 0.8],
                       [0.8, 0.65, 0.15], [0.2, 0.65, 0.7], [0.65, 0.25, 0.6], [0.95, 0.95, 0.95]]
        var rgba = [UInt8]()
        rgba.reserveCapacity(width * height * 4)
        for y in 0..<height { for x in 0..<width {
            let neutral = 0.04 + 0.92 * Double(x) / Double(width - 1)
            let rgb = y < height / 2 ? [neutral, neutral, neutral] : colours[min(7, x / 40)]
            rgba.append(contentsOf: rgb.map { UInt8((min(1, max(0, offset + $0 * scale)) * 255).rounded()) })
            rgba.append(255)
        } }
        let provider = CGDataProvider(data: Data(rgba) as CFData)!
        let bitmap = CGBitmapInfo(rawValue: CGBitmapInfo.byteOrder32Big.rawValue | CGImageAlphaInfo.last.rawValue)
        guard let image = CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                                  bytesPerRow: width * 4, space: FilterEngine.colorSpace, bitmapInfo: bitmap,
                                  provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent) else {
            throw PhotoPipelineError.message("Could not create automatic-tone test chart")
        }
        let bytes = NSMutableData()
        let destination = CGImageDestinationCreateWithData(bytes, UTType.jpeg.identifier as CFString, 1, nil)!
        CGImageDestinationAddImage(destination, image, [kCGImageDestinationLossyCompressionQuality: 0.98] as CFDictionary)
        guard CGImageDestinationFinalize(destination) else { throw PhotoPipelineError.message("Could not encode automatic-tone fixture") }
        return bytes as Data
    }

    @MainActor static func run() async throws {
        let folder = URL(fileURLWithPath: "build/telemetry-previews", isDirectory: true)
        let processor = ImageProcessingService(documents: folder)
        var rows: [Row] = []
        for (title, offset, scale) in [("偏暗", 0.0, 0.65), ("低反差", 0.18, 0.62),
                                        ("高调", 0.65, 0.35), ("低调", 0.0, 0.2)] {
            let source = try fixture(offset: offset, scale: scale)
            let analysis = try await processor.analyzeAutoTone(source)
            let profile = analysis.profile.scaled(by: 0.7)
            let before = try await processor.renderPreview(source, settings: FilterSettings(), lut: nil)
            let after = try await processor.renderPreview(source, settings: FilterSettings(), lut: nil, autoTone: profile)
            rows.append(Row(title: title, summary: profile.summary, before: before.image, after: after.image))
        }
        let comparison = VStack(alignment: .leading, spacing: 18) {
            Text("自动优化初版 · 合成灰阶 / 色块验证").font(.headline)
            ForEach(rows, id: \.title) { row in
                VStack(alignment: .leading, spacing: 6) {
                    Text(row.title + " · " + row.summary).font(.caption)
                    HStack(spacing: 12) {
                        VStack { Text("原色").font(.caption2); Image(decorative: row.before, scale: 1).resizable().scaledToFit() }
                        VStack { Text("自动 70%").font(.caption2); Image(decorative: row.after, scale: 1).resizable().scaledToFit() }
                    }.frame(height: 190)
                }
            }
        }.padding(16).frame(width: 680).background(Color.black).foregroundStyle(.white)
        try save(comparison, to: folder.appendingPathComponent("auto-tone-comparison.png"))
        let profile = AutoToneProfile(exposureEV: 0.3, shadows: 0.025, highlights: 0.02)
        let portrait = AutoTonePanel(isEnabled: .constant(true), strength: .constant(0.7), summary: profile.summary,
                                    status: "320 像素分析 · 约每 0.75 秒更新")
            .padding(16).frame(width: 351).background(Color.black).foregroundStyle(.white)
        try save(portrait, to: folder.appendingPathComponent("auto-tone-controls.png"))
        let toolbar = HStack(spacing: 10) {
            AutoTonePanel(isEnabled: .constant(true), strength: .constant(0.7), summary: profile.summary, status: "", compact: true)
            Text("富士风格    内置 LUT    人像    风景    胶片 / 夜景    基础 / 导入")
                .font(.caption2).lineLimit(1).frame(maxWidth: .infinity, alignment: .leading)
        }.padding(10).frame(width: 640).background(Color.black).foregroundStyle(.white)
        try save(toolbar, to: folder.appendingPathComponent("auto-tone-toolbar.png"))
        print("Rendered automatic tone: four synthetic scenes, phone settings and compact toolbar")
    }

    struct Row { let title: String; let summary: String; let before: CGImage; let after: CGImage }

    @MainActor static func save<V: View>(_ view: V, to url: URL) throws {
        let renderer = ImageRenderer(content: view.environment(\.colorScheme, .dark))
        renderer.scale = 2
        guard let image = renderer.cgImage,
              let destination = CGImageDestinationCreateWithURL(url as CFURL, UTType.png.identifier as CFString, 1, nil) else {
            throw PhotoPipelineError.message("Could not render automatic-tone QA")
        }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { throw PhotoPipelineError.message("Could not save automatic-tone QA") }
    }
}
