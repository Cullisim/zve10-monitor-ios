import Foundation
import CryptoKit

/// Display-referred sRGB creative looks. These are not Sony Log conversions.
nonisolated enum BundledLUTLibrary {
    static let sourceURL = "https://www.lightframes.si/free-presets-luts"
    static let license = "CC0-1.0"

    private struct Catalog: Decodable {
        let license: String
        let inputColorSpace: String
        let looks: [Entry]
    }
    private struct Entry: Decodable {
        let preset: FilterPreset
        let filename: String
        let sha256: String
    }

    static func load(from folder: URL) throws -> [FilterPreset: CubeLUT] {
        let catalog = try JSONDecoder().decode(Catalog.self, from: Data(contentsOf: folder.appendingPathComponent("Catalog.json")))
        let expected = Set(FilterPreset.allCases.filter { $0.bundledFilename != nil })
        guard catalog.license == license, catalog.inputColorSpace == "sRGB",
              catalog.looks.count == expected.count, Set(catalog.looks.map(\.preset)) == expected else {
            throw PhotoPipelineError.message("内置 LUT 目录不完整，请重新安装完整安装包")
        }
        var cubes: [FilterPreset: CubeLUT] = [:]
        for entry in catalog.looks {
            guard entry.filename == entry.preset.bundledFilename else {
                throw PhotoPipelineError.message("内置 LUT 文件与滤镜不匹配")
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
