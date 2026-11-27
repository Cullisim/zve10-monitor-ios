import Foundation
import CryptoKit

nonisolated enum BundledLUTSource: String, CaseIterable, Codable, Sendable {
    case lightframes, fujiRecipeConverter
    var title: String {
        switch self { case .lightframes: "Lightframes"; case .fujiRecipeConverter: "Fuji Recipe Converter" }
    }
    var url: String {
        switch self {
        case .lightframes: "https://www.lightframes.si/free-presets-luts"
        case .fujiRecipeConverter: "https://github.com/sadziu/Fuji-Recipe-Converter"
        }
    }
    var license: String { self == .lightframes ? "CC0-1.0" : "MIT" }
    var commit: String {
        switch self {
        case .lightframes: "7667dfcc1609934e743259f84295b47de99497f1"
        case .fujiRecipeConverter: "a6691ea0e880ddd5fd19d7ca2d48a502fb0e7e07"
        }
    }
}

/// Display-referred sRGB creative looks. These are not Sony Log conversions.
nonisolated enum BundledLUTLibrary {
    private struct Catalog: Decodable {
        let version: Int
        let inputColorSpace: String
        let looks: [Entry]
    }
    private struct Entry: Decodable {
        let preset: FilterPreset
        let filename: String
        let sha256: String
        let sourceID: BundledLUTSource
        let sourceURL: String
        let sourceCommit: String
        let license: String
        let approximation: Bool
    }

    static func load(from folder: URL) throws -> [FilterPreset: CubeLUT] {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: folder.appendingPathComponent("Catalog.json")))
        let expected = Set(FilterPreset.allCases.filter { $0.bundledFilename != nil })
        guard catalog.version == 2, catalog.inputColorSpace == "sRGB",
              catalog.looks.count == expected.count, Set(catalog.looks.map(\.preset)) == expected else {
            throw PhotoPipelineError.message("内置 LUT 目录不完整，请重新安装完整安装包")
        }
        var cubes: [FilterPreset: CubeLUT] = [:]
        for entry in catalog.looks {
            guard entry.filename == entry.preset.bundledFilename else {
                throw PhotoPipelineError.message("内置 LUT 文件与滤镜不匹配")
            }
            guard entry.sourceID == entry.preset.bundledSource,
                  entry.sourceURL == entry.sourceID.url, entry.license == entry.sourceID.license,
                  entry.sourceCommit == entry.sourceID.commit,
                  entry.approximation == entry.preset.isFujiApproximation else {
                throw PhotoPipelineError.message("内置 LUT 来源或授权信息不匹配")
            }
            let data = try Data(contentsOf: folder.appendingPathComponent(entry.filename))
            let hash = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
            guard hash == entry.sha256 else { throw PhotoPipelineError.message("内置 LUT 校验失败，请重新安装") }
            let lut = try CubeLUT.parse(data, filename: entry.filename)
            guard lut.dimension == 33 else { throw PhotoPipelineError.message("内置 LUT 阶数不正确") }
            cubes[entry.preset] = lut
        }
        return cubes
    }
}
